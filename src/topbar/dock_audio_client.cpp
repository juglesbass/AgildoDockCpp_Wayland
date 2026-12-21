#include "dock_audio_client.h"

#include <QGuiApplication>
#include <QPointer>
#include <QTimer>
#include <QVariantMap>

#include <cmath>
#include <utility>

// Qt define `signals` como macro; glib.h (incluído por glib-mainloop.h) espera não haver conflito.
#ifdef signals
#pragma push_macro("signals")
#undef signals
#define AGILDO_RESTORE_SIGNALS_MACRO 1
#endif
#include <pulse/glib-mainloop.h>
#include <pulse/pulseaudio.h>
#ifdef AGILDO_RESTORE_SIGNALS_MACRO
#pragma pop_macro("signals")
#undef AGILDO_RESTORE_SIGNALS_MACRO
#endif

namespace
{
constexpr int kReconnectBaseMs = 1000;
constexpr int kReconnectCapMs = 15000;
constexpr int kReconnectMaxShift = 4; // 1s, 2s, 4s, 8s, 15s (teto contínuo)
} // namespace

DockAudioClient::DockAudioClient(QObject *parent) : QObject(parent)
{
    m_reconnectTimer = new QTimer(this);
    m_reconnectTimer->setSingleShot(true);
    connect(m_reconnectTimer, &QTimer::timeout, this, &DockAudioClient::ensureConnected);

    m_refreshCoalesceTimer = new QTimer(this);
    m_refreshCoalesceTimer->setSingleShot(true);
    m_refreshCoalesceTimer->setInterval(20);
    connect(m_refreshCoalesceTimer, &QTimer::timeout, this, [this]() {
        if (!m_ready) {
            return;
        }
        requestServerInfo();
        requestSinksList();
    });
}

DockAudioClient::~DockAudioClient()
{
    m_destroying = true;
    cleanupContext();
    if (m_mainloop) {
        pa_glib_mainloop_free(m_mainloop);
        m_mainloop = nullptr;
    }
}

int DockAudioClient::volumeFromPa(uint32_t paAvgVol)
{
    const double pct = (static_cast<double>(paAvgVol) * 100.0) / static_cast<double>(PA_VOLUME_NORM);
    return qBound(0, static_cast<int>(std::lround(pct)), 150);
}

uint32_t DockAudioClient::paVolumeFromPercent(int percent)
{
    const int clamped = qBound(0, percent, 150);
    const double raw = (static_cast<double>(clamped) / 100.0) * static_cast<double>(PA_VOLUME_NORM);
    const long long rounded = std::llround(raw);
    return static_cast<uint32_t>(qBound(0LL, rounded, static_cast<long long>(PA_VOLUME_MAX)));
}

QString DockAudioClient::iconNameForSink(const QString &name, const QString &label, const QString &iconProp,
                                         const QString &busProp)
{
    const QString lowerAll =
        (name + QLatin1Char(' ') + label + QLatin1Char(' ') + iconProp + QLatin1Char(' ') + busProp).toLower();
    if (lowerAll.contains(QLatin1String("headphone")) || lowerAll.contains(QLatin1String("headset")) ||
        lowerAll.contains(QLatin1String("bluetooth")) || lowerAll.contains(QLatin1String("bluez")) ||
        lowerAll.contains(QLatin1String("earbud")) || lowerAll.contains(QLatin1String("airpod"))) {
        return QStringLiteral("audio-headphones-symbolic");
    }
    return QStringLiteral("audio-speakers-symbolic");
}

