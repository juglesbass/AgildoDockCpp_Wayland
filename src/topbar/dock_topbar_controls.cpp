#include "dock_topbar_backend.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QStandardPaths>

#include <KConfigGroup>
#include <KSharedConfig>

#include <algorithm>
#include <optional>

// ────────────────────────── Centro de Controle ──────────────────────────

void DockTopBarBackend::refreshControlCenter()
{
    refreshAudio();
    refreshAudioOutputs();
    refreshBrightness();
    refreshNightLight();
    refreshPowerProfile();
    refreshNetwork();
    refreshBluetooth();
    refreshMprisPlayers();
    refreshBattery();
}

void DockTopBarBackend::refreshAudio()
{
    if (m_audioRefreshPending) {
        return;
    }
    const QString wpctlExe = QStandardPaths::findExecutable(QStringLiteral("wpctl"));
    if (wpctlExe.isEmpty()) {
        return;
    }
    m_audioRefreshPending = true;
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        m_audioRefreshPending = false;
        const QString out = QString::fromUtf8(proc->readAllStandardOutput()).trimmed();
        proc->deleteLater();
        if (exitCode != 0 || out.isEmpty()) {
            return;
        }
        static const QRegularExpression re(QStringLiteral(R"(Volume:\s*([0-9]+(?:\.[0-9]+)?))"));
        const QRegularExpressionMatch m = re.match(out);
        if (!m.hasMatch()) {
            return;
        }
        const int nextPct = qBound(0, qRound(m.captured(1).toDouble() * 100.0), 150);
        const bool nextMuted = out.contains(QLatin1String("MUTED"), Qt::CaseInsensitive);
        if (nextPct != m_volumePercent || nextMuted != m_volumeMuted) {
            m_volumePercent = nextPct;
            m_volumeMuted = nextMuted;
            emit audioChanged();
        }
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError err) {
        if (err == QProcess::FailedToStart) {
            m_audioRefreshPending = false;
            proc->deleteLater();
        }
    });
    proc->start(wpctlExe, {QStringLiteral("get-volume"), QStringLiteral("@DEFAULT_AUDIO_SINK@")});
}

void DockTopBarBackend::setVolumePercent(int percent)
{
    const int clamped = qBound(0, percent, 150);
    if (m_volumePercent != clamped || (clamped > 0 && m_volumeMuted)) {
        m_volumePercent = clamped;
        if (clamped > 0) {
            m_volumeMuted = false;
        }
        emit audioChanged();
    }
    const QString pctArg = QString::number(clamped) + QLatin1Char('%');
    if (!QStandardPaths::findExecutable(QStringLiteral("wpctl")).isEmpty()) {
        QProcess::startDetached(QStringLiteral("wpctl"), {QStringLiteral("set-mute"),
                                                          QStringLiteral("@DEFAULT_AUDIO_SINK@"), QStringLiteral("0")});
        QProcess::startDetached(QStringLiteral("wpctl"),
                                {QStringLiteral("set-volume"), QStringLiteral("@DEFAULT_AUDIO_SINK@"), pctArg});
    } else if (!QStandardPaths::findExecutable(QStringLiteral("pactl")).isEmpty()) {
        QProcess::startDetached(QStringLiteral("pactl"),
                                {QStringLiteral("set-sink-volume"), QStringLiteral("@DEFAULT_SINK@"), pctArg});
    }
}

void DockTopBarBackend::adjustVolumeStep(int deltaSteps)
{
    if (deltaSteps == 0) {
        return;
    }
    setVolumePercent(m_volumePercent + deltaSteps * 5);
    if (!m_controlCenterOpen) {
        const QString icon = (m_volumeMuted || m_volumePercent == 0)
                                 ? QStringLiteral("audio-volume-muted-symbolic")
                                 : (m_volumePercent < 40 ? QStringLiteral("audio-volume-low-symbolic")
                                                         : QStringLiteral("audio-volume-high-symbolic"));
        triggerOsd(icon, QStringLiteral("Volume"), qMin(100, m_volumePercent),
                   QString::number(m_volumePercent) + QLatin1Char('%'), m_volumeMuted);
    }
}

