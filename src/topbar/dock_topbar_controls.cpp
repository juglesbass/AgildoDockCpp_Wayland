#include "dock_topbar_backend.h"
#include "dock_hyprland_helper.h"

#include <QClipboard>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>

#include <KConfigGroup>
#include <KSharedConfig>

#include <algorithm>
#include <fcntl.h>
#include <optional>
#include <unistd.h>

namespace
{

static QString readFirstLineFile(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    return QString::fromUtf8(f.readLine()).trimmed();
}

} // namespace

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

// ────────────────────────── Perfil de Energia ──────────────────────────

void DockTopBarBackend::refreshPowerProfile()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        refreshPowerProfileUPower();
        return;
    }

    QDBusMessage choicesMsg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.Solid.PowerManagement"),
        QStringLiteral("/org/kde/Solid/PowerManagement/Actions/PowerProfile"),
        QStringLiteral("org.kde.Solid.PowerManagement.Actions.PowerProfile"), QStringLiteral("profileChoices"));
    auto *wChoices = new QDBusPendingCallWatcher(bus.asyncCall(choicesMsg, 800), this);
    connect(wChoices, &QDBusPendingCallWatcher::finished, this, [this, wChoices]() {
        const QDBusPendingReply<QStringList> rep = *wChoices;
        wChoices->deleteLater();
        if (rep.isError() || rep.value().isEmpty()) {
            refreshPowerProfileUPower();
            return;
        }
        const QStringList choices = rep.value();
        QDBusMessage curMsg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.Solid.PowerManagement"),
            QStringLiteral("/org/kde/Solid/PowerManagement/Actions/PowerProfile"),
            QStringLiteral("org.kde.Solid.PowerManagement.Actions.PowerProfile"), QStringLiteral("currentProfile"));
        auto *wCur = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(curMsg, 800), this);
        connect(wCur, &QDBusPendingCallWatcher::finished, this, [this, wCur, choices]() {
            const QDBusPendingReply<QString> curRep = *wCur;
            wCur->deleteLater();
            if (curRep.isError()) {
                refreshPowerProfileUPower();
                return;
            }
            m_powerProfileUsesPowerDevil = true;
            const QString nextCur = curRep.value();
            if (choices != m_powerProfileChoices || nextCur != m_powerProfile) {
                m_powerProfileChoices = choices;
                m_powerProfile = nextCur;
                emit powerProfileChanged();
            }
        });
    });
}

void DockTopBarBackend::refreshPowerProfileUPower()
{
    QDBusConnection sys = QDBusConnection::systemBus();
    if (!sys.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.UPower.PowerProfiles"), QStringLiteral("/org/freedesktop/UPower/PowerProfiles"),
        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("GetAll"));
    msg << QStringLiteral("org.freedesktop.UPower.PowerProfiles");
    auto *w = new QDBusPendingCallWatcher(sys.asyncCall(msg, 800), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w]() {
        const QDBusPendingReply<QVariantMap> rep = *w;
        w->deleteLater();
        if (rep.isError()) {
            if (!m_powerProfileChoices.isEmpty()) {
                m_powerProfileChoices.clear();
                m_powerProfile.clear();
                emit powerProfileChanged();
            }
            return;
        }
        const QVariantMap props = rep.value();
        const QString active = props.value(QStringLiteral("ActiveProfile")).toString();
        QStringList choices;
        const QVariant profilesVar = props.value(QStringLiteral("Profiles"));
        if (profilesVar.canConvert<QDBusArgument>()) {
            const QDBusArgument arg = profilesVar.value<QDBusArgument>();
            arg.beginArray();
            while (!arg.atEnd()) {
                QVariantMap entry;
                arg >> entry;
                const QString p = entry.value(QStringLiteral("Profile")).toString();
                if (!p.isEmpty() && !choices.contains(p)) {
                    choices.append(p);
                }
            }
            arg.endArray();
        }
        if (choices.isEmpty() && !active.isEmpty()) {
            choices = {QStringLiteral("power-saver"), QStringLiteral("balanced"), QStringLiteral("performance")};
        }
        m_powerProfileUsesPowerDevil = false;
        if (choices != m_powerProfileChoices || active != m_powerProfile) {
            m_powerProfileChoices = choices;
            m_powerProfile = active;
            emit powerProfileChanged();
        }
    });
}

void DockTopBarBackend::onPowerProfileChanged(const QString &profile)
{
    if (!m_enabled || profile.isEmpty() || profile == m_powerProfile) {
        return;
    }
    m_powerProfile = profile;
    emit powerProfileChanged();
}