void DockAudioClient::ensureConnected()
{
    if (m_destroying || m_ctx) {
        return;
    }
    if (QGuiApplication::platformName() == QLatin1String("offscreen")) {
        return;
    }

    if (!m_mainloop) {
        m_mainloop = pa_glib_mainloop_new(nullptr);
        if (!m_mainloop) {
            return;
        }
    }

    pa_mainloop_api *api = pa_glib_mainloop_get_api(m_mainloop);
    if (!api) {
        return;
    }

    m_ctx = pa_context_new(api, "AgildoDock");
    if (!m_ctx) {
        scheduleReconnect();
        return;
    }

    pa_context_set_state_callback(m_ctx, &DockAudioClient::onContextState, this);
    pa_context_set_subscribe_callback(
        m_ctx,
        [](pa_context *ctx, pa_subscription_event_type_t type, uint32_t idx, void *userdata) {
            onSubscribeEvent(ctx, static_cast<int>(type), idx, userdata);
        },
        this);

    if (pa_context_connect(m_ctx, nullptr, PA_CONTEXT_NOAUTOSPAWN, nullptr) < 0) {
        cleanupContext();
        scheduleReconnect();
    }
}

void DockAudioClient::refresh()
{
    if (!m_ctx && !m_ready && m_reconnectTimer && m_reconnectTimer->isActive()) {
        m_reconnectTimer->stop();
        m_reconnectAttempt = 0;
    }
    ensureConnected();
    if (!m_ready) {
        return;
    }
    requestServerInfo();
    requestSinksList();
}

void DockAudioClient::cleanupContext()
{
    m_ready = false;
    if (m_refreshCoalesceTimer) {
        m_refreshCoalesceTimer->stop();
    }
    ++m_sinksRequestGen;
    if (m_ctx) {
        pa_context_set_state_callback(m_ctx, nullptr, nullptr);
        pa_context_set_subscribe_callback(m_ctx, nullptr, nullptr);
        pa_context_disconnect(m_ctx);
        pa_context_unref(m_ctx);
        m_ctx = nullptr;
    }
}

void DockAudioClient::scheduleReconnect()
{
    if (m_destroying || !m_reconnectTimer) {
        return;
    }
    const int shift = qBound(0, m_reconnectAttempt, kReconnectMaxShift);
    const int delayMs = qMin(kReconnectCapMs, kReconnectBaseMs * (1 << shift));
    if (m_reconnectAttempt < kReconnectMaxShift) {
        ++m_reconnectAttempt;
    }
    m_reconnectTimer->start(delayMs);
}

void DockAudioClient::scheduleEventRefresh()
{
    if (!m_destroying && m_ready && m_refreshCoalesceTimer) {
        m_refreshCoalesceTimer->start();
    }
}

void DockAudioClient::onContextState(pa_context *ctx, void *userdata)
{
    auto *self = static_cast<DockAudioClient *>(userdata);
    if (self && !self->m_destroying) {
        self->handleContextState(ctx);
    }
}

void DockAudioClient::handleContextState(pa_context *ctx)
{
    if (ctx != m_ctx) {
        return;
    }
    const pa_context_state_t state = pa_context_get_state(ctx);
    if (state == PA_CONTEXT_READY) {
        m_ready = true;
        m_reconnectAttempt = 0;

        const pa_subscription_mask_t mask =
            static_cast<pa_subscription_mask_t>(PA_SUBSCRIPTION_MASK_SINK | PA_SUBSCRIPTION_MASK_SERVER);
        if (pa_operation *op = pa_context_subscribe(m_ctx, mask, nullptr, nullptr)) {
            pa_operation_unref(op);
        }
        requestServerInfo();
        requestSinksList();
        return;
    }

    if (state == PA_CONTEXT_FAILED || state == PA_CONTEXT_TERMINATED) {
        cleanupContext();
        scheduleReconnect();
    }
}

void DockAudioClient::onSubscribeEvent(pa_context *ctx, int type, uint32_t idx, void *userdata)
{
    Q_UNUSED(idx);
    auto *self = static_cast<DockAudioClient *>(userdata);
    if (!self || self->m_destroying || ctx != self->m_ctx) {
        return;
    }
    const int facility = type & PA_SUBSCRIPTION_EVENT_FACILITY_MASK;
    if (facility == PA_SUBSCRIPTION_EVENT_SERVER || facility == PA_SUBSCRIPTION_EVENT_SINK) {
        self->scheduleEventRefresh();
    }
}

void DockAudioClient::requestServerInfo()
{
    if (!m_ctx || !m_ready) {
        return;
    }
    if (pa_operation *op = pa_context_get_server_info(m_ctx, &DockAudioClient::onServerInfo, this)) {
        pa_operation_unref(op);
    }
}