void DockTopBarBackend::toggleMute()
{
    m_volumeMuted = !m_volumeMuted;
    emit audioChanged();
    if (!m_controlCenterOpen) {
        const QString icon = (m_volumeMuted || m_volumePercent == 0)
                                 ? QStringLiteral("audio-volume-muted-symbolic")
                                 : (m_volumePercent < 40 ? QStringLiteral("audio-volume-low-symbolic")
                                                         : QStringLiteral("audio-volume-high-symbolic"));
        triggerOsd(icon, QStringLiteral("Volume"), m_volumeMuted ? 0 : qMin(100, m_volumePercent),
                   m_volumeMuted ? QStringLiteral("Mudo") : (QString::number(m_volumePercent) + QLatin1Char('%')),
                   m_volumeMuted);
    }
    if (!QStandardPaths::findExecutable(QStringLiteral("wpctl")).isEmpty()) {
        QProcess::startDetached(
            QStringLiteral("wpctl"),
            {QStringLiteral("set-mute"), QStringLiteral("@DEFAULT_AUDIO_SINK@"), QStringLiteral("toggle")});
        QTimer::singleShot(150, this, &DockTopBarBackend::refreshAudio);
    } else if (!QStandardPaths::findExecutable(QStringLiteral("pactl")).isEmpty()) {
        QProcess::startDetached(QStringLiteral("pactl"), {QStringLiteral("set-sink-mute"),
                                                          QStringLiteral("@DEFAULT_SINK@"), QStringLiteral("toggle")});
    }
}

void DockTopBarBackend::refreshAudioOutputs()
{
    if (m_audioOutputsPending) {
        return;
    }
    const QString pactlExe = QStandardPaths::findExecutable(QStringLiteral("pactl"));
    if (pactlExe.isEmpty()) {
        return;
    }
    m_audioOutputsPending = true;

    auto *defProc = new QProcess(this);
    connect(defProc, &QProcess::finished, this, [this, defProc, pactlExe](int exitCode, QProcess::ExitStatus) {
        const QString defaultSink =
            (exitCode == 0) ? QString::fromUtf8(defProc->readAllStandardOutput()).trimmed() : QString();
        defProc->deleteLater();

        auto *listProc = new QProcess(this);
        connect(listProc, &QProcess::finished, this, [this, listProc, defaultSink](int listExit, QProcess::ExitStatus) {
            m_audioOutputsPending = false;
            const QByteArray rawJson = (listExit == 0) ? listProc->readAllStandardOutput() : QByteArray();
            listProc->deleteLater();
            if (rawJson.isEmpty()) {
                return;
            }
            const QVariantList nextOutputs = parsePactlSinksJson(rawJson, defaultSink);
            if (nextOutputs != m_audioOutputs || defaultSink != m_defaultAudioOutputName) {
                m_defaultAudioOutputName = defaultSink;
                m_audioOutputs = nextOutputs;
                emit audioOutputsChanged();
            }
        });
        connect(listProc, &QProcess::errorOccurred, this, [this, listProc](QProcess::ProcessError) {
            m_audioOutputsPending = false;
            listProc->deleteLater();
        });
        listProc->start(
            pactlExe, {QStringLiteral("-f"), QStringLiteral("json"), QStringLiteral("list"), QStringLiteral("sinks")});
    });
    connect(defProc, &QProcess::errorOccurred, this, [this, defProc](QProcess::ProcessError) {
        m_audioOutputsPending = false;
        defProc->deleteLater();
    });
    defProc->start(pactlExe, {QStringLiteral("get-default-sink")});
}

void DockTopBarBackend::setDefaultAudioOutput(const QString &sinkName)
{
    const QString target = sinkName.trimmed();
    if (target.isEmpty()) {
        return;
    }
    const QString pactlExe = QStandardPaths::findExecutable(QStringLiteral("pactl"));
    if (pactlExe.isEmpty()) {
        return;
    }

    m_defaultAudioOutputName = target;
    for (int i = 0; i < m_audioOutputs.size(); ++i) {
        QVariantMap item = m_audioOutputs.at(i).toMap();
        item.insert(QStringLiteral("active"), item.value(QStringLiteral("name")).toString() == target);
        m_audioOutputs[i] = item;
    }
    emit audioOutputsChanged();

    QProcess::startDetached(pactlExe, {QStringLiteral("set-default-sink"), target});
    QTimer::singleShot(220, this, [this]() {
        refreshAudio();
        refreshAudioOutputs();
    });
}

// ────────────────────────── Luz Noturna (KWin NightLight) ──────────────────────────

