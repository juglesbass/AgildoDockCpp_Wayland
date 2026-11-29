#include "dock_topbar_backend.h"
#include "dock_hardware_monitor.h"
#include "dock_hyprland_helper.h"
#include "plasma_wayland_manager.h"
#include "taskbackend.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QDateTime>
#include <QFile>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPainterPath>
#include <QRegularExpression>
#include <QScreen>
#include <QSettings>
#include <QSysInfo>
#include <QTextStream>

#include <KWindowEffects>
#include <LayerShellQt/Window>
#include <wayland-client.h>
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
#include <QtGui/qpa/qplatformwindow_p.h>
#endif

namespace
{

static QString formatShortcutVariant(const QVariant &v)
{
    if (!v.isValid() || !v.canConvert<QDBusArgument>()) {
        return {};
    }
    const QDBusArgument outer = v.value<QDBusArgument>();
    QStringList combos;
    outer.beginArray();
    while (!outer.atEnd()) {
        QStringList keys;
        outer >> keys;
        if (!keys.isEmpty()) {
            combos.append(keys.join(QLatin1Char('+')));
        }
    }
    outer.endArray();
    return combos.isEmpty() ? QString() : combos.first();
}

static QVariantMap parseDbusMenuNode(const QDBusArgument &arg, int depth)
{
    int id = 0;
    QVariantMap props;
    QVariantList children;

    arg.beginStructure();
    arg >> id;
    arg >> props;
    arg.beginArray();
    while (!arg.atEnd()) {
        QDBusVariant childVar;
        arg >> childVar;
        const QVariant inner = childVar.variant();
        if (depth < 3 && inner.canConvert<QDBusArgument>()) {
            const QVariantMap childMap = parseDbusMenuNode(inner.value<QDBusArgument>(), depth + 1);
            if (!childMap.isEmpty()) {
                children.append(childMap);
            }
        }
    }
    arg.endArray();
    arg.endStructure();

    const bool visible =
        props.contains(QStringLiteral("visible")) ? props.value(QStringLiteral("visible")).toBool() : true;
    if (!visible) {
        return {};
    }

    const QString typeStr = props.value(QStringLiteral("type")).toString();
    const bool isSeparator = (typeStr == QLatin1String("separator"));
    const QString rawLabel = props.value(QStringLiteral("label")).toString();
    const QString cleanLabel = DockTopBarBackend::cleanMenuLabel(rawLabel);
    const bool enabled =
        props.contains(QStringLiteral("enabled")) ? props.value(QStringLiteral("enabled")).toBool() : true;
    const QString iconName = props.value(QStringLiteral("icon-name")).toString();
    const QString toggleType = props.value(QStringLiteral("toggle-type")).toString();
    const int toggleState = props.value(QStringLiteral("toggle-state"), -1).toInt();
    const QString shortcut = formatShortcutVariant(props.value(QStringLiteral("shortcut")));
    const bool hasChildren =
        !children.isEmpty() || props.value(QStringLiteral("children-display")).toString() == QLatin1String("submenu");

    QVariantMap item;
    item.insert(QStringLiteral("id"), id);
    item.insert(QStringLiteral("label"), cleanLabel);
    item.insert(QStringLiteral("enabled"), enabled);
    item.insert(QStringLiteral("isSeparator"), isSeparator);
    item.insert(QStringLiteral("iconName"), iconName);
    item.insert(QStringLiteral("toggleType"), toggleType);
    item.insert(QStringLiteral("toggleState"), toggleState);
    item.insert(QStringLiteral("shortcut"), shortcut);
    item.insert(QStringLiteral("hasChildren"), hasChildren);
    item.insert(QStringLiteral("children"), children);
    return item;
}

static QVariantList extractDbusMenuChildren(const QDBusMessage &reply)
{
    if (reply.type() == QDBusMessage::ErrorMessage || reply.arguments().size() < 2) {
        return {};
    }
    const QVariant layoutVar = reply.arguments().at(1);
    if (!layoutVar.canConvert<QDBusArgument>()) {
        return {};
    }
    const QVariantMap rootNode = parseDbusMenuNode(layoutVar.value<QDBusArgument>(), 0);
    return rootNode.value(QStringLiteral("children")).toList();
}

static QScreen *resolveScreenByName(const QString &screenName)
{
    const QString desired = screenName.trimmed();
    if (!desired.isEmpty() && desired != QLatin1String("__active__")) {
        const QList<QScreen *> screens = QGuiApplication::screens();
        for (QScreen *sc : screens) {
            if (sc && sc->name() == desired) {
                return sc;
            }
        }
    }
    return QGuiApplication::primaryScreen();
}

static void commitTopBarWaylandSurface(QQuickWindow *win)
{
    if (!win) {
        return;
    }
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    if (auto *waylandWin = win->nativeInterface<QNativeInterface::Private::QWaylandWindow>()) {
        if (wl_surface *surface = waylandWin->surface()) {
            wl_surface_commit(surface);
            if (auto *waylandApp =
                    qGuiApp ? qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>() : nullptr) {
                if (wl_display *display = waylandApp->display()) {
                    wl_display_flush(display);
                }
            }
        }
    }
#endif
}

} // namespace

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
    : QObject(parent), m_taskBackend(taskBackend), m_activeAppName(QStringLiteral("Área de Trabalho"))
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

    m_batteryTimer = new QTimer(this);
    m_batteryTimer->setInterval(30000);
    connect(m_batteryTimer, &QTimer::timeout, this, &DockTopBarBackend::refreshBattery);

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
        connect(m_taskBackend, &TaskBackend::dockVolumeAdjusted, this, [this](int deltaSteps) {
            if (!m_enabled) {
                return;
            }
            const int est = qBound(0, m_volumePercent + deltaSteps * 5, 150);
            m_volumePercent = est;
            if (est > 0) {
                m_volumeMuted = false;
            }
            emit audioChanged();
            const QString icon = (m_volumeMuted || est == 0)
                                     ? QStringLiteral("audio-volume-muted-symbolic")
                                     : (est < 40 ? QStringLiteral("audio-volume-low-symbolic")
                                                 : QStringLiteral("audio-volume-high-symbolic"));
            triggerOsd(icon, QStringLiteral("Volume"), qMin(100, est), QString::number(est) + QLatin1Char('%'),
                       m_volumeMuted);
            QTimer::singleShot(140, this, &DockTopBarBackend::refreshAudio);
        });
    }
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
}