namespace
{
struct SinksListRequest {
    QPointer<DockAudioClient> client;
    quint64 generation = 0;
    QVariantList sinks;
};
} // namespace

void DockAudioClient::requestSinksList()
{
    if (!m_ctx || !m_ready) {
        return;
    }
    const quint64 gen = ++m_sinksRequestGen;
    auto *req = new SinksListRequest{this, gen, {}};
    if (pa_operation *op = pa_context_get_sink_info_list(m_ctx, &DockAudioClient::onSinkInfo, req)) {
        pa_operation_unref(op);
    } else {
        delete req;
    }
}

void DockAudioClient::onServerInfo(pa_context *ctx, const pa_server_info *info, void *userdata)
{
    auto *self = static_cast<DockAudioClient *>(userdata);
    if (self && !self->m_destroying && ctx == self->m_ctx && info) {
        self->handleServerInfo(info);
    }
}

void DockAudioClient::handleServerInfo(const pa_server_info *info)
{
    const QString nextDef = QString::fromUtf8(info->default_sink_name ? info->default_sink_name : "").trimmed();
    if (nextDef.isEmpty() || nextDef == m_defaultSinkName) {
        return;
    }
    m_defaultSinkName = nextDef;
    updateActiveFlagsInSinks();
}

void DockAudioClient::onSinkInfo(pa_context *ctx, const pa_sink_info *info, int eol, void *userdata)
{
    auto *req = static_cast<SinksListRequest *>(userdata);
    if (!req) {
        return;
    }
    DockAudioClient *self = req->client.data();
    const bool valid = self && !self->m_destroying && ctx == self->m_ctx && req->generation == self->m_sinksRequestGen;
    if (valid) {
        self->handleSinkInfo(info, eol, req->sinks);
    }
    if (eol != 0) {
        delete req;
    }
}

void DockAudioClient::handleSinkInfo(const pa_sink_info *info, int eol, QVariantList &accum)
{
    if (eol > 0) {
        if (accum != m_sinks) {
            m_sinks = std::move(accum);
            emit outputsChanged(m_sinks, m_defaultSinkName);
        }
        return;
    }
    if (eol < 0 || !info || !info->name) {
        return;
    }

    const QString name = QString::fromUtf8(info->name).trimmed();
    if (name.isEmpty()) {
        return;
    }

    QString nick;
    QString iconProp;
    QString busProp;
    if (info->proplist) {
        if (const char *s = pa_proplist_gets(info->proplist, "node.nick")) {
            nick = QString::fromUtf8(s).trimmed();
        }
        if (const char *s = pa_proplist_gets(info->proplist, "device.icon_name")) {
            iconProp = QString::fromUtf8(s).trimmed();
        }
        if (const char *s = pa_proplist_gets(info->proplist, "device.bus")) {
            busProp = QString::fromUtf8(s).trimmed();
        }
    }

    QString label = nick;
    if (label.isEmpty() && info->description) {
        label = QString::fromUtf8(info->description).trimmed();
    }
    if (label.isEmpty()) {
        label = name;
    }

    const bool isDefault = (!m_defaultSinkName.isEmpty() && name == m_defaultSinkName);
    if (isDefault) {
        const int nextPct = volumeFromPa(pa_cvolume_avg(&info->volume));
        const bool nextMuted = (info->mute != 0);
        m_defaultChannels = qBound(1, static_cast<int>(info->volume.channels), static_cast<int>(PA_CHANNELS_MAX));
        if (nextPct != m_volumePercent || nextMuted != m_muted) {
            m_volumePercent = nextPct;
            m_muted = nextMuted;
            emit audioChanged(m_volumePercent, m_muted);
        }
    }

    QVariantMap entry;
    entry.insert(QStringLiteral("name"), name);
    entry.insert(QStringLiteral("label"), label);
    entry.insert(QStringLiteral("iconName"), iconNameForSink(name, label, iconProp, busProp));
    entry.insert(QStringLiteral("active"), isDefault);
    accum.append(entry);
}

