#include "dock_topbar_backend.h"
#include "dock_audio_client.h"
#include "dock_hardware_monitor.h"
#include "dock_hyprland_helper.h"
#include "plasma_wayland_manager.h"
#include "taskbackend.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSettings>
#include <QSysInfo>
#include <QTextStream>

QString DockTopBarBackend::cleanMenuLabel(const QString &raw)
{
    QString out;
    out.reserve(raw.size());
    for (int i = 0; i < raw.size(); ++i) {
        if (raw[i] == QLatin1Char('_')) {
            if (i + 1 < raw.size() && raw[i + 1] == QLatin1Char('_')) {
                out.append(QLatin1Char('_'));
                ++i;
            }
            continue;
        }
        if (raw[i] == QLatin1Char('&')) {
            if (i + 1 < raw.size() && raw[i + 1] == QLatin1Char('&')) {
                out.append(QLatin1Char('&'));
                ++i;
                continue;
            }
            // Preserva "&" literal quando cercado de espaços (ex.: "Buscar & Substituir"),
            // removendo apenas mnemónicos colados a letra (ex.: "&Arquivo").
            if (i + 1 < raw.size() && raw[i + 1].isLetterOrNumber()) {
                continue;
            }
        }
        out.append(raw[i]);
    }
    return out.trimmed();
}

QString DockTopBarBackend::stripNotificationMarkup(const QString &raw)
{
    if (raw.isEmpty()) {
        return {};
    }
    QString s = raw;
    static const QRegularExpression brRe(QStringLiteral(R"(<br\s*/?>)"), QRegularExpression::CaseInsensitiveOption);
    s.replace(brRe, QStringLiteral("\n"));
    static const QRegularExpression tagRe(QStringLiteral(R"(<[^>]*>)"));
    s.remove(tagRe);
    s.replace(QLatin1String("&amp;"), QLatin1String("&"));
    s.replace(QLatin1String("&lt;"), QLatin1String("<"));
    s.replace(QLatin1String("&gt;"), QLatin1String(">"));
    s.replace(QLatin1String("&quot;"), QLatin1String("\""));
    s.replace(QLatin1String("&#39;"), QLatin1String("'"));
    s.replace(QLatin1String("&apos;"), QLatin1String("'"));
    s.replace(QLatin1String("&nbsp;"), QLatin1String(" "));
    static const QRegularExpression multiSpace(QStringLiteral(R"([ \t]{2,})"));
    s.replace(multiSpace, QStringLiteral(" "));
    static const QRegularExpression multiNl(QStringLiteral(R"(\n{3,})"));
    s.replace(multiNl, QStringLiteral("\n\n"));
    return s.trimmed();
}

QVariantList DockTopBarBackend::parsePactlSinksJson(const QByteArray &jsonData, const QString &defaultSinkName)
{
    QVariantList out;
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(jsonData, &err);
    if (err.error != QJsonParseError::NoError || !doc.isArray()) {
        return out;
    }
    const QJsonArray arr = doc.array();
    out.reserve(arr.size());
    const QString defTrim = defaultSinkName.trimmed();
    for (const QJsonValue &val : arr) {
        if (!val.isObject()) {
            continue;
        }
        const QJsonObject obj = val.toObject();
        const QString name = obj.value(QStringLiteral("name")).toString().trimmed();
        if (name.isEmpty()) {
            continue;
        }
        const QJsonObject props = obj.value(QStringLiteral("properties")).toObject();
        QString label = props.value(QStringLiteral("node.nick")).toString().trimmed();
        if (label.isEmpty()) {
            label = obj.value(QStringLiteral("description")).toString().trimmed();
        }
        if (label.isEmpty()) {
            label = name;
        }
        const QString lowerAll = (name + QLatin1Char(' ') + label + QLatin1Char(' ') +
                                  props.value(QStringLiteral("device.icon_name")).toString() + QLatin1Char(' ') +
                                  props.value(QStringLiteral("device.bus")).toString())
                                     .toLower();
        QString icon = QStringLiteral("audio-speakers-symbolic");
        if (lowerAll.contains(QLatin1String("headphone")) || lowerAll.contains(QLatin1String("headset")) ||
            lowerAll.contains(QLatin1String("bluetooth")) || lowerAll.contains(QLatin1String("bluez")) ||
            lowerAll.contains(QLatin1String("earbud")) || lowerAll.contains(QLatin1String("airpod"))) {
            icon = QStringLiteral("audio-headphones-symbolic");
        }
        QVariantMap entry;
        entry.insert(QStringLiteral("name"), name);
        entry.insert(QStringLiteral("label"), label);
        entry.insert(QStringLiteral("iconName"), icon);
        entry.insert(QStringLiteral("active"), !defTrim.isEmpty() && name == defTrim);
        out.append(entry);
    }
    return out;
}