void DockTopBarBackend::setEnabled(bool on)
{
    if (m_enabled == on) {
        return;
    }
    m_enabled = on;
    syncAppMenuViewRegistration();
    syncNotificationServerRegistration();
    syncHardwareMonitorState();
    syncCapsLockTimerState();
    if (m_enabled) {
        m_osdHydrated = false;
        QTimer::singleShot(2200, this, [this]() { m_osdHydrated = true; });
        initWatchersIfNeeded();
        refreshActiveWindow();
        refreshTrayItems();
        refreshControlCenter();
        if (m_weatherEnabled) {
            QTimer::singleShot(1800, this, [this]() { refreshWeather(false); });
        }
    } else {
        if (m_batteryTimer) {
            m_batteryTimer->stop();
        }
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

void DockTopBarBackend::syncHardwareMonitorState()
{
    if (m_hardware) {
        m_hardware->setActive(m_enabled && m_hardwareMonitorEnabled);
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

void DockTopBarBackend::setWeatherEnabled(bool on)
{
    if (m_weatherEnabled == on) {
        return;
    }
    m_weatherEnabled = on;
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
    const bool shouldRegister = m_enabled && m_globalMenuEnabled;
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
    }

    refreshBattery();
    if (m_hasBattery && m_batteryTimer) {
        m_batteryTimer->start();
    }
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

void DockTopBarBackend::configureTopBarWindow(QQuickWindow *win, bool floating, int barHeight, int topMargin,
                                              int sideMargin, const QString &screenName, bool autoHide,
                                              bool reserveSpace, bool retractedSensorStrip)
{
    if (!win) {
        return;
    }
    m_topBarWindow = win;
    LayerShellQt::Window *lw = LayerShellQt::Window::get(win);
    if (!lw) {
        return;
    }

    lw->setScope(QStringLiteral("agildodock-topbar"));
    lw->setLayer(LayerShellQt::Window::LayerTop);
    lw->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
    lw->setActivateOnShow(false);
    lw->setCloseOnDismissed(false);

    const LayerShellQt::Window::Anchors anchors = LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) |
                                                  LayerShellQt::Window::AnchorLeft | LayerShellQt::Window::AnchorRight;
    lw->setAnchors(anchors);

    const int safeHeight = qBound(22, barHeight, 48);
    // Quando recolhida na faixa sensora (auto-ocultar / maximizada), encosta no topo real (y = 0) mesmo no estilo Flutuante.
    const int safeTop = (floating && !retractedSensorStrip) ? qBound(2, topMargin, 24) : 0;
    const int safeSide = (floating && !retractedSensorStrip) ? qBound(4, sideMargin, 64) : 0;
    lw->setMargins(QMargins(safeSide, safeTop, safeSide, 0));

    const int exZone = (!reserveSpace || autoHide) ? 0 : (safeHeight + safeTop);
    lw->setExclusiveZone(exZone);

    // Sincroniza monitor alvo com o da doca
    const QString desired = screenName.trimmed();
    const bool wantActive = (desired == QLatin1String("__active__"));
    if (wantActive) {
        if (m_appliedBarScreenName != desired || !lw->wantsToBeOnActiveScreen()) {
            const bool wasVis = win->isVisible();
            if (wasVis) {
                win->hide();
                m_lastTopBarBlurEnabled = false;
                m_lastTopBarBlurRect = QRect();
                m_lastTopBarBlurRadius = -1;
            }
            lw->setWantsToBeOnActiveScreen(true);
            m_appliedBarScreenName = desired;
            if (wasVis)
                win->show();
        }
    } else {
        QScreen *target = resolveScreenByName(desired);
        if (target) {
            const QString resolved = target->name();
            if (lw->wantsToBeOnActiveScreen() || lw->screen() != target || win->screen() != target ||
                m_appliedBarScreenName != resolved) {
                const bool wasVis = win->isVisible();
                if (wasVis) {
                    win->hide();
                    m_lastTopBarBlurEnabled = false;
                    m_lastTopBarBlurRect = QRect();
                    m_lastTopBarBlurRadius = -1;
                }
                lw->setWantsToBeOnActiveScreen(false);
                lw->setScreen(target);
                win->setScreen(target);
                m_appliedBarScreenName = resolved;
                if (wasVis)
                    win->show();
            }
        }
    }

    if (win->isVisible()) {
        win->requestUpdate();
    }
}

void DockTopBarBackend::setTopBarMapped(QQuickWindow *win, bool mapped, bool floating, int barHeight, int topMargin,
                                        int sideMargin, const QString &screenName, bool autoHide, bool reserveSpace)
{
    if (!win) {
        return;
    }
    m_topBarWindow = win;
    if (!mapped) {
        if (win->isVisible() && win->handle()) {
            KWindowEffects::enableBlurBehind(win, false);
        }
        m_lastTopBarBlurEnabled = false;
        m_lastTopBarBlurRect = QRect();
        m_lastTopBarBlurRadius = -1;
        if (LayerShellQt::Window *lw = LayerShellQt::Window::get(win)) {
            lw->setExclusiveZone(0);
        }
        if (win->isVisible()) {
            win->hide();
        }
        return;
    }

    // Configura LayerShell (âncoras, camada, monitor e exclusiveZone) ANTES de mapear a superfície Wayland!
    configureTopBarWindow(win, floating, barHeight, topMargin, sideMargin, screenName, autoHide, reserveSpace);
    m_lastTopBarBlurEnabled = false;
    m_lastTopBarBlurRect = QRect();
    m_lastTopBarBlurRadius = -1;
    if (!win->isVisible()) {
        win->show();
    }
    win->requestUpdate();
}

void DockTopBarBackend::initTopBarPopup(QQuickWindow *win, const QString &scopeName, bool nonInteractive)
{
    if (!win) {
        return;
    }
    LayerShellQt::Window *lw = LayerShellQt::Window::get(win);
    if (!lw) {
        return;
    }
    lw->setScope(scopeName);
    lw->setLayer(LayerShellQt::Window::LayerOverlay);
    lw->setKeyboardInteractivity(nonInteractive ? LayerShellQt::Window::KeyboardInteractivityNone
                                                : LayerShellQt::Window::KeyboardInteractivityOnDemand);
    lw->setActivateOnShow(!nonInteractive);
    lw->setCloseOnDismissed(true);
    lw->setExclusiveZone(-1);
    lw->setAnchors(LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) | LayerShellQt::Window::AnchorLeft);
    if (m_topBarWindow && m_topBarWindow->screen()) {
        lw->setScreen(m_topBarWindow->screen());
        if (win->screen() != m_topBarWindow->screen()) {
            win->setScreen(m_topBarWindow->screen());
        }
    }
}

void DockTopBarBackend::positionTopBarPopup(QQuickWindow *win, int marginLeft, int marginTop, bool anchorRight,
                                            int marginRight, int desiredWidth, int desiredHeight)
{
    if (!win) {
        return;
    }
    LayerShellQt::Window *lw = LayerShellQt::Window::get(win);
    if (!lw) {
        return;
    }

    const auto targetAnchors =
        anchorRight
            ? (LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) | LayerShellQt::Window::AnchorRight)
            : (LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) | LayerShellQt::Window::AnchorLeft);
    const QMargins targetMargins = anchorRight ? QMargins(0, qMax(0, marginTop), qMax(0, marginRight), 0)
                                               : QMargins(qMax(0, marginLeft), qMax(0, marginTop), 0, 0);

    // Blindagem Wayland LayerShell: superfícies ancoradas em apenas um eixo não podem mapear com largura/altura 0.
    const int safeW = qMax(1, desiredWidth > 0 ? desiredWidth : win->width());
    const int safeH = qMax(1, desiredHeight > 0 ? desiredHeight : win->height());

    const bool wasVisible = win->isVisible();
    const bool screenMismatch = m_topBarWindow && m_topBarWindow->screen() &&
                                (lw->screen() != m_topBarWindow->screen() || win->screen() != m_topBarWindow->screen());
    const bool anchorChanged = (lw->anchors() != targetAnchors);

    // Ao alternar âncora (ex.: Menu à esquerda → Centro de Controle à direita) ou monitor em uma janela
    // LayerShell reutilizada, remapeia a superfície Wayland mantendo o mesmo QQuickWindow + contexto OpenGL!
    if (wasVisible && (anchorChanged || screenMismatch)) {
        if (win->handle()) {
            KWindowEffects::enableBlurBehind(win, false);
        }
        win->hide();
    }

    if (m_topBarWindow && m_topBarWindow->screen() && (!win->isVisible() || screenMismatch)) {
        lw->setScreen(m_topBarWindow->screen());
        if (win->screen() != m_topBarWindow->screen()) {
            win->setScreen(m_topBarWindow->screen());
        }
    }

    lw->setAnchors(targetAnchors);
    lw->setMargins(targetMargins);
    if (win->width() != safeW || win->height() != safeH) {
        win->resize(safeW, safeH);
    }
    lw->setDesiredSize(QSize(safeW, safeH));

    if (wasVisible && !win->isVisible()) {
        win->show();
        if (!win->flags().testFlag(Qt::WindowDoesNotAcceptFocus)) {
            win->requestActivate();
        }
    }
    if (win->isVisible()) {
        win->requestUpdate();
    }
}