void DockTopBarBackend::onUPowerProfilesChanged(const QString &iface, const QVariantMap &changed,
                                                const QStringList &invalidated)
{
    Q_UNUSED(invalidated);
    if (!m_enabled || iface != QLatin1String("org.freedesktop.UPower.PowerProfiles")) {
        return;
    }
    if (changed.contains(QStringLiteral("ActiveProfile"))) {
        const QString next = changed.value(QStringLiteral("ActiveProfile")).toString();
        if (!next.isEmpty() && next != m_powerProfile) {
            m_powerProfile = next;
            emit powerProfileChanged();
        }
    }
}

void DockTopBarBackend::setPowerProfile(const QString &profile)
{
    if (profile.isEmpty() || !m_powerProfileChoices.contains(profile)) {
        return;
    }
    if (m_powerProfile != profile) {
        m_powerProfile = profile;
        emit powerProfileChanged();
    }
    if (m_powerProfileUsesPowerDevil) {
        QDBusConnection bus = QDBusConnection::sessionBus();
        if (bus.isConnected()) {
            QDBusMessage msg = QDBusMessage::createMethodCall(
                QStringLiteral("org.kde.Solid.PowerManagement"),
                QStringLiteral("/org/kde/Solid/PowerManagement/Actions/PowerProfile"),
                QStringLiteral("org.kde.Solid.PowerManagement.Actions.PowerProfile"), QStringLiteral("setProfile"));
            msg << profile;
            bus.asyncCall(msg);
            return;
        }
    }
    QDBusConnection sys = QDBusConnection::systemBus();
    if (sys.isConnected()) {
        QDBusMessage msg =
            QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.UPower.PowerProfiles"),
                                           QStringLiteral("/org/freedesktop/UPower/PowerProfiles"),
                                           QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Set"));
        msg << QStringLiteral("org.freedesktop.UPower.PowerProfiles") << QStringLiteral("ActiveProfile")
            << QVariant::fromValue(QDBusVariant(profile));
        sys.asyncCall(msg);
    }
}

// ────────────────────────── Impedir Bloqueio de Tela & Suspensão ──────────────────────────

void DockTopBarBackend::setScreenLockInhibited(bool inhibited)
{
    if (m_screenLockInhibited == inhibited) {
        return;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!inhibited) {
        releaseInhibitions();
        m_screenLockInhibited = false;
        emit screenLockInhibitedChanged();
        return;
    }

    m_screenLockInhibited = true;
    emit screenLockInhibitedChanged();

    if (!bus.isConnected()) {
        return;
    }

    // 1) Inibe bloqueio e descanso de tela (KScreenLocker / FreeDesktop ScreenSaver)
    QDBusMessage ssMsg =
        QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("/ScreenSaver"),
                                       QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("Inhibit"));
    ssMsg << QStringLiteral("AgildoDock") << QStringLiteral("Manter tela acesa (bloqueio impedido pelo usuário)");
    auto *wSs = new QDBusPendingCallWatcher(bus.asyncCall(ssMsg, 1000), this);
    connect(wSs, &QDBusPendingCallWatcher::finished, this, [this, wSs]() {
        const QDBusPendingReply<uint> rep = *wSs;
        wSs->deleteLater();
        if (!rep.isError()) {
            const uint cookie = rep.value();
            if (!m_screenLockInhibited) {
                QDBusMessage unMsg = QDBusMessage::createMethodCall(
                    QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("/ScreenSaver"),
                    QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("UnInhibit"));
                unMsg << cookie;
                QDBusConnection::sessionBus().asyncCall(unMsg);
            } else {
                m_screenSaverInhibitCookie = cookie;
            }
        }
    });

    // 2) Inibe suspensão automática do sistema (PowerDevil / FreeDesktop PowerManagement)
    QDBusMessage pmMsg = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
                                                        QStringLiteral("/org/freedesktop/PowerManagement/Inhibit"),
                                                        QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
                                                        QStringLiteral("Inhibit"));
    pmMsg << QStringLiteral("AgildoDock") << QStringLiteral("Manter tela acesa (suspensão impedida pelo usuário)");
    auto *wPm = new QDBusPendingCallWatcher(bus.asyncCall(pmMsg, 1000), this);
    connect(wPm, &QDBusPendingCallWatcher::finished, this, [this, wPm]() {
        const QDBusPendingReply<uint> rep = *wPm;
        wPm->deleteLater();
        if (!rep.isError()) {
            const uint cookie = rep.value();
            if (!m_screenLockInhibited) {
                QDBusMessage unMsg = QDBusMessage::createMethodCall(
                    QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
                    QStringLiteral("/org/freedesktop/PowerManagement/Inhibit"),
                    QStringLiteral("org.freedesktop.PowerManagement.Inhibit"), QStringLiteral("UnInhibit"));
                unMsg << cookie;
                QDBusConnection::sessionBus().asyncCall(unMsg);
            } else {
                m_powerInhibitCookie = cookie;
            }
        }
    });
}