DockTopBarBackend::DockTopBarBackend(TaskBackend *taskBackend, QObject *parent)
    : QObject(parent), m_taskBackend(taskBackend), m_activeAppName(tr("Área de Trabalho"))
{
    loadStaticSystemInfo();
    m_hardware = new DockHardwareMonitor(this);

    {
        QSettings cached(QStringLiteral("AgildoSoft"), QStringLiteral("AgildoDock"));
        if (cached.contains(QStringLiteral("TopBarCache/weatherLat")) &&
            cached.contains(QStringLiteral("TopBarCache/weatherLon"))) {
            m_weatherLat = cached.value(QStringLiteral("TopBarCache/weatherLat")).toDouble();
            m_weatherLon = cached.value(QStringLiteral("TopBarCache/weatherLon")).toDouble();
            m_weatherCity = cached.value(QStringLiteral("TopBarCache/weatherCity")).toString();
            m_weatherGeocodedQuery = cached.value(QStringLiteral("TopBarCache/weatherGeocodedQuery")).toString();
            m_hasWeatherCoords = true;
        }
    }

    m_trayRebuildTimer = new QTimer(this);
    m_trayRebuildTimer->setSingleShot(true);
    m_trayRebuildTimer->setInterval(45);
    connect(m_trayRebuildTimer, &QTimer::timeout, this, &DockTopBarBackend::rebuildTrayItemsList);

    m_brightnessApplyTimer = new QTimer(this);
    m_brightnessApplyTimer->setSingleShot(true);
    m_brightnessApplyTimer->setInterval(45);
    connect(m_brightnessApplyTimer, &QTimer::timeout, this, &DockTopBarBackend::flushPendingBrightness);

    m_nightLightTempTimer = new QTimer(this);
    m_nightLightTempTimer->setSingleShot(true);
    m_nightLightTempTimer->setInterval(200);
    connect(m_nightLightTempTimer, &QTimer::timeout, this, &DockTopBarBackend::commitPendingNightLightTemp);

    m_toastHideTimer = new QTimer(this);
    m_toastHideTimer->setSingleShot(true);
    m_toastHideTimer->setInterval(5200);
    connect(m_toastHideTimer, &QTimer::timeout, this, [this]() {
        if (!m_toastHoverPaused && !m_activeToast.isEmpty()) {
            m_activeToast.clear();
            emit activeToastChanged();
        }
    });

    m_osdHideTimer = new QTimer(this);
    m_osdHideTimer->setSingleShot(true);
    m_osdHideTimer->setInterval(1650);
    connect(m_osdHideTimer, &QTimer::timeout, this, &DockTopBarBackend::dismissOsd);

    m_focusTimer = new QTimer(this);
    m_focusTimer->setInterval(1000);
    connect(m_focusTimer, &QTimer::timeout, this, &DockTopBarBackend::onFocusTimerTick);

    // Monitoramento ultra-leve do LED de Caps Lock (leitura stack-only POSIX, zero alocação heap)
    m_capsLockTimer = new QTimer(this);
    m_capsLockTimer->setInterval(350);
    connect(m_capsLockTimer, &QTimer::timeout, this, &DockTopBarBackend::pollCapsLockLed);

    if (m_taskBackend) {
        if (DockAudioClient *audio = m_taskBackend->audioClient()) {
            m_volumePercent = audio->volumePercent();
            m_volumeMuted = audio->isMuted();
            m_audioOutputs = audio->outputs();
            m_defaultAudioOutputName = audio->defaultSinkName();

            connect(audio, &DockAudioClient::audioChanged, this, [this](int pct, bool muted) {
                if (pct != m_volumePercent || muted != m_volumeMuted) {
                    m_volumePercent = pct;
                    m_volumeMuted = muted;
                    emit audioChanged();
                }
            });
            connect(audio, &DockAudioClient::outputsChanged, this,
                    [this](const QVariantList &outputs, const QString &defSink) {
                        if (outputs != m_audioOutputs || defSink != m_defaultAudioOutputName) {
                            m_audioOutputs = outputs;
                            m_defaultAudioOutputName = defSink;
                            emit audioOutputsChanged();
                        }
                    });
        }
        connect(m_taskBackend, &TaskBackend::dockVolumeAdjusted, this, [this](int deltaSteps) {
            if (!m_enabled) {
                return;
            }
            DockAudioClient *audio = m_taskBackend ? m_taskBackend->audioClient() : nullptr;
            const int est = audio ? audio->volumePercent() : qBound(0, m_volumePercent + deltaSteps * 5, 150);
            const bool muted = audio ? audio->isMuted() : (est == 0 ? m_volumeMuted : false);
            if (est != m_volumePercent || muted != m_volumeMuted) {
                m_volumePercent = est;
                m_volumeMuted = muted;
                emit audioChanged();
            }
            const QString icon = (muted || est == 0) ? QStringLiteral("audio-volume-muted-symbolic")
                                                     : (est < 40 ? QStringLiteral("audio-volume-low-symbolic")
                                                                 : QStringLiteral("audio-volume-high-symbolic"));
            triggerOsd(icon, tr("Volume"), qMin(100, est),
                       muted ? tr("Mudo") : (QString::number(est) + QLatin1Char('%')), muted);
        });
    }

    initAgildoWinWatcher();
}