void DockTopBarBackend::positionOsdWindow(QQuickWindow *win, int desiredWidth, int desiredHeight, int bottomMargin)
{
    if (!win) {
        return;
    }
    LayerShellQt::Window *lw = LayerShellQt::Window::get(win);
    if (!lw) {
        return;
    }
    const int safeW = qMax(120, desiredWidth > 0 ? desiredWidth : win->width());
    const int safeH = qMax(40, desiredHeight > 0 ? desiredHeight : win->height());
    lw->setScope(QStringLiteral("agildodock-topbar-osd"));
    lw->setLayer(LayerShellQt::Window::LayerOverlay);
    lw->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
    lw->setActivateOnShow(false);
    lw->setCloseOnDismissed(false);
    lw->setExclusiveZone(-1);
    lw->setAnchors(LayerShellQt::Window::AnchorBottom);
    lw->setMargins(QMargins(0, 0, 0, qMax(16, bottomMargin)));
    if (m_topBarWindow && m_topBarWindow->screen()) {
        lw->setScreen(m_topBarWindow->screen());
        if (win->screen() != m_topBarWindow->screen()) {
            win->setScreen(m_topBarWindow->screen());
        }
    }
    if (win->width() != safeW || win->height() != safeH) {
        win->resize(safeW, safeH);
    }
    lw->setDesiredSize(QSize(safeW, safeH));
    if (win->isVisible()) {
        win->requestUpdate();
    }
}