namespace
{

void writeNightLightConfig(std::optional<bool> active, std::optional<int> kelvin, bool setConstantMode)
{
    KSharedConfig::Ptr cfg = KSharedConfig::openConfig(QStringLiteral("kwinrc"));
    if (!cfg) {
        return;
    }
    cfg->reparseConfiguration();
    KConfigGroup group = cfg->group(QStringLiteral("NightColor"));
    if (setConstantMode) {
        group.writeEntry(QStringLiteral("Mode"), QStringLiteral("Constant"));
    }
    if (kelvin.has_value()) {
        group.writeEntry(QStringLiteral("NightTemperature"), *kelvin);
    }
    if (active.has_value()) {
        group.writeEntry(QStringLiteral("Active"), *active);
    }
    group.sync();
}

void reconfigureKWinAsync()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/KWin"),
                                                      QStringLiteral("org.kde.KWin"), QStringLiteral("reconfigure"));
    bus.asyncCall(msg);
}

int readSavedNightLightTempFromKwinrc(int fallbackKelvin)
{
    KSharedConfig::Ptr cfg = KSharedConfig::openConfig(QStringLiteral("kwinrc"));
    if (!cfg) {
        return fallbackKelvin;
    }
    cfg->reparseConfiguration();
    const KConfigGroup group = cfg->group(QStringLiteral("NightColor"));
    const int v = group.readEntry(QStringLiteral("NightTemperature"), fallbackKelvin);
    return (v >= 2000 && v <= 6000) ? v : fallbackKelvin;
}

} // namespace

void DockTopBarBackend::refreshNightLight()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg =
        QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/org/kde/KWin/NightLight"),
                                       QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("GetAll"));
    msg << QStringLiteral("org.kde.KWin.NightLight");

    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(msg, 800), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w]() {
        const QDBusPendingReply<QVariantMap> rep = *w;
        w->deleteLater();
        if (rep.isError()) {
            if (m_nightLightAvailable) {
                m_nightLightAvailable = false;
                m_nightLightActive = false;
                emit nightLightChanged();
            }
            return;
        }
        const QVariantMap props = rep.value();
        const bool avail = props.value(QStringLiteral("available"), true).toBool();
        const bool active =
            props.value(QStringLiteral("enabled")).toBool() || props.value(QStringLiteral("running")).toBool();
        int temp = m_nightLightTemperature;
        if (active) {
            const int targetT = props.value(QStringLiteral("targetTemperature")).toInt();
            const int curT = props.value(QStringLiteral("currentTemperature")).toInt();
            const int chosen = (targetT >= 2000 && targetT <= 6000) ? targetT : curT;
            if (chosen >= 2000 && chosen <= 6000) {
                temp = qBound(2500, chosen, 5500);
            }
        } else {
            temp = qBound(2500, readSavedNightLightTempFromKwinrc(m_nightLightTemperature), 5500);
        }

        if (avail != m_nightLightAvailable || active != m_nightLightActive || temp != m_nightLightTemperature) {
            m_nightLightAvailable = avail;
            m_nightLightActive = active;
            m_nightLightTemperature = temp;
            emit nightLightChanged();
        }
    });
}

void DockTopBarBackend::onNightLightPropertiesChanged(const QString &iface, const QVariantMap &changed,
                                                      const QStringList &invalidated)
{
    Q_UNUSED(changed);
    Q_UNUSED(invalidated);
    if (!m_enabled || iface != QLatin1String("org.kde.KWin.NightLight")) {
        return;
    }
    refreshNightLight();
}

void DockTopBarBackend::toggleNightLight()
{
    if (!m_nightLightAvailable) {
        return;
    }
    const bool nextActive = !m_nightLightActive;
    m_nightLightActive = nextActive;
    emit nightLightChanged();

    writeNightLightConfig(nextActive,
                          nextActive ? std::optional<int>(qBound(2500, m_nightLightTemperature, 5500)) : std::nullopt,
                          nextActive);
    reconfigureKWinAsync();
    QTimer::singleShot(250, this, &DockTopBarBackend::refreshNightLight);
}

void DockTopBarBackend::setNightLightTemperature(int kelvin)
{
    if (!m_nightLightAvailable) {
        return;
    }
    const int clamped = qBound(2500, kelvin, 5500);
    if (clamped != m_nightLightTemperature) {
        m_nightLightTemperature = clamped;
        emit nightLightChanged();
    }

    // Pré-visualização instantânea em tempo real enquanto arrasta o controle
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (bus.isConnected()) {
        QDBusMessage prevMsg =
            QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/org/kde/KWin/NightLight"),
                                           QStringLiteral("org.kde.KWin.NightLight"), QStringLiteral("preview"));
        prevMsg << static_cast<uint>(clamped);
        bus.asyncCall(prevMsg);
    }

    m_pendingNightLightTemp = clamped;
    if (m_nightLightTempTimer) {
        m_nightLightTempTimer->start();
    }
}