DockTopBarBackend::~DockTopBarBackend()
{
    releaseInhibitions();
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (m_appMenuViewRegistered) {
        if (bus.isConnected() && bus.interface()) {
            bus.interface()->unregisterService(QStringLiteral("org.kde.kappmenuview"));
        }
        m_appMenuViewRegistered = false;
    }
    if (m_notificationServerOwned) {
        if (bus.isConnected()) {
            bus.unregisterObject(QStringLiteral("/org/freedesktop/Notifications"));
            if (bus.interface()) {
                bus.interface()->unregisterService(QStringLiteral("org.freedesktop.Notifications"));
            }
        }
        m_notificationServerOwned = false;
    }
    if (m_sniWatcherOwned) {
        if (bus.isConnected()) {
            bus.unregisterObject(QStringLiteral("/StatusNotifierWatcher"));
            if (bus.interface()) {
                bus.interface()->unregisterService(QStringLiteral("org.kde.StatusNotifierWatcher"));
            }
        }
        m_sniWatcherOwned = false;
    }
    unregisterExternalSniHost();
}

void DockTopBarBackend::setEnabled(bool on)
{
    if (m_enabled == on) {
        return;
    }
    m_enabled = on;
    syncAppMenuViewRegistration();
    syncNotificationServerRegistration();
    syncSniWatcherRegistration();
    syncHardwareMonitorState();
    syncCapsLockTimerState();
    syncWeatherTimerState();
    if (m_enabled) {
        m_osdHydrated = false;
        QTimer::singleShot(2200, this, [this]() { m_osdHydrated = true; });
        initWatchersIfNeeded();
        if (m_taskBackend && m_taskBackend->audioClient()) {
            m_taskBackend->audioClient()->ensureConnected();
        }
        refreshActiveWindow();
        refreshTrayItems();
        refreshControlCenter();
        if (m_weatherEnabled) {
            QTimer::singleShot(1800, this, [this]() { refreshWeather(false); });
        }
    } else {
        dismissOsd();
        releaseInhibitions();
    }
    emit enabledChanged();
}