void DockTopBarBackend::setTopBarBlur(QQuickWindow *win, bool enable, int x, int y, int w, int h, int radius)
{
    if (!win || !win->isVisible() || !win->handle()) {
        return;
    }
    const bool isMainBar = (win == m_topBarWindow);
    if (!enable) {
        if (isMainBar && !m_lastTopBarBlurEnabled) {
            return;
        }
        if (isMainBar) {
            m_lastTopBarBlurEnabled = false;
            m_lastTopBarBlurRect = QRect();
            m_lastTopBarBlurRadius = -1;
        }
        KWindowEffects::enableBlurBehind(win, false);
        commitTopBarWaylandSurface(win);
        win->requestUpdate();
        return;
    }
    const int rw = (w > 0) ? w : win->width();
    const int rh = (h > 0) ? h : win->height();
    if (rw < 8 || rh < 4) {
        if (isMainBar && m_lastTopBarBlurEnabled) {
            m_lastTopBarBlurEnabled = false;
            m_lastTopBarBlurRect = QRect();
            m_lastTopBarBlurRadius = -1;
            KWindowEffects::enableBlurBehind(win, false);
            commitTopBarWaylandSurface(win);
            win->requestUpdate();
        }
        return;
    }
    const int clampedRadius = qBound(0, radius, qMin(rw, rh) / 2);
    const QRect targetRect(x, y, rw, rh);
    if (isMainBar && m_lastTopBarBlurEnabled && m_lastTopBarBlurRect == targetRect &&
        m_lastTopBarBlurRadius == clampedRadius) {
        return;
    }
    if (isMainBar) {
        m_lastTopBarBlurEnabled = true;
        m_lastTopBarBlurRect = targetRect;
        m_lastTopBarBlurRadius = clampedRadius;
    }
    if (clampedRadius > 0) {
        QPainterPath path;
        path.addRoundedRect(QRectF(x, y, rw, rh), clampedRadius, clampedRadius);
        const QPolygon poly = path.toFillPolygon().toPolygon();
        if (!poly.isEmpty()) {
            KWindowEffects::enableBlurBehind(win, true, QRegion(poly));
        }
    } else {
        KWindowEffects::enableBlurBehind(win, true, QRegion(targetRect));
    }
    if (win->isVisible()) {
        commitTopBarWaylandSurface(win);
        win->requestUpdate();
    }
}