void DockTopBarBackend::toggleScreenLockInhibited()
{
    setScreenLockInhibited(!m_screenLockInhibited);
}

void DockTopBarBackend::releaseInhibitions()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (m_screenSaverInhibitCookie != 0) {
        if (bus.isConnected()) {
            QDBusMessage msg = QDBusMessage::createMethodCall(
                QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("/ScreenSaver"),
                QStringLiteral("org.freedesktop.ScreenSaver"), QStringLiteral("UnInhibit"));
            msg << m_screenSaverInhibitCookie;
            bus.asyncCall(msg);
        }
        m_screenSaverInhibitCookie = 0;
    }
    if (m_powerInhibitCookie != 0) {
        if (bus.isConnected()) {
            QDBusMessage msg = QDBusMessage::createMethodCall(
                QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
                QStringLiteral("/org/freedesktop/PowerManagement/Inhibit"),
                QStringLiteral("org.freedesktop.PowerManagement.Inhibit"), QStringLiteral("UnInhibit"));
            msg << m_powerInhibitCookie;
            bus.asyncCall(msg);
        }
        m_powerInhibitCookie = 0;
    }
}

// ────────────────────────── Liquid Glass OSD ──────────────────────────

void DockTopBarBackend::setControlCenterOpen(bool open)
{
    m_controlCenterOpen = open;
}

void DockTopBarBackend::triggerOsd(const QString &icon, const QString &label, int value, const QString &valueText,
                                   bool muted)
{
    if (!m_enabled || !m_osdEnabled) {
        return;
    }
    ++m_osdSeq;
    QVariantMap next;
    next.insert(QStringLiteral("active"), true);
    next.insert(QStringLiteral("seq"), static_cast<qulonglong>(m_osdSeq));
    next.insert(QStringLiteral("icon"), icon);
    next.insert(QStringLiteral("label"), label);
    next.insert(QStringLiteral("value"), qBound(0, value, 100));
    next.insert(QStringLiteral("valueText"), valueText);
    next.insert(QStringLiteral("muted"), muted);
    m_osdState = std::move(next);
    emit osdStateChanged();
    if (m_osdHideTimer) {
        m_osdHideTimer->start(1650);
    }
}

void DockTopBarBackend::dismissOsd()
{
    if (m_osdHideTimer) {
        m_osdHideTimer->stop();
    }
    if (m_osdState.value(QStringLiteral("active")).toBool()) {
        m_osdState.insert(QStringLiteral("active"), false);
        emit osdStateChanged();
    }
}

void DockTopBarBackend::copyToClipboard(const QString &text, const QString &osdLabel)
{
    if (text.isEmpty()) {
        return;
    }
    if (QClipboard *cb = QGuiApplication::clipboard()) {
        cb->setText(text);
    }
    if (!osdLabel.isEmpty()) {
        triggerOsd(QStringLiteral("edit-copy-symbolic"), osdLabel, 100, text, false);
    }
}

QString DockTopBarBackend::extractOtpCode(const QString &summary, const QString &body)
{
    const QString combined = summary + QLatin1Char(' ') + body;
    if (combined.trimmed().isEmpty()) {
        return {};
    }
    static const QRegularExpression ctxRe(
        QStringLiteral(
            R"(\b(c[oó]digo|code|otp|token|pin|2fa|verific\w*|autentic\w*|confirm\w*|acesso|login|seguran[cç]a|security|passcode)\b)"),
        QRegularExpression::CaseInsensitiveOption);
    if (!ctxRe.match(combined).hasMatch()) {
        return {};
    }
    // Aceita formatos comuns: 6 dígitos (482910), 4-8 dígitos ou 3+3 separados por traço/espaço (482-910).
    static const QRegularExpression dashedRe(QStringLiteral(R"((?<!\d)(\d{3})[-\s](\d{3})(?!\d))"));
    const QRegularExpressionMatch dm = dashedRe.match(combined);
    if (dm.hasMatch()) {
        return dm.captured(1) + dm.captured(2);
    }
    static const QRegularExpression digitsRe(QStringLiteral(R"((?<!\d)(\d{4,8})(?!\d))"));
    auto it = digitsRe.globalMatch(combined);
    while (it.hasNext()) {
        const QString cand = it.next().captured(1);
        // Ignora anos típicos (1990..2099) quando há 4 dígitos
        if (cand.size() == 4) {
            const int yr = cand.toInt();
            if (yr >= 1990 && yr <= 2099) {
                continue;
            }
        }
        return cand;
    }
    return {};
}