QObject *DockTopBarBackend::hardware() const
{
    return m_hardware;
}

void DockTopBarBackend::setHardwareMonitorEnabled(bool on)
{
    if (m_hardwareMonitorEnabled == on) {
        return;
    }
    m_hardwareMonitorEnabled = on;
    syncHardwareMonitorState();
    emit hardwareMonitorEnabledChanged();
}

void DockTopBarBackend::setBarSurfaceHidden(bool hidden)
{
    if (m_barSurfaceHidden == hidden) {
        return;
    }
    m_barSurfaceHidden = hidden;
    syncHardwareMonitorState();
    syncCapsLockTimerState();
}

void DockTopBarBackend::syncHardwareMonitorState()
{
    if (!m_hardware) {
        return;
    }
    const bool wantActive = m_enabled && m_hardwareMonitorEnabled && !m_barSurfaceHidden;
    const bool wasActive = m_hardware->active();
    m_hardware->setActive(wantActive);
    if (!wasActive && wantActive) {
        QPointer<DockHardwareMonitor> hwGuard(m_hardware);
        // Aguarda a animação de revelação (~320 ms) concluir para não ler /proc e /sys no quadro 1 da GUI.
        QTimer::singleShot(400, m_hardware, [hwGuard]() {
            if (hwGuard && hwGuard->active()) {
                hwGuard->refreshNow();
            }
        });
    }
}

void DockTopBarBackend::setOsdEnabled(bool on)
{
    if (m_osdEnabled == on) {
        return;
    }
    m_osdEnabled = on;
    if (!m_osdEnabled) {
        dismissOsd();
    }
    syncCapsLockTimerState();
    emit osdEnabledChanged();
}

void DockTopBarBackend::setWeatherManualCity(const QString &city)
{
    const QString cleaned = city.trimmed();
    if (m_weatherManualCity == cleaned) {
        return;
    }
    m_weatherManualCity = cleaned;
    m_lastWeatherFetchMs = 0;
    if (cleaned.compare(m_weatherGeocodedQuery, Qt::CaseInsensitive) != 0) {
        m_hasWeatherCoords = false;
    }
    emit weatherChanged();
    if (m_enabled && m_weatherEnabled) {
        refreshWeather(true);
    }
}

void DockTopBarBackend::syncWeatherTimerState()
{
    const bool want = m_enabled && m_weatherEnabled;
    if (want) {
        if (!m_weatherRefreshTimer) {
            m_weatherRefreshTimer = new QTimer(this);
            m_weatherRefreshTimer->setInterval(35 * 60 * 1000);
            connect(m_weatherRefreshTimer, &QTimer::timeout, this, [this]() { refreshWeather(false); });
        }
        if (!m_weatherRefreshTimer->isActive()) {
            m_weatherRefreshTimer->start();
        }
    } else if (m_weatherRefreshTimer && m_weatherRefreshTimer->isActive()) {
        m_weatherRefreshTimer->stop();
    }
}

void DockTopBarBackend::setWeatherEnabled(bool on)
{
    if (m_weatherEnabled == on) {
        return;
    }
    m_weatherEnabled = on;
    syncWeatherTimerState();
    emit weatherChanged();
    if (m_enabled && m_weatherEnabled) {
        refreshWeather(false);
    }
}

void DockTopBarBackend::setGlobalMenuEnabled(bool on)
{
    if (m_globalMenuEnabled == on) {
        return;
    }
    m_globalMenuEnabled = on;
    syncAppMenuViewRegistration();
    if (m_enabled && m_globalMenuEnabled) {
        refreshActiveWindow();
    } else if (!m_globalMenuEnabled && !m_globalMenuItems.isEmpty()) {
        m_globalMenuItems.clear();
        emit globalMenuChanged();
    }
    emit globalMenuEnabledChanged();
}