void DockTopBarBackend::refreshActiveWindow()
{
    if (!m_enabled) {
        return;
    }

    QScreen *targetScreen =
        (m_topBarWindow && m_topBarWindow->screen()) ? m_topBarWindow->screen() : QGuiApplication::primaryScreen();
    const QRect screenGeom = targetScreen ? targetScreen->geometry() : QRect();

    PlasmaWaylandManager *wm = PlasmaWaylandManager::instance();
    if (wm && wm->isAvailable()) {
        // Atualiza lista de áreas de trabalho virtuais
        const QVariantList nextDesks = wm->virtualDesktops();
        if (nextDesks != m_virtualDesktops) {
            m_virtualDesktops = nextDesks;
            emit virtualDesktopsChanged();
        }

        const PlasmaWindowInfo active = wm->activeWindow();
        const bool nextFull =
            wm->hasFullscreenWindowOnScreen(screenGeom) || (!active.uuid.isEmpty() && active.isFullscreen());
        const bool nextMax = nextFull || wm->hasMaximizedWindowOnScreen(screenGeom);

        if (!active.uuid.isEmpty()) {
            QVariantMap meta;
            if (m_taskBackend) {
                meta = m_taskBackend->resolveAppMetadata(active.combinedClassLower(), active.title.toLower(),
                                                         active.procCmdlineLower, active.appId);
            }
            const QString nextName = meta.value(QStringLiteral("name")).toString().isEmpty()
                                         ? (active.appId.isEmpty() ? QStringLiteral("Área de Trabalho") : active.appId)
                                         : meta.value(QStringLiteral("name")).toString();
            const QString nextIcon = meta.value(QStringLiteral("icon")).toString();
            const QString nextCmd = meta.value(QStringLiteral("cmd")).toString();

            if (m_activeAppName != nextName || m_activeAppIcon != nextIcon || m_activeAppCmd != nextCmd ||
                m_activeWindowUuid != active.uuid || m_activeWindowTitle != active.title ||
                m_activeWindowFullscreen != nextFull || m_activeWindowMaximized != nextMax) {
                m_activeAppName = nextName;
                m_activeAppIcon = nextIcon;
                m_activeAppCmd = nextCmd;
                m_activeWindowUuid = active.uuid;
                m_activeWindowTitle = active.title;
                m_activeWindowFullscreen = nextFull;
                m_activeWindowMaximized = nextMax;
                emit activeAppChanged();
            }

            bindActiveAppMenu(active.appMenuServiceName, active.appMenuObjectPath);
            return;
        }

        // Quando um popup da própria barra está aberto, preservamos o último app/menu
        // para não piscar para "Área de Trabalho" — mas sempre propagamos tela cheia/maximizada!
        if (m_activePopupMenuId >= 0 && !nextFull) {
            if (m_activeWindowMaximized != nextMax) {
                m_activeWindowMaximized = nextMax;
                emit activeAppChanged();
            }
            return;
        }

        if (m_activeWindowFullscreen != nextFull || m_activeWindowMaximized != nextMax ||
            !m_activeWindowUuid.isEmpty() || m_activeAppName != QLatin1String("Área de Trabalho")) {
            m_activeAppName = QStringLiteral("Área de Trabalho");
            m_activeAppIcon = QStringLiteral("user-desktop");
            m_activeAppCmd.clear();
            m_activeWindowUuid.clear();
            m_activeWindowTitle.clear();
            m_activeWindowFullscreen = nextFull;
            m_activeWindowMaximized = nextMax;
            emit activeAppChanged();
        }
        bindActiveAppMenu(QString(), QString());
        return;
    }

    if (DockHyprlandHelper::isHyprlandActive()) {
        const HyprClient active = DockHyprlandHelper::getActiveWindow();
        const bool nextFull = active.fullscreen || DockHyprlandHelper::hasFullscreenWindowOnScreen(screenGeom);
        const bool nextMax = nextFull || DockHyprlandHelper::hasMaximizedWindowOnScreen(screenGeom);
        if (!active.address.isEmpty()) {
            QVariantMap meta;
            if (m_taskBackend) {
                meta = m_taskBackend->resolveAppMetadata(active.cls.toLower(), active.title.toLower(), QString(),
                                                         active.cls);
            }
            const QString nextName = meta.value(QStringLiteral("name")).toString().isEmpty()
                                         ? active.cls
                                         : meta.value(QStringLiteral("name")).toString();
            const QString nextIcon = meta.value(QStringLiteral("icon")).toString();
            const QString nextCmd = meta.value(QStringLiteral("cmd")).toString();
            if (m_activeAppName != nextName || m_activeAppIcon != nextIcon || m_activeAppCmd != nextCmd ||
                m_activeWindowUuid != active.address || m_activeWindowTitle != active.title ||
                m_activeWindowFullscreen != nextFull || m_activeWindowMaximized != nextMax) {
                m_activeAppName = nextName;
                m_activeAppIcon = nextIcon;
                m_activeAppCmd = nextCmd;
                m_activeWindowUuid = active.address;
                m_activeWindowTitle = active.title;
                m_activeWindowFullscreen = nextFull;
                m_activeWindowMaximized = nextMax;
                emit activeAppChanged();
            }
        } else if (m_activeWindowFullscreen != nextFull || m_activeWindowMaximized != nextMax) {
            m_activeWindowFullscreen = nextFull;
            m_activeWindowMaximized = nextMax;
            emit activeAppChanged();
        }
    }
}