void DockTopBarBackend::commitPendingNightLightTemp()
{
    if (m_pendingNightLightTemp < 0) {
        return;
    }
    const int kelvin = qBound(2500, m_pendingNightLightTemp, 5500);
    m_pendingNightLightTemp = -1;

    writeNightLightConfig(m_nightLightActive ? std::optional<bool>(true) : std::nullopt, kelvin, m_nightLightActive);

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (bus.isConnected()) {
        QDBusMessage stopMsg =
            QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/org/kde/KWin/NightLight"),
                                           QStringLiteral("org.kde.KWin.NightLight"), QStringLiteral("stopPreview"));
        bus.asyncCall(stopMsg);
    }
    reconfigureKWinAsync();
    QTimer::singleShot(250, this, &DockTopBarBackend::refreshNightLight);
}

void DockTopBarBackend::refreshBrightness()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }

    // 1) API moderna do KDE Plasma 6 (org.kde.ScreenBrightness): suporta tanto laptops quanto monitores HDMI/DP via DDC/CI e KWin!
    QDBusMessage listMsg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.ScreenBrightness"), QStringLiteral("/org/kde/ScreenBrightness"),
        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Get"));
    listMsg << QStringLiteral("org.kde.ScreenBrightness") << QStringLiteral("DisplaysDBusNames");

    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(listMsg, 800), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
        const QDBusPendingReply<QDBusVariant> reply = *watcher;
        watcher->deleteLater();
        if (reply.isError()) {
            refreshBrightnessLegacy();
            return;
        }
        const QStringList displays = reply.value().variant().toStringList();
        if (displays.isEmpty()) {
            refreshBrightnessLegacy();
            return;
        }
        const QString dispName = displays.first();
        QDBusMessage propMsg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.ScreenBrightness"), QStringLiteral("/org/kde/ScreenBrightness/") + dispName,
            QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("GetAll"));
        propMsg << QStringLiteral("org.kde.ScreenBrightness.Display");

        auto *dw = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(propMsg, 800), this);
        connect(dw, &QDBusPendingCallWatcher::finished, this, [this, dw, dispName]() {
            const QDBusPendingReply<QVariantMap> drep = *dw;
            dw->deleteLater();
            if (drep.isError()) {
                refreshBrightnessLegacy();
                return;
            }
            const QVariantMap props = drep.value();
            const int maxVal = props.value(QStringLiteral("MaxBrightness")).toInt();
            const int curVal = props.value(QStringLiteral("Brightness")).toInt();
            const QString label = props.value(QStringLiteral("Label")).toString().trimmed();
            const bool avail = (maxVal > 0);
            const int pct = avail ? qBound(0, qRound((curVal * 100.0) / maxVal), 100) : 100;

            m_brightnessUsesModernApi = avail;
            m_brightnessDisplayName = avail ? dispName : QString();
            m_brightnessMax = maxVal;
            if (avail != m_hasBrightness || pct != m_brightnessPercent || label != m_brightnessDisplayLabel) {
                m_hasBrightness = avail;
                m_brightnessPercent = pct;
                m_brightnessDisplayLabel = label;
                emit brightnessChanged();
            }
        });
    });
}

void DockTopBarBackend::refreshBrightnessLegacy()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    // Fallback PowerDevil legado: brightnessMax() e brightness() são MÉTODOS (não propriedades).
    QDBusMessage maxMsg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.Solid.PowerManagement"),
        QStringLiteral("/org/kde/Solid/PowerManagement/Actions/BrightnessControl"),
        QStringLiteral("org.kde.Solid.PowerManagement.Actions.BrightnessControl"), QStringLiteral("brightnessMax"));
    auto *wMax = new QDBusPendingCallWatcher(bus.asyncCall(maxMsg, 800), this);
    connect(wMax, &QDBusPendingCallWatcher::finished, this, [this, wMax]() {
        const QDBusPendingReply<int> maxReply = *wMax;
        wMax->deleteLater();
        if (maxReply.isError() || maxReply.value() <= 0) {
            m_brightnessUsesModernApi = false;
            m_brightnessDisplayName.clear();
            if (m_hasBrightness) {
                m_hasBrightness = false;
                m_brightnessDisplayLabel.clear();
                emit brightnessChanged();
            }
            return;
        }
        const int maxVal = maxReply.value();
        QDBusMessage curMsg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.Solid.PowerManagement"),
            QStringLiteral("/org/kde/Solid/PowerManagement/Actions/BrightnessControl"),
            QStringLiteral("org.kde.Solid.PowerManagement.Actions.BrightnessControl"), QStringLiteral("brightness"));
        auto *wCur = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(curMsg, 800), this);
        connect(wCur, &QDBusPendingCallWatcher::finished, this, [this, wCur, maxVal]() {
            const QDBusPendingReply<int> curReply = *wCur;
            wCur->deleteLater();
            if (curReply.isError()) {
                return;
            }
            const int pct = qBound(0, qRound((curReply.value() * 100.0) / maxVal), 100);
            m_brightnessUsesModernApi = false;
            m_brightnessDisplayName.clear();
            m_brightnessMax = maxVal;
            if (!m_hasBrightness || pct != m_brightnessPercent || !m_brightnessDisplayLabel.isEmpty()) {
                m_hasBrightness = true;
                m_brightnessPercent = pct;
                m_brightnessDisplayLabel.clear();
                emit brightnessChanged();
            }
        });
    });
}