void DockTopBarBackend::syncAppMenuViewRegistration()
{
    // O Hyprland não implementa org_kde_kwin_appmenu_manager; registrar org.kde.kappmenuview
    // lá faria apps Qt/KDE esconderem a própria barra de menu sem que a topbar possa exibi-la.
    const bool shouldRegister = m_enabled && m_globalMenuEnabled && !DockHyprlandHelper::isHyprlandActive();
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || !bus.interface()) {
        return;
    }

    if (shouldRegister && !m_appMenuViewRegistered) {
        // Anuncia ao módulo appmenu do kded6 que existe uma barra com Menu Global ativa.
        // Isso faz o kded6 ativar com.canonical.AppMenu.Registrar para todos os apps Qt/KDE/GTK/Electron!
        bus.interface()->registerService(QStringLiteral("org.kde.kappmenuview"), QDBusConnectionInterface::QueueService,
                                         QDBusConnectionInterface::DontAllowReplacement);
        m_appMenuViewRegistered = true;

        // Garante que o módulo kded6 "appmenu" esteja carregado e reconfigurado.
        QDBusMessage loadMsg =
            QDBusMessage::createMethodCall(QStringLiteral("org.kde.kded6"), QStringLiteral("/kded"),
                                           QStringLiteral("org.kde.kded6"), QStringLiteral("loadModule"));
        loadMsg << QStringLiteral("appmenu");
        bus.asyncCall(loadMsg);

        QDBusMessage reconfMsg =
            QDBusMessage::createMethodCall(QStringLiteral("org.kde.kappmenu"), QStringLiteral("/KAppMenu"),
                                           QStringLiteral("org.kde.kappmenu"), QStringLiteral("reconfigure"));
        bus.asyncCall(reconfMsg);
    } else if (!shouldRegister && m_appMenuViewRegistered) {
        bus.interface()->unregisterService(QStringLiteral("org.kde.kappmenuview"));
        m_appMenuViewRegistered = false;
    }
}

void DockTopBarBackend::syncNotificationServerRegistration()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || !bus.interface()) {
        return;
    }

    if (m_enabled && !m_notificationServerOwned) {
        // Só registra org.freedesktop.Notifications se nenhum outro daemon (ex.: painel KDE, mako, dunst) já for dono.
        if (bus.interface()->isServiceRegistered(QStringLiteral("org.freedesktop.Notifications"))) {
            return;
        }
        if (!m_notificationAdaptor) {
            m_notificationAdaptor = new DockNotificationAdaptor(this);
        }
        const auto reply = bus.interface()->registerService(QStringLiteral("org.freedesktop.Notifications"),
                                                            QDBusConnectionInterface::DontQueueService,
                                                            QDBusConnectionInterface::DontAllowReplacement);
        if (reply.isValid() && reply.value() == QDBusConnectionInterface::ServiceRegistered) {
            bus.registerObject(QStringLiteral("/org/freedesktop/Notifications"), this, QDBusConnection::ExportAdaptors);
            m_notificationServerOwned = true;
            emit notificationsChanged();
        }
    } else if (!m_enabled && m_notificationServerOwned) {
        bus.unregisterObject(QStringLiteral("/org/freedesktop/Notifications"));
        bus.interface()->unregisterService(QStringLiteral("org.freedesktop.Notifications"));
        m_notificationServerOwned = false;
        emit notificationsChanged();
    }
}