void DockTopBarBackend::bindActiveAppMenu(const QString &service, const QString &path)
{
    if (m_menuService == service && m_menuPath == path) {
        return;
    }

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!m_menuService.isEmpty() && !m_menuPath.isEmpty() && bus.isConnected()) {
        bus.disconnect(m_menuService, m_menuPath, QStringLiteral("com.canonical.dbusmenu"),
                       QStringLiteral("LayoutUpdated"), this, SLOT(onActiveMenuLayoutUpdated(uint, int)));
    }

    m_menuService = service;
    m_menuPath = path;

    if (m_menuService.isEmpty() || m_menuPath.isEmpty()) {
        if (!m_globalMenuItems.isEmpty()) {
            m_globalMenuItems.clear();
            emit globalMenuChanged();
        }
        return;
    }

    if (bus.isConnected()) {
        bus.connect(m_menuService, m_menuPath, QStringLiteral("com.canonical.dbusmenu"),
                    QStringLiteral("LayoutUpdated"), this, SLOT(onActiveMenuLayoutUpdated(uint, int)));
    }
    fetchTopLevelMenuItems(m_menuService, m_menuPath);
}

void DockTopBarBackend::onActiveMenuLayoutUpdated(uint revision, int parentId)
{
    Q_UNUSED(revision);
    if (m_menuService.isEmpty() || m_menuPath.isEmpty()) {
        return;
    }
    if (parentId == 0) {
        fetchTopLevelMenuItems(m_menuService, m_menuPath);
    } else if (parentId == m_activePopupMenuId && m_activePopupService == m_menuService &&
               m_activePopupPath == m_menuPath) {
        fetchDbusMenuSubtree(m_menuService, m_menuPath, parentId, false);
    }
}