void DockAudioClient::updateActiveFlagsInSinks()
{
    bool changed = false;
    for (int i = 0; i < m_sinks.size(); ++i) {
        QVariantMap item = m_sinks.at(i).toMap();
        const bool active =
            (!m_defaultSinkName.isEmpty() && item.value(QStringLiteral("name")).toString() == m_defaultSinkName);
        if (item.value(QStringLiteral("active")).toBool() != active) {
            item.insert(QStringLiteral("active"), active);
            m_sinks[i] = item;
            changed = true;
        }
    }
    if (changed) {
        emit outputsChanged(m_sinks, m_defaultSinkName);
    }
    requestSinksList();
}

void DockAudioClient::setVolumePercent(int percent)
{
    const int clamped = qBound(0, percent, 150);
    const bool nextMuted = (clamped > 0) ? false : m_muted;
    if (m_volumePercent != clamped || m_muted != nextMuted) {
        m_volumePercent = clamped;
        m_muted = nextMuted;
        emit audioChanged(m_volumePercent, m_muted);
    }

    if (!m_ctx && !m_ready && m_reconnectTimer && m_reconnectTimer->isActive()) {
        m_reconnectTimer->stop();
        m_reconnectAttempt = 0;
    }
    ensureConnected();
    if (!m_ctx || !m_ready) {
        return;
    }

    const QByteArray sinkBytes =
        (m_defaultSinkName.isEmpty() ? QStringLiteral("@DEFAULT_SINK@") : m_defaultSinkName).toUtf8();

    if (clamped > 0) {
        if (pa_operation *muteOp =
                pa_context_set_sink_mute_by_name(m_ctx, sinkBytes.constData(), 0, nullptr, nullptr)) {
            pa_operation_unref(muteOp);
        }
    }

    pa_cvolume cvol;
    pa_cvolume_set(&cvol, qBound(1, m_defaultChannels, static_cast<int>(PA_CHANNELS_MAX)),
                   paVolumeFromPercent(clamped));
    if (pa_operation *volOp =
            pa_context_set_sink_volume_by_name(m_ctx, sinkBytes.constData(), &cvol, nullptr, nullptr)) {
        pa_operation_unref(volOp);
    }
}

void DockAudioClient::adjustVolumeDelta(int deltaPercent)
{
    setVolumePercent(m_volumePercent + deltaPercent);
}

void DockAudioClient::toggleMute()
{
    const bool nextMuted = !m_muted;
    m_muted = nextMuted;
    emit audioChanged(m_volumePercent, m_muted);

    if (!m_ctx && !m_ready && m_reconnectTimer && m_reconnectTimer->isActive()) {
        m_reconnectTimer->stop();
        m_reconnectAttempt = 0;
    }
    ensureConnected();
    if (!m_ctx || !m_ready) {
        return;
    }

    const QByteArray sinkBytes =
        (m_defaultSinkName.isEmpty() ? QStringLiteral("@DEFAULT_SINK@") : m_defaultSinkName).toUtf8();
    if (pa_operation *op =
            pa_context_set_sink_mute_by_name(m_ctx, sinkBytes.constData(), nextMuted ? 1 : 0, nullptr, nullptr)) {
        pa_operation_unref(op);
    }
}

void DockAudioClient::setDefaultSink(const QString &sinkName)
{
    const QString target = sinkName.trimmed();
    if (target.isEmpty()) {
        return;
    }

    m_defaultSinkName = target;
    updateActiveFlagsInSinks();

    if (!m_ctx && !m_ready && m_reconnectTimer && m_reconnectTimer->isActive()) {
        m_reconnectTimer->stop();
        m_reconnectAttempt = 0;
    }
    ensureConnected();
    if (!m_ctx || !m_ready) {
        return;
    }

    const QByteArray sinkBytes = target.toUtf8();
    if (pa_operation *op = pa_context_set_default_sink(m_ctx, sinkBytes.constData(), nullptr, nullptr)) {
        pa_operation_unref(op);
    }
}