void DockTopBarBackend::initWatchersIfNeeded()
{
    if (m_watchersInitialized) {
        return;
    }
    m_watchersInitialized = true;

    if (m_taskBackend) {
        connect(m_taskBackend, &TaskBackend::foregroundWindowHintsChanged, this,
                &DockTopBarBackend::syncForegroundWindowHints);
        connect(m_taskBackend, &TaskBackend::windowsUpdated, this, &DockTopBarBackend::refreshActiveWindow);
    }
    if (PlasmaWaylandManager *wm = PlasmaWaylandManager::instance()) {
        if (wm->isAvailable()) {
            connect(wm, &PlasmaWaylandManager::windowsChanged, this, &DockTopBarBackend::refreshActiveWindow);
        }
    }

    QDBusConnection session = QDBusConnection::sessionBus();
    if (session.isConnected()) {
        // Bandeja do sistema (StatusNotifierWatcher)
        session.connect(QStringLiteral("org.kde.StatusNotifierWatcher"), QStringLiteral("/StatusNotifierWatcher"),
                        QStringLiteral("org.kde.StatusNotifierWatcher"), QStringLiteral("StatusNotifierItemRegistered"),
                        this, SLOT(onSniItemRegistered(QString)));
        session.connect(QStringLiteral("org.kde.StatusNotifierWatcher"), QStringLiteral("/StatusNotifierWatcher"),
                        QStringLiteral("org.kde.StatusNotifierWatcher"),
                        QStringLiteral("StatusNotifierItemUnregistered"), this, SLOT(onSniItemUnregistered(QString)));

        // Monitora entrada/saída de players MPRIS2 e daemon de notificações sem polling
        session.connect(QStringLiteral("org.freedesktop.DBus"), QStringLiteral("/org/freedesktop/DBus"),
                        QStringLiteral("org.freedesktop.DBus"), QStringLiteral("NameOwnerChanged"), this,
                        SLOT(onDbusNameOwnerChanged(QString, QString, QString)));

        // Brilho da tela (KDE Plasma 6 ScreenBrightness — funciona em monitores externos DDC/CI e laptops)
        session.connect(QStringLiteral("org.kde.ScreenBrightness"), QStringLiteral("/org/kde/ScreenBrightness"),
                        QStringLiteral("org.kde.ScreenBrightness"), QStringLiteral("BrightnessChanged"), this,
                        SLOT(onScreenBrightnessChanged(QString, int, QString, QString)));
        session.connect(QStringLiteral("org.kde.ScreenBrightness"), QStringLiteral("/org/kde/ScreenBrightness"),
                        QStringLiteral("org.kde.ScreenBrightness"), QStringLiteral("BrightnessRangeChanged"), this,
                        SLOT(onScreenBrightnessRangeChanged(QString, int, int)));
        session.connect(QStringLiteral("org.kde.ScreenBrightness"), QStringLiteral("/org/kde/ScreenBrightness"),
                        QStringLiteral("org.kde.ScreenBrightness"), QStringLiteral("DisplayAdded"), this,
                        SLOT(refreshControlCenter()));
        session.connect(QStringLiteral("org.kde.ScreenBrightness"), QStringLiteral("/org/kde/ScreenBrightness"),
                        QStringLiteral("org.kde.ScreenBrightness"), QStringLiteral("DisplayRemoved"), this,
                        SLOT(refreshControlCenter()));

        // Perfis de Energia (PowerDevil)
        session.connect(QStringLiteral("org.kde.Solid.PowerManagement"),
                        QStringLiteral("/org/kde/Solid/PowerManagement/Actions/PowerProfile"),
                        QStringLiteral("org.kde.Solid.PowerManagement.Actions.PowerProfile"),
                        QStringLiteral("currentProfileChanged"), this, SLOT(onPowerProfileChanged(QString)));

        // Luz Noturna (KWin NightLight)
        session.connect(QStringLiteral("org.kde.KWin"), QStringLiteral("/org/kde/KWin/NightLight"),
                        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("PropertiesChanged"), this,
                        SLOT(onNightLightPropertiesChanged(QString, QVariantMap, QStringList)));
    }

    QDBusConnection system = QDBusConnection::systemBus();
    if (system.isConnected()) {
        system.connect(QStringLiteral("org.freedesktop.NetworkManager"),
                       QStringLiteral("/org/freedesktop/NetworkManager"),
                       QStringLiteral("org.freedesktop.NetworkManager"), QStringLiteral("StateChanged"), this,
                       SLOT(onNetworkStateChanged()));
        system.connect(QStringLiteral("org.freedesktop.NetworkManager"),
                       QStringLiteral("/org/freedesktop/NetworkManager"),
                       QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("PropertiesChanged"), this,
                       SLOT(onNetworkStateChanged()));
        system.connect(QStringLiteral("org.freedesktop.UPower.PowerProfiles"),
                       QStringLiteral("/org/freedesktop/UPower/PowerProfiles"),
                       QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("PropertiesChanged"), this,
                       SLOT(onUPowerProfilesChanged(QString, QVariantMap, QStringList)));
        system.connect(QStringLiteral("org.freedesktop.UPower"),
                       QStringLiteral("/org/freedesktop/UPower/devices/DisplayDevice"),
                       QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("PropertiesChanged"), this,
                       SLOT(onUPowerDisplayDeviceChanged(QString, QVariantMap, QStringList)));
    }

    refreshBattery();
}