void DockTopBarBackend::fetchTopLevelMenuItems(const QString &service, const QString &path)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || service.isEmpty() || path.isEmpty()) {
        return;
    }

    const quint64 seq = ++m_topLevelFetchSeq;
    QDBusMessage msg = QDBusMessage::createMethodCall(service, path, QStringLiteral("com.canonical.dbusmenu"),
                                                      QStringLiteral("GetLayout"));
    msg << static_cast<int>(0) << static_cast<int>(1) << QStringList();

    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1200), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, seq, service, path]() {
        const QDBusMessage reply = watcher->reply();
        watcher->deleteLater();
        if (seq != m_topLevelFetchSeq || service != m_menuService || path != m_menuPath) {
            return;
        }
        const QVariantList raw = extractDbusMenuChildren(reply);
        QVariantList filtered;
        filtered.reserve(raw.size());
        for (const QVariant &v : raw) {
            const QVariantMap m = v.toMap();
            if (!m.value(QStringLiteral("isSeparator")).toBool() &&
                !m.value(QStringLiteral("label")).toString().isEmpty()) {
                filtered.append(m);
            }
        }
        if (filtered != m_globalMenuItems) {
            m_globalMenuItems = std::move(filtered);
            emit globalMenuChanged();
        }
    });
}

void DockTopBarBackend::requestGlobalMenuPopup(int menuId)
{
    if (m_menuService.isEmpty() || m_menuPath.isEmpty() || menuId < 0) {
        return;
    }
    requestDbusMenuPopup(m_menuService, m_menuPath, menuId);
}

void DockTopBarBackend::requestDbusMenuPopup(const QString &service, const QString &menuPath, int parentId)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || service.isEmpty() || menuPath.isEmpty()) {
        return;
    }

    m_activePopupService = service;
    m_activePopupPath = menuPath;
    m_activePopupMenuId = parentId;

    // Notifica AboutToShow para apps que populam submenus sob demanda (Qt/KDE/GTK).
    QDBusMessage aboutMsg = QDBusMessage::createMethodCall(service, menuPath, QStringLiteral("com.canonical.dbusmenu"),
                                                           QStringLiteral("AboutToShow"));
    aboutMsg << parentId;

    const quint64 seq = ++m_popupFetchSeq;
    const bool isTray = (service != m_menuService || menuPath != m_menuPath);
    auto *aboutWatcher = new QDBusPendingCallWatcher(bus.asyncCall(aboutMsg, 600), this);
    connect(aboutWatcher, &QDBusPendingCallWatcher::finished, this,
            [this, aboutWatcher, seq, service, menuPath, parentId, isTray]() {
                aboutWatcher->deleteLater();
                if (seq != m_popupFetchSeq) {
                    return;
                }
                fetchDbusMenuSubtree(service, menuPath, parentId, isTray);
            });
}