void DockTopBarBackend::onScreenBrightnessChanged(const QString &displayName, int brightness, const QString &clientName,
                                                  const QString &context)
{
    Q_UNUSED(clientName);
    Q_UNUSED(context);
    if (!m_enabled || !m_brightnessUsesModernApi || displayName != m_brightnessDisplayName || m_brightnessMax <= 0) {
        return;
    }
    const int pct = qBound(0, qRound((brightness * 100.0) / m_brightnessMax), 100);
    if (pct != m_brightnessPercent) {
        m_brightnessPercent = pct;
        emit brightnessChanged();
        if (m_osdHydrated && !m_controlCenterOpen) {
            triggerOsd(QStringLiteral("display-brightness-symbolic"), QStringLiteral("Brilho"), pct,
                       QString::number(pct) + QLatin1Char('%'), false);
        }
    }
}

void DockTopBarBackend::onScreenBrightnessRangeChanged(const QString &displayName, int maxBrightness, int brightness)
{
    if (!m_enabled || !m_brightnessUsesModernApi || displayName != m_brightnessDisplayName || maxBrightness <= 0) {
        return;
    }
    m_brightnessMax = maxBrightness;
    const int pct = qBound(0, qRound((brightness * 100.0) / m_brightnessMax), 100);
    if (!m_hasBrightness || pct != m_brightnessPercent) {
        m_hasBrightness = true;
        m_brightnessPercent = pct;
        emit brightnessChanged();
    }
}

void DockTopBarBackend::setBrightnessPercent(int percent)
{
    const int clamped = qBound(5, percent, 100);
    if (m_brightnessPercent != clamped) {
        m_brightnessPercent = clamped;
        emit brightnessChanged();
    }
    if (!m_hasBrightness || m_brightnessMax <= 0) {
        return;
    }
    m_pendingBrightnessPercent = clamped;
    if (m_brightnessApplyTimer && !m_brightnessApplyTimer->isActive()) {
        m_brightnessApplyTimer->start();
    }
}

void DockTopBarBackend::flushPendingBrightness()
{
    if (m_pendingBrightnessPercent < 0 || !m_hasBrightness || m_brightnessMax <= 0) {
        return;
    }
    const int targetPct = m_pendingBrightnessPercent;
    m_pendingBrightnessPercent = -1;

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    const int rawTarget = qBound(1, qRound((targetPct / 100.0) * m_brightnessMax), m_brightnessMax);
    if (m_brightnessUsesModernApi && !m_brightnessDisplayName.isEmpty()) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.ScreenBrightness"),
            QStringLiteral("/org/kde/ScreenBrightness/") + m_brightnessDisplayName,
            QStringLiteral("org.kde.ScreenBrightness.Display"), QStringLiteral("SetBrightness"));
        // Flag 1 = SuppressIndicator (evita spam de OSD do KDE durante o arrasto do slider)
        msg << rawTarget << static_cast<uint>(1u);
        bus.asyncCall(msg);
        return;
    }

    QDBusMessage msg =
        QDBusMessage::createMethodCall(QStringLiteral("org.kde.Solid.PowerManagement"),
                                       QStringLiteral("/org/kde/Solid/PowerManagement/Actions/BrightnessControl"),
                                       QStringLiteral("org.kde.Solid.PowerManagement.Actions.BrightnessControl"),
                                       QStringLiteral("setBrightnessSilent"));
    msg << rawTarget;
    bus.asyncCall(msg);
}