void DockTopBarBackend::loadStaticSystemInfo()
{
    // Distro Pretty Name
    const QStringList osPaths = {QStringLiteral("/etc/os-release"), QStringLiteral("/usr/lib/os-release")};
    for (const QString &p : osPaths) {
        QFile f(p);
        if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            continue;
        }
        QTextStream in(&f);
        while (!in.atEnd()) {
            const QString line = in.readLine().trimmed();
            if (line.startsWith(QLatin1String("PRETTY_NAME="))) {
                QString val = line.mid(12).trimmed();
                if (val.size() >= 2 && val.startsWith(QLatin1Char('"')) && val.endsWith(QLatin1Char('"'))) {
                    val = val.mid(1, val.size() - 2);
                }
                m_distroPrettyName = val;
                break;
            }
        }
        if (!m_distroPrettyName.isEmpty()) {
            break;
        }
    }
    if (m_distroPrettyName.isEmpty()) {
        m_distroPrettyName = QSysInfo::prettyProductName();
    }

    m_kernelVersion = QSysInfo::kernelVersion();

    // RAM total
    QFile memFile(QStringLiteral("/proc/meminfo"));
    if (memFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
        const QString first = QString::fromUtf8(memFile.readLine());
        static const QRegularExpression re(QStringLiteral(R"((\d+))"));
        const QRegularExpressionMatch m = re.match(first);
        if (m.hasMatch()) {
            const double gb = m.captured(1).toDouble() / (1024.0 * 1024.0);
            m_memorySummary = QString::number(gb, 'f', gb >= 10.0 ? 0 : 1) + QStringLiteral(" GiB RAM");
        }
    }
}

void DockTopBarBackend::minimizeActiveWindow()
{
    if (m_activeWindowUuid.isEmpty()) {
        return;
    }
    if (DockHyprlandHelper::isHyprlandActive()) {
        DockHyprlandHelper::minimizeWindow(m_activeWindowUuid);
        return;
    }
    if (PlasmaWaylandManager *wm = PlasmaWaylandManager::instance(); wm && wm->isAvailable()) {
        wm->minimizeWindow(m_activeWindowUuid);
    }
}

void DockTopBarBackend::closeActiveWindow()
{
    if (m_activeWindowUuid.isEmpty()) {
        return;
    }
    if (m_taskBackend) {
        m_taskBackend->closeWindowById(m_activeWindowUuid);
    }
}

void DockTopBarBackend::newWindowForActiveApp()
{
    if (m_taskBackend && !m_activeAppCmd.isEmpty()) {
        m_taskBackend->forceLaunchApp(m_activeAppCmd);
    }
}

void DockTopBarBackend::activateVirtualDesktop(const QString &desktopId)
{
    if (DockHyprlandHelper::isHyprlandActive()) {
        bool ok = false;
        const int wsId = desktopId.toInt(&ok);
        if (ok && wsId > 0) {
            DockHyprlandHelper::activateWorkspace(wsId);
        }
        return;
    }
    if (PlasmaWaylandManager *wm = PlasmaWaylandManager::instance(); wm && wm->isAvailable()) {
        wm->activateVirtualDesktop(desktopId);
    }
}