void DockTopBarBackend::discoverCapsLockLedPath()
{
    m_capsLockLedPath.clear();
    const QDir ledsDir(QStringLiteral("/sys/class/leds"));
    const QStringList entries =
        ledsDir.entryList({QStringLiteral("*::capslock")}, QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const QString &e : entries) {
        const QString p = ledsDir.filePath(e + QStringLiteral("/brightness"));
        if (QFileInfo::exists(p)) {
            m_capsLockLedPath = p.toUtf8();
            return;
        }
    }
}

void DockTopBarBackend::syncCapsLockTimerState()
{
    if (!m_capsLockTimer) {
        return;
    }
    if (m_enabled && m_osdEnabled) {
        if (m_capsLockLedPath.isEmpty()) {
            discoverCapsLockLedPath();
        }
        m_lastCapsLockState = -1;
        if (!m_capsLockTimer->isActive()) {
            m_capsLockTimer->start();
        }
    } else if (m_capsLockTimer->isActive()) {
        m_capsLockTimer->stop();
        m_lastCapsLockState = -1;
    }
}

void DockTopBarBackend::pollCapsLockLed()
{
    if (!m_enabled || !m_osdEnabled) {
        return;
    }
    if (m_capsLockLedPath.isEmpty()) {
        if (++m_capsLockRescanCounter >= 28) { // ~10s entre re-descobertas caso teclado plugue depois
            m_capsLockRescanCounter = 0;
            discoverCapsLockLedPath();
        }
        return;
    }
    const int fd = ::open(m_capsLockLedPath.constData(), O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        m_capsLockLedPath.clear();
        m_lastCapsLockState = -1;
        return;
    }
    char buf[4] = {};
    const ssize_t n = ::read(fd, buf, sizeof(buf) - 1);
    ::close(fd);
    if (n <= 0) {
        return;
    }
    const int state = (buf[0] != '0') ? 1 : 0;
    if (m_lastCapsLockState < 0) {
        m_lastCapsLockState = state;
        return;
    }
    if (state != m_lastCapsLockState) {
        m_lastCapsLockState = state;
        if (m_osdHydrated) {
            triggerOsd(QStringLiteral("input-caps-on"), QStringLiteral("Caps Lock"), state ? 100 : 0,
                       state ? QStringLiteral("Ativado") : QStringLiteral("Desativado"), state == 0);
        }
    }
}

void DockTopBarBackend::refreshBattery()
{
    QDir psDir(QStringLiteral("/sys/class/power_supply"));
    bool found = false;
    int pct = 100;
    bool charging = false;

    const QStringList entries = psDir.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QString &name : entries) {
        const QString base = psDir.filePath(name);
        const QString type = readFirstLineFile(base + QStringLiteral("/type"));
        if (type.compare(QLatin1String("Battery"), Qt::CaseInsensitive) != 0) {
            continue;
        }
        // Ignora baterias de periféricos (mouse/teclado HID) — exibe apenas bateria principal do sistema.
        const QString scope = readFirstLineFile(base + QStringLiteral("/scope"));
        if (scope.compare(QLatin1String("Device"), Qt::CaseInsensitive) == 0) {
            continue;
        }
        const QString capStr = readFirstLineFile(base + QStringLiteral("/capacity"));
        if (capStr.isEmpty()) {
            continue;
        }
        found = true;
        pct = qBound(0, capStr.toInt(), 100);
        const QString st = readFirstLineFile(base + QStringLiteral("/status"));
        charging = (st.compare(QLatin1String("Charging"), Qt::CaseInsensitive) == 0 ||
                    st.compare(QLatin1String("Full"), Qt::CaseInsensitive) == 0);
        break;
    }

    if (found != m_hasBattery || pct != m_batteryPercent || charging != m_batteryCharging) {
        m_hasBattery = found;
        m_batteryPercent = pct;
        m_batteryCharging = charging;
        emit batteryChanged();
    }
}