void DockTopBarBackend::fetchDbusMenuSubtree(const QString &service, const QString &path, int parentId,
                                             bool isTrayPopup)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }

    const quint64 seq = m_popupFetchSeq;
    QDBusMessage msg = QDBusMessage::createMethodCall(service, path, QStringLiteral("com.canonical.dbusmenu"),
                                                      QStringLiteral("GetLayout"));
    msg << parentId << static_cast<int>(2) << QStringList();

    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1200), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, seq, service, path, isTrayPopup]() {
        const QDBusMessage reply = watcher->reply();
        watcher->deleteLater();
        if (seq != m_popupFetchSeq) {
            return;
        }
        m_popupMenuItems = extractDbusMenuChildren(reply);
        emit popupMenuChanged();
        if (isTrayPopup && !m_popupMenuItems.isEmpty()) {
            emit trayMenuReady(service, path);
        }
    });
}

void DockTopBarBackend::requestNestedSubmenu(int submenuId)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || m_activePopupService.isEmpty() || m_activePopupPath.isEmpty() || submenuId <= 0) {
        return;
    }

    const QString service = m_activePopupService;
    const QString path = m_activePopupPath;

    QDBusMessage aboutMsg = QDBusMessage::createMethodCall(service, path, QStringLiteral("com.canonical.dbusmenu"),
                                                           QStringLiteral("AboutToShow"));
    aboutMsg << submenuId;

    auto *aboutWatcher = new QDBusPendingCallWatcher(bus.asyncCall(aboutMsg, 600), this);
    connect(aboutWatcher, &QDBusPendingCallWatcher::finished, this, [this, aboutWatcher, service, path, submenuId]() {
        aboutWatcher->deleteLater();
        if (service != m_activePopupService || path != m_activePopupPath) {
            return;
        }
        QDBusMessage layoutMsg = QDBusMessage::createMethodCall(service, path, QStringLiteral("com.canonical.dbusmenu"),
                                                                QStringLiteral("GetLayout"));
        layoutMsg << submenuId << static_cast<int>(2) << QStringList();
        auto *layoutWatcher =
            new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(layoutMsg, 1200), this);
        connect(layoutWatcher, &QDBusPendingCallWatcher::finished, this,
                [this, layoutWatcher, service, path, submenuId]() {
                    const QDBusMessage reply = layoutWatcher->reply();
                    layoutWatcher->deleteLater();
                    if (service != m_activePopupService || path != m_activePopupPath) {
                        return;
                    }
                    const QVariantList items = extractDbusMenuChildren(reply);
                    emit nestedSubmenuReady(submenuId, items);
                });
    });
}

void DockTopBarBackend::triggerActivePopupItem(int itemId)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || m_activePopupService.isEmpty() || m_activePopupPath.isEmpty()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        m_activePopupService, m_activePopupPath, QStringLiteral("com.canonical.dbusmenu"), QStringLiteral("Event"));
    msg << itemId << QStringLiteral("clicked") << QVariant::fromValue(QDBusVariant(QVariant(0)))
        << static_cast<uint>(QDateTime::currentSecsSinceEpoch());
    bus.asyncCall(msg);
}

void DockTopBarBackend::closeActivePopupMenu()
{
    m_activePopupMenuId = -1;
    m_activePopupService.clear();
    m_activePopupPath.clear();
    if (!m_popupMenuItems.isEmpty()) {
        m_popupMenuItems.clear();
    }
    emit popupMenuChanged();
}

void DockTopBarBackend::minimizeActiveWindow()
{
    if (m_activeWindowUuid.isEmpty()) {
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
    if (PlasmaWaylandManager *wm = PlasmaWaylandManager::instance(); wm && wm->isAvailable()) {
        wm->activateVirtualDesktop(desktopId);
    }
}
