#include "dock_topbar_backend.h"
#include "dock_hardware_monitor.h"
#include "dock_hyprland_helper.h"
#include "plasma_wayland_manager.h"
#include "taskbackend.h"

#include <QClipboard>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutexLocker>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPainterPath>
#include <QProcess>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QScreen>
#include <QSettings>
#include <QStandardPaths>
#include <QSysInfo>
#include <QTextStream>
#include <QUrl>

#include <algorithm>
#include <fcntl.h>
#include <functional>
#include <unistd.h>

#include <KWindowEffects>
#include <LayerShellQt/Window>

namespace {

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

    const bool visible = props.contains(QStringLiteral("visible")) ? props.value(QStringLiteral("visible")).toBool() : true;
    if (!visible) {
        return {};
    }

    const QString typeStr = props.value(QStringLiteral("type")).toString();
    const bool isSeparator = (typeStr == QLatin1String("separator"));
    const QString rawLabel = props.value(QStringLiteral("label")).toString();
    const QString cleanLabel = DockTopBarBackend::cleanMenuLabel(rawLabel);
    const bool enabled = props.contains(QStringLiteral("enabled")) ? props.value(QStringLiteral("enabled")).toBool() : true;
    const QString iconName = props.value(QStringLiteral("icon-name")).toString();
    const QString toggleType = props.value(QStringLiteral("toggle-type")).toString();
    const int toggleState = props.value(QStringLiteral("toggle-state"), -1).toInt();
    const QString shortcut = formatShortcutVariant(props.value(QStringLiteral("shortcut")));
    const bool hasChildren = !children.isEmpty()
        || props.value(QStringLiteral("children-display")).toString() == QLatin1String("submenu");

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

static QImage decodeSniIconPixmap(const QVariant &v)
{
    if (!v.isValid() || !v.canConvert<QDBusArgument>()) {
        return {};
    }
    const QDBusArgument arg = v.value<QDBusArgument>();
    QImage best;
    int bestScore = -1;

    arg.beginArray();
    while (!arg.atEnd()) {
        int w = 0;
        int h = 0;
        QByteArray bytes;
        arg.beginStructure();
        arg >> w >> h >> bytes;
        arg.endStructure();

        if (w > 0 && h > 0 && w <= 512 && h <= 512 && bytes.size() >= w * h * 4) {
            QImage img(w, h, QImage::Format_ARGB32);
            const auto *src = reinterpret_cast<const uchar *>(bytes.constData());
            for (int y = 0; y < h; ++y) {
                auto *dst = reinterpret_cast<QRgb *>(img.scanLine(y));
                for (int x = 0; x < w; ++x) {
                    const int offset = (y * w + x) * 4;
                    // Spec StatusNotifierItem: pixels em ARGB32 network byte order (big-endian)
                    dst[x] = qRgba(src[offset + 1], src[offset + 2], src[offset + 3], src[offset]);
                }
            }
            const int score = (w >= 20 && w <= 64) ? (1000 + w) : w;
            if (score > bestScore) {
                bestScore = score;
                best = std::move(img);
            }
        }
    }
    arg.endArray();
    return best;
}

static QImage loadIconFromThemePath(const QString &themePath, const QString &iconName)
{
    if (themePath.isEmpty() || iconName.isEmpty()) {
        return {};
    }
    const QStringList exts = {QStringLiteral(".png"), QStringLiteral(".svg"), QStringLiteral("")};
    for (const QString &ext : exts) {
        const QString direct = themePath + QLatin1Char('/') + iconName + ext;
        if (QFileInfo::exists(direct)) {
            QImage img(direct);
            if (!img.isNull()) {
                return img;
            }
        }
    }
    return {};
}

static QString readFirstLineFile(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    return QString::fromUtf8(f.readLine()).trimmed();
}

static void startDetachedClean(const QString &program, const QStringList &args)
{
    QProcess proc;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.remove(QStringLiteral("QT_WAYLAND_SHELL_INTEGRATION"));
    proc.setProcessEnvironment(env);
    proc.setProgram(program);
    proc.setArguments(args);
    proc.startDetached();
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
        const QString lowerAll = (name + QLatin1Char(' ') + label + QLatin1Char(' ')
                                  + props.value(QStringLiteral("device.icon_name")).toString()
                                  + QLatin1Char(' ') + props.value(QStringLiteral("device.bus")).toString()).toLower();
        QString icon = QStringLiteral("audio-speakers-symbolic");
        if (lowerAll.contains(QLatin1String("headphone"))
            || lowerAll.contains(QLatin1String("headset"))
            || lowerAll.contains(QLatin1String("bluetooth"))
            || lowerAll.contains(QLatin1String("bluez"))
            || lowerAll.contains(QLatin1String("earbud"))
            || lowerAll.contains(QLatin1String("airpod"))) {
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
    : QObject(parent)
    , m_taskBackend(taskBackend)
    , m_activeAppName(QStringLiteral("Área de Trabalho"))
{
    loadStaticSystemInfo();
    m_hardware = new DockHardwareMonitor(this);

    {
        QSettings cached(QStringLiteral("AgildoSoft"), QStringLiteral("AgildoDock"));
        if (cached.contains(QStringLiteral("TopBarCache/weatherLat"))
            && cached.contains(QStringLiteral("TopBarCache/weatherLon"))) {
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
                : (est < 40 ? QStringLiteral("audio-volume-low-symbolic") : QStringLiteral("audio-volume-high-symbolic"));
            triggerOsd(icon, QStringLiteral("Volume"), qMin(100, est), QString::number(est) + QLatin1Char('%'), m_volumeMuted);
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
        bus.interface()->registerService(QStringLiteral("org.kde.kappmenuview"),
                                         QDBusConnectionInterface::QueueService,
                                         QDBusConnectionInterface::DontAllowReplacement);
        m_appMenuViewRegistered = true;

        // Garante que o módulo kded6 "appmenu" esteja carregado e reconfigurado.
        QDBusMessage loadMsg = QDBusMessage::createMethodCall(QStringLiteral("org.kde.kded6"),
                                                              QStringLiteral("/kded"),
                                                              QStringLiteral("org.kde.kded6"),
                                                              QStringLiteral("loadModule"));
        loadMsg << QStringLiteral("appmenu");
        bus.asyncCall(loadMsg);

        QDBusMessage reconfMsg = QDBusMessage::createMethodCall(QStringLiteral("org.kde.kappmenu"),
                                                                QStringLiteral("/KAppMenu"),
                                                                QStringLiteral("org.kde.kappmenu"),
                                                                QStringLiteral("reconfigure"));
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
            bus.registerObject(QStringLiteral("/org/freedesktop/Notifications"),
                               this,
                               QDBusConnection::ExportAdaptors);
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
        session.connect(QStringLiteral("org.kde.StatusNotifierWatcher"),
                        QStringLiteral("/StatusNotifierWatcher"),
                        QStringLiteral("org.kde.StatusNotifierWatcher"),
                        QStringLiteral("StatusNotifierItemRegistered"),
                        this,
                        SLOT(onSniItemRegistered(QString)));
        session.connect(QStringLiteral("org.kde.StatusNotifierWatcher"),
                        QStringLiteral("/StatusNotifierWatcher"),
                        QStringLiteral("org.kde.StatusNotifierWatcher"),
                        QStringLiteral("StatusNotifierItemUnregistered"),
                        this,
                        SLOT(onSniItemUnregistered(QString)));

        // Monitora entrada/saída de players MPRIS2 e daemon de notificações sem polling
        session.connect(QStringLiteral("org.freedesktop.DBus"),
                        QStringLiteral("/org/freedesktop/DBus"),
                        QStringLiteral("org.freedesktop.DBus"),
                        QStringLiteral("NameOwnerChanged"),
                        this,
                        SLOT(onDbusNameOwnerChanged(QString,QString,QString)));

        // Brilho da tela (KDE Plasma 6 ScreenBrightness — funciona em monitores externos DDC/CI e laptops)
        session.connect(QStringLiteral("org.kde.ScreenBrightness"),
                        QStringLiteral("/org/kde/ScreenBrightness"),
                        QStringLiteral("org.kde.ScreenBrightness"),
                        QStringLiteral("BrightnessChanged"),
                        this,
                        SLOT(onScreenBrightnessChanged(QString,int,QString,QString)));
        session.connect(QStringLiteral("org.kde.ScreenBrightness"),
                        QStringLiteral("/org/kde/ScreenBrightness"),
                        QStringLiteral("org.kde.ScreenBrightness"),
                        QStringLiteral("BrightnessRangeChanged"),
                        this,
                        SLOT(onScreenBrightnessRangeChanged(QString,int,int)));
        session.connect(QStringLiteral("org.kde.ScreenBrightness"),
                        QStringLiteral("/org/kde/ScreenBrightness"),
                        QStringLiteral("org.kde.ScreenBrightness"),
                        QStringLiteral("DisplayAdded"),
                        this,
                        SLOT(refreshControlCenter()));
        session.connect(QStringLiteral("org.kde.ScreenBrightness"),
                        QStringLiteral("/org/kde/ScreenBrightness"),
                        QStringLiteral("org.kde.ScreenBrightness"),
                        QStringLiteral("DisplayRemoved"),
                        this,
                        SLOT(refreshControlCenter()));

        // Perfis de Energia (PowerDevil)
        session.connect(QStringLiteral("org.kde.Solid.PowerManagement"),
                        QStringLiteral("/org/kde/Solid/PowerManagement/Actions/PowerProfile"),
                        QStringLiteral("org.kde.Solid.PowerManagement.Actions.PowerProfile"),
                        QStringLiteral("currentProfileChanged"),
                        this,
                        SLOT(onPowerProfileChanged(QString)));

        // Luz Noturna (KWin NightLight)
        session.connect(QStringLiteral("org.kde.KWin"),
                        QStringLiteral("/org/kde/KWin/NightLight"),
                        QStringLiteral("org.freedesktop.DBus.Properties"),
                        QStringLiteral("PropertiesChanged"),
                        this,
                        SLOT(onNightLightPropertiesChanged(QString,QVariantMap,QStringList)));
    }

    QDBusConnection system = QDBusConnection::systemBus();
    if (system.isConnected()) {
        system.connect(QStringLiteral("org.freedesktop.NetworkManager"),
                       QStringLiteral("/org/freedesktop/NetworkManager"),
                       QStringLiteral("org.freedesktop.NetworkManager"),
                       QStringLiteral("StateChanged"),
                       this,
                       SLOT(onNetworkStateChanged()));
        system.connect(QStringLiteral("org.freedesktop.NetworkManager"),
                       QStringLiteral("/org/freedesktop/NetworkManager"),
                       QStringLiteral("org.freedesktop.DBus.Properties"),
                       QStringLiteral("PropertiesChanged"),
                       this,
                       SLOT(onNetworkStateChanged()));
        system.connect(QStringLiteral("org.freedesktop.UPower.PowerProfiles"),
                       QStringLiteral("/org/freedesktop/UPower/PowerProfiles"),
                       QStringLiteral("org.freedesktop.DBus.Properties"),
                       QStringLiteral("PropertiesChanged"),
                       this,
                       SLOT(onUPowerProfilesChanged(QString,QVariantMap,QStringList)));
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

void DockTopBarBackend::configureTopBarWindow(QQuickWindow *win,
                                              bool floating,
                                              int barHeight,
                                              int topMargin,
                                              int sideMargin,
                                              const QString &screenName,
                                              bool autoHide,
                                              bool reserveSpace,
                                              bool retractedSensorStrip)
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

    const LayerShellQt::Window::Anchors anchors = LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop)
        | LayerShellQt::Window::AnchorLeft
        | LayerShellQt::Window::AnchorRight;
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
            if (wasVis) win->hide();
            lw->setWantsToBeOnActiveScreen(true);
            m_appliedBarScreenName = desired;
            if (wasVis) win->show();
        }
    } else {
        QScreen *target = resolveScreenByName(desired);
        if (target) {
            const QString resolved = target->name();
            if (lw->wantsToBeOnActiveScreen() || lw->screen() != target || win->screen() != target || m_appliedBarScreenName != resolved) {
                const bool wasVis = win->isVisible();
                if (wasVis) win->hide();
                lw->setWantsToBeOnActiveScreen(false);
                lw->setScreen(target);
                win->setScreen(target);
                m_appliedBarScreenName = resolved;
                if (wasVis) win->show();
            }
        }
    }

    if (win->isVisible()) {
        win->requestUpdate();
    }
}

void DockTopBarBackend::setTopBarMapped(QQuickWindow *win,
                                        bool mapped,
                                        bool floating,
                                        int barHeight,
                                        int topMargin,
                                        int sideMargin,
                                        const QString &screenName,
                                        bool autoHide,
                                        bool reserveSpace)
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
    lw->setKeyboardInteractivity(nonInteractive
                                     ? LayerShellQt::Window::KeyboardInteractivityNone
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

void DockTopBarBackend::positionTopBarPopup(QQuickWindow *win,
                                            int marginLeft,
                                            int marginTop,
                                            bool anchorRight,
                                            int marginRight,
                                            int desiredWidth,
                                            int desiredHeight)
{
    if (!win) {
        return;
    }
    LayerShellQt::Window *lw = LayerShellQt::Window::get(win);
    if (!lw) {
        return;
    }

    const auto targetAnchors = anchorRight
        ? (LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) | LayerShellQt::Window::AnchorRight)
        : (LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) | LayerShellQt::Window::AnchorLeft);
    const QMargins targetMargins = anchorRight
        ? QMargins(0, qMax(0, marginTop), qMax(0, marginRight), 0)
        : QMargins(qMax(0, marginLeft), qMax(0, marginTop), 0, 0);

    // Blindagem Wayland LayerShell: superfícies ancoradas em apenas um eixo não podem mapear com largura/altura 0.
    const int safeW = qMax(1, desiredWidth > 0 ? desiredWidth : win->width());
    const int safeH = qMax(1, desiredHeight > 0 ? desiredHeight : win->height());

    const bool wasVisible = win->isVisible();
    const bool screenMismatch = m_topBarWindow && m_topBarWindow->screen()
        && (lw->screen() != m_topBarWindow->screen() || win->screen() != m_topBarWindow->screen());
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
            win->requestUpdate();
        }
        return;
    }
    const int clampedRadius = qBound(0, radius, qMin(rw, rh) / 2);
    const QRect targetRect(x, y, rw, rh);
    if (isMainBar && m_lastTopBarBlurEnabled
        && m_lastTopBarBlurRect == targetRect
        && m_lastTopBarBlurRadius == clampedRadius) {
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
        win->requestUpdate();
    }
}

void DockTopBarBackend::refreshActiveWindow()
{
    if (!m_enabled) {
        return;
    }

    QScreen *targetScreen = (m_topBarWindow && m_topBarWindow->screen())
        ? m_topBarWindow->screen()
        : QGuiApplication::primaryScreen();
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
        const bool nextFull = wm->hasFullscreenWindowOnScreen(screenGeom)
            || (!active.uuid.isEmpty() && active.isFullscreen());
        const bool nextMax = nextFull || wm->hasMaximizedWindowOnScreen(screenGeom);

        if (!active.uuid.isEmpty()) {
            QVariantMap meta;
            if (m_taskBackend) {
                meta = m_taskBackend->resolveAppMetadata(active.combinedClassLower(),
                                                         active.title.toLower(),
                                                         active.procCmdlineLower,
                                                         active.appId);
            }
            const QString nextName = meta.value(QStringLiteral("name")).toString().isEmpty()
                ? (active.appId.isEmpty() ? QStringLiteral("Área de Trabalho") : active.appId)
                : meta.value(QStringLiteral("name")).toString();
            const QString nextIcon = meta.value(QStringLiteral("icon")).toString();
            const QString nextCmd = meta.value(QStringLiteral("cmd")).toString();

            if (m_activeAppName != nextName || m_activeAppIcon != nextIcon
                || m_activeAppCmd != nextCmd || m_activeWindowUuid != active.uuid
                || m_activeWindowTitle != active.title
                || m_activeWindowFullscreen != nextFull
                || m_activeWindowMaximized != nextMax) {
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

        if (m_activeWindowFullscreen != nextFull || m_activeWindowMaximized != nextMax
            || !m_activeWindowUuid.isEmpty() || m_activeAppName != QLatin1String("Área de Trabalho")) {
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
                meta = m_taskBackend->resolveAppMetadata(active.cls.toLower(), active.title.toLower(), QString(), active.cls);
            }
            const QString nextName = meta.value(QStringLiteral("name")).toString().isEmpty()
                ? active.cls
                : meta.value(QStringLiteral("name")).toString();
            const QString nextIcon = meta.value(QStringLiteral("icon")).toString();
            const QString nextCmd = meta.value(QStringLiteral("cmd")).toString();
            if (m_activeAppName != nextName || m_activeAppIcon != nextIcon
                || m_activeAppCmd != nextCmd || m_activeWindowUuid != active.address
                || m_activeWindowTitle != active.title
                || m_activeWindowFullscreen != nextFull
                || m_activeWindowMaximized != nextMax) {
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
        bus.disconnect(m_menuService,
                       m_menuPath,
                       QStringLiteral("com.canonical.dbusmenu"),
                       QStringLiteral("LayoutUpdated"),
                       this,
                       SLOT(onActiveMenuLayoutUpdated(uint,int)));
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
        bus.connect(m_menuService,
                    m_menuPath,
                    QStringLiteral("com.canonical.dbusmenu"),
                    QStringLiteral("LayoutUpdated"),
                    this,
                    SLOT(onActiveMenuLayoutUpdated(uint,int)));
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
    } else if (parentId == m_activePopupMenuId && m_activePopupService == m_menuService && m_activePopupPath == m_menuPath) {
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
    QDBusMessage msg = QDBusMessage::createMethodCall(service,
                                                      path,
                                                      QStringLiteral("com.canonical.dbusmenu"),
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
            if (!m.value(QStringLiteral("isSeparator")).toBool()
                && !m.value(QStringLiteral("label")).toString().isEmpty()) {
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
    QDBusMessage aboutMsg = QDBusMessage::createMethodCall(service,
                                                           menuPath,
                                                           QStringLiteral("com.canonical.dbusmenu"),
                                                           QStringLiteral("AboutToShow"));
    aboutMsg << parentId;

    const quint64 seq = ++m_popupFetchSeq;
    const bool isTray = (service != m_menuService || menuPath != m_menuPath);
    auto *aboutWatcher = new QDBusPendingCallWatcher(bus.asyncCall(aboutMsg, 600), this);
    connect(aboutWatcher, &QDBusPendingCallWatcher::finished, this, [this, aboutWatcher, seq, service, menuPath, parentId, isTray]() {
        aboutWatcher->deleteLater();
        if (seq != m_popupFetchSeq) {
            return;
        }
        fetchDbusMenuSubtree(service, menuPath, parentId, isTray);
    });
}

void DockTopBarBackend::fetchDbusMenuSubtree(const QString &service, const QString &path, int parentId, bool isTrayPopup)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }

    const quint64 seq = m_popupFetchSeq;
    QDBusMessage msg = QDBusMessage::createMethodCall(service,
                                                      path,
                                                      QStringLiteral("com.canonical.dbusmenu"),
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

    QDBusMessage aboutMsg = QDBusMessage::createMethodCall(service,
                                                           path,
                                                           QStringLiteral("com.canonical.dbusmenu"),
                                                           QStringLiteral("AboutToShow"));
    aboutMsg << submenuId;

    auto *aboutWatcher = new QDBusPendingCallWatcher(bus.asyncCall(aboutMsg, 600), this);
    connect(aboutWatcher, &QDBusPendingCallWatcher::finished, this, [this, aboutWatcher, service, path, submenuId]() {
        aboutWatcher->deleteLater();
        if (service != m_activePopupService || path != m_activePopupPath) {
            return;
        }
        QDBusMessage layoutMsg = QDBusMessage::createMethodCall(service,
                                                                path,
                                                                QStringLiteral("com.canonical.dbusmenu"),
                                                                QStringLiteral("GetLayout"));
        layoutMsg << submenuId << static_cast<int>(2) << QStringList();
        auto *layoutWatcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(layoutMsg, 1200), this);
        connect(layoutWatcher, &QDBusPendingCallWatcher::finished, this, [this, layoutWatcher, service, path, submenuId]() {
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
    QDBusMessage msg = QDBusMessage::createMethodCall(m_activePopupService,
                                                      m_activePopupPath,
                                                      QStringLiteral("com.canonical.dbusmenu"),
                                                      QStringLiteral("Event"));
    msg << itemId
        << QStringLiteral("clicked")
        << QVariant::fromValue(QDBusVariant(QVariant(0)))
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

// ────────────────────────── Bandeja do Sistema (SNI) ──────────────────────────

void DockTopBarBackend::refreshTrayItems()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }

    QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.kde.StatusNotifierWatcher"),
                                                      QStringLiteral("/StatusNotifierWatcher"),
                                                      QStringLiteral("org.freedesktop.DBus.Properties"),
                                                      QStringLiteral("Get"));
    msg << QStringLiteral("org.kde.StatusNotifierWatcher")
        << QStringLiteral("RegisteredStatusNotifierItems");

    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1200), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
        const QDBusPendingReply<QDBusVariant> reply = *watcher;
        watcher->deleteLater();
        if (reply.isError()) {
            return;
        }
        const QStringList items = reply.value().variant().toStringList();
        const QSet<QString> currentSet(items.cbegin(), items.cend());

        // Remove itens que saíram
        for (int i = m_sniOrder.size() - 1; i >= 0; --i) {
            const QString key = m_sniOrder.at(i);
            if (!currentSet.contains(key)) {
                m_sniOrder.removeAt(i);
                m_sniEntries.remove(key);
                QMutexLocker locker(&m_sniPixmapMutex);
                m_sniPixmaps.remove(key);
            }
        }

        for (const QString &item : items) {
            if (!m_sniOrder.contains(item)) {
                m_sniOrder.append(item);
            }
            fetchSingleSniItem(item);
        }
        m_trayRebuildTimer->start();
    });
}

void DockTopBarBackend::onSniItemRegistered(const QString &serviceAndPath)
{
    if (!m_enabled || serviceAndPath.isEmpty()) {
        return;
    }
    if (!m_sniOrder.contains(serviceAndPath)) {
        m_sniOrder.append(serviceAndPath);
    }
    fetchSingleSniItem(serviceAndPath);
}

void DockTopBarBackend::onSniItemUnregistered(const QString &serviceAndPath)
{
    m_sniOrder.removeAll(serviceAndPath);
    m_sniEntries.remove(serviceAndPath);
    {
        QMutexLocker locker(&m_sniPixmapMutex);
        m_sniPixmaps.remove(serviceAndPath);
    }
    m_trayRebuildTimer->start();
}

void DockTopBarBackend::onSniItemUpdated(const QDBusMessage &msg)
{
    if (!m_enabled) {
        return;
    }
    const QString senderSvc = msg.service();
    const QString senderPath = msg.path();
    const QString directKey = senderSvc + senderPath;
    if (m_sniEntries.contains(directKey)) {
        fetchSingleSniItem(directKey);
        return;
    }
    for (auto it = m_sniEntries.cbegin(), end = m_sniEntries.cend(); it != end; ++it) {
        if (it.value().path == senderPath) {
            fetchSingleSniItem(it.key());
            return;
        }
    }
    refreshTrayItems();
}

void DockTopBarBackend::fetchSingleSniItem(const QString &serviceAndPath)
{
    const int slash = serviceAndPath.indexOf(QLatin1Char('/'));
    if (slash <= 0) {
        return;
    }
    const QString service = serviceAndPath.left(slash);
    const QString path = serviceAndPath.mid(slash);

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }

    QDBusMessage msg = QDBusMessage::createMethodCall(service,
                                                      path,
                                                      QStringLiteral("org.freedesktop.DBus.Properties"),
                                                      QStringLiteral("GetAll"));
    msg << QStringLiteral("org.kde.StatusNotifierItem");

    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1200), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, serviceAndPath, service, path]() {
        const QDBusPendingReply<QVariantMap> reply = *watcher;
        watcher->deleteLater();
        if (reply.isError()) {
            return;
        }
        const QVariantMap props = reply.value();
        const QString id = props.value(QStringLiteral("Id")).toString();
        if (id.contains(QLatin1String("agildodock"), Qt::CaseInsensitive)) {
            return;
        }

        SniEntry entry = m_sniEntries.value(serviceAndPath);
        const bool isNew = entry.key.isEmpty();
        entry.key = serviceAndPath;
        entry.service = service;
        entry.path = path;
        entry.id = id;
        entry.title = props.value(QStringLiteral("Title")).toString();
        if (entry.title.isEmpty()) {
            entry.title = id.isEmpty() ? service : id;
        }
        entry.status = props.value(QStringLiteral("Status")).toString();
        entry.iconName = props.value(QStringLiteral("IconName")).toString();
        entry.itemIsMenu = props.value(QStringLiteral("ItemIsMenu")).toBool();

        const QVariant menuVar = props.value(QStringLiteral("Menu"));
        if (menuVar.canConvert<QDBusObjectPath>()) {
            entry.menuPath = menuVar.value<QDBusObjectPath>().path();
        } else {
            entry.menuPath = menuVar.toString();
        }

        QImage pixmap = decodeSniIconPixmap(props.value(QStringLiteral("IconPixmap")));
        if (pixmap.isNull()) {
            const QString themePath = props.value(QStringLiteral("IconThemePath")).toString();
            pixmap = loadIconFromThemePath(themePath, entry.iconName);
        }

        if (!pixmap.isNull()) {
            QMutexLocker locker(&m_sniPixmapMutex);
            m_sniPixmaps.insert(serviceAndPath, pixmap);
            entry.hasPixmap = true;
            entry.pixmapRev += 1;
        } else {
            entry.hasPixmap = false;
        }

        m_sniEntries.insert(serviceAndPath, entry);

        if (isNew) {
            QDBusConnection sbus = QDBusConnection::sessionBus();
            sbus.connect(service, path, QStringLiteral("org.kde.StatusNotifierItem"), QStringLiteral("NewIcon"), this, SLOT(onSniItemUpdated(QDBusMessage)));
            sbus.connect(service, path, QStringLiteral("org.kde.StatusNotifierItem"), QStringLiteral("NewTitle"), this, SLOT(onSniItemUpdated(QDBusMessage)));
            sbus.connect(service, path, QStringLiteral("org.kde.StatusNotifierItem"), QStringLiteral("NewStatus"), this, SLOT(onSniItemUpdated(QDBusMessage)));
        }

        m_trayRebuildTimer->start();
    });
}

void DockTopBarBackend::rebuildTrayItemsList()
{
    QVariantList list;
    list.reserve(m_sniOrder.size());
    for (const QString &key : std::as_const(m_sniOrder)) {
        const auto it = m_sniEntries.constFind(key);
        if (it == m_sniEntries.cend()) {
            continue;
        }
        const SniEntry &e = it.value();
        if (e.status.compare(QLatin1String("Passive"), Qt::CaseInsensitive) == 0) {
            continue;
        }
        QVariantMap row;
        row.insert(QStringLiteral("key"), e.key);
        row.insert(QStringLiteral("service"), e.service);
        row.insert(QStringLiteral("path"), e.path);
        row.insert(QStringLiteral("id"), e.id);
        row.insert(QStringLiteral("title"), e.title);
        row.insert(QStringLiteral("iconName"), e.iconName.isEmpty() ? QStringLiteral("application-x-executable") : e.iconName);
        row.insert(QStringLiteral("hasPixmap"), e.hasPixmap);
        row.insert(QStringLiteral("pixmapRev"), e.pixmapRev);
        row.insert(QStringLiteral("itemIsMenu"), e.itemIsMenu);
        row.insert(QStringLiteral("menuPath"), e.menuPath);
        row.insert(QStringLiteral("attention"), e.status.compare(QLatin1String("NeedsAttention"), Qt::CaseInsensitive) == 0);
        list.append(row);
    }
    if (list != m_trayItems) {
        m_trayItems = std::move(list);
        emit trayItemsChanged();
    }
}

void DockTopBarBackend::activateTrayItem(const QString &service, const QString &path, int x, int y)
{
    const QString key = service + path;
    const SniEntry entry = m_sniEntries.value(key);
    if (entry.itemIsMenu && !entry.menuPath.isEmpty()) {
        requestDbusMenuPopup(service, entry.menuPath, 0);
        return;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(service,
                                                      path,
                                                      QStringLiteral("org.kde.StatusNotifierItem"),
                                                      QStringLiteral("Activate"));
    msg << x << y;
    bus.asyncCall(msg);
}

void DockTopBarBackend::secondaryActivateTrayItem(const QString &service, const QString &path, int x, int y)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(service,
                                                      path,
                                                      QStringLiteral("org.kde.StatusNotifierItem"),
                                                      QStringLiteral("SecondaryActivate"));
    msg << x << y;
    bus.asyncCall(msg);
}

void DockTopBarBackend::openTrayContextMenu(const QString &service, const QString &path, int x, int y)
{
    const QString key = service + path;
    const SniEntry entry = m_sniEntries.value(key);
    if (!entry.menuPath.isEmpty() && entry.menuPath != QLatin1String("/NO_DBUSMENU")) {
        requestDbusMenuPopup(service, entry.menuPath, 0);
        return;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(service,
                                                      path,
                                                      QStringLiteral("org.kde.StatusNotifierItem"),
                                                      QStringLiteral("ContextMenu"));
    msg << x << y;
    bus.asyncCall(msg);
}

QImage DockTopBarBackend::sniPixmapForKey(const QString &key) const
{
    QMutexLocker locker(&m_sniPixmapMutex);
    return m_sniPixmaps.value(key);
}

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
    if (QStandardPaths::findExecutable(QStringLiteral("wpctl")).isEmpty()) {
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
    proc->start(QStringLiteral("wpctl"), {QStringLiteral("get-volume"), QStringLiteral("@DEFAULT_AUDIO_SINK@")});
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
        QProcess::startDetached(QStringLiteral("wpctl"),
                                {QStringLiteral("set-mute"), QStringLiteral("@DEFAULT_AUDIO_SINK@"), QStringLiteral("0")});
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
            : (m_volumePercent < 40 ? QStringLiteral("audio-volume-low-symbolic") : QStringLiteral("audio-volume-high-symbolic"));
        triggerOsd(icon,
                   QStringLiteral("Volume"),
                   qMin(100, m_volumePercent),
                   QString::number(m_volumePercent) + QLatin1Char('%'),
                   m_volumeMuted);
    }
}

void DockTopBarBackend::toggleMute()
{
    m_volumeMuted = !m_volumeMuted;
    emit audioChanged();
    if (!m_controlCenterOpen) {
        const QString icon = (m_volumeMuted || m_volumePercent == 0)
            ? QStringLiteral("audio-volume-muted-symbolic")
            : (m_volumePercent < 40 ? QStringLiteral("audio-volume-low-symbolic") : QStringLiteral("audio-volume-high-symbolic"));
        triggerOsd(icon,
                   QStringLiteral("Volume"),
                   m_volumeMuted ? 0 : qMin(100, m_volumePercent),
                   m_volumeMuted ? QStringLiteral("Mudo") : (QString::number(m_volumePercent) + QLatin1Char('%')),
                   m_volumeMuted);
    }
    if (!QStandardPaths::findExecutable(QStringLiteral("wpctl")).isEmpty()) {
        QProcess::startDetached(QStringLiteral("wpctl"),
                                {QStringLiteral("set-mute"), QStringLiteral("@DEFAULT_AUDIO_SINK@"), QStringLiteral("toggle")});
        QTimer::singleShot(150, this, &DockTopBarBackend::refreshAudio);
    } else if (!QStandardPaths::findExecutable(QStringLiteral("pactl")).isEmpty()) {
        QProcess::startDetached(QStringLiteral("pactl"),
                                {QStringLiteral("set-sink-mute"), QStringLiteral("@DEFAULT_SINK@"), QStringLiteral("toggle")});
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
        const QString defaultSink = (exitCode == 0)
            ? QString::fromUtf8(defProc->readAllStandardOutput()).trimmed()
            : QString();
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
        listProc->start(pactlExe, {QStringLiteral("-f"), QStringLiteral("json"), QStringLiteral("list"), QStringLiteral("sinks")});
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

namespace {

void runKWriteConfigChain(QObject *ctx, const QList<QStringList> &argBatches, const std::function<void()> &onDone)
{
    QString exe = QStandardPaths::findExecutable(QStringLiteral("kwriteconfig6"));
    if (exe.isEmpty()) {
        exe = QStandardPaths::findExecutable(QStringLiteral("kwriteconfig5"));
    }
    if (exe.isEmpty() || argBatches.isEmpty()) {
        if (onDone) {
            onDone();
        }
        return;
    }
    auto *proc = new QProcess(ctx);
    const QStringList current = argBatches.first();
    const QList<QStringList> remaining = argBatches.mid(1);
    QObject::connect(proc, &QProcess::finished, ctx, [ctx, proc, remaining, onDone](int, QProcess::ExitStatus) {
        proc->deleteLater();
        runKWriteConfigChain(ctx, remaining, onDone);
    });
    QObject::connect(proc, &QProcess::errorOccurred, ctx, [proc, onDone](QProcess::ProcessError) {
        proc->deleteLater();
        if (onDone) {
            onDone();
        }
    });
    proc->start(exe, current);
}

void reconfigureKWinAsync()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.KWin"),
        QStringLiteral("/KWin"),
        QStringLiteral("org.kde.KWin"),
        QStringLiteral("reconfigure"));
    bus.asyncCall(msg);
}

int readSavedNightLightTempFromKwinrc(int fallbackKelvin)
{
    const QString kwinrcPath = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation)
        + QStringLiteral("/kwinrc");
    QFile f(kwinrcPath);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return fallbackKelvin;
    }
    bool inNightGroup = false;
    QTextStream in(&f);
    while (!in.atEnd()) {
        const QString line = in.readLine().trimmed();
        if (line.startsWith(QLatin1Char('['))) {
            inNightGroup = (line == QLatin1String("[NightColor]"));
            continue;
        }
        if (inNightGroup && line.startsWith(QLatin1String("NightTemperature="))) {
            bool ok = false;
            const int v = line.mid(17).trimmed().toInt(&ok);
            if (ok && v >= 2000 && v <= 6000) {
                return v;
            }
        }
    }
    return fallbackKelvin;
}

} // namespace

void DockTopBarBackend::refreshNightLight()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.KWin"),
        QStringLiteral("/org/kde/KWin/NightLight"),
        QStringLiteral("org.freedesktop.DBus.Properties"),
        QStringLiteral("GetAll"));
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
        const bool active = props.value(QStringLiteral("enabled")).toBool()
            || props.value(QStringLiteral("running")).toBool();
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

void DockTopBarBackend::onNightLightPropertiesChanged(const QString &iface,
                                                      const QVariantMap &changed,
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

    QList<QStringList> batches;
    if (nextActive) {
        batches.append({QStringLiteral("--file"), QStringLiteral("kwinrc"),
                        QStringLiteral("--group"), QStringLiteral("NightColor"),
                        QStringLiteral("--key"), QStringLiteral("Mode"), QStringLiteral("Constant")});
        batches.append({QStringLiteral("--file"), QStringLiteral("kwinrc"),
                        QStringLiteral("--group"), QStringLiteral("NightColor"),
                        QStringLiteral("--key"), QStringLiteral("NightTemperature"),
                        QString::number(qBound(2500, m_nightLightTemperature, 5500))});
        batches.append({QStringLiteral("--file"), QStringLiteral("kwinrc"),
                        QStringLiteral("--group"), QStringLiteral("NightColor"),
                        QStringLiteral("--key"), QStringLiteral("Active"), QStringLiteral("true")});
    } else {
        batches.append({QStringLiteral("--file"), QStringLiteral("kwinrc"),
                        QStringLiteral("--group"), QStringLiteral("NightColor"),
                        QStringLiteral("--key"), QStringLiteral("Active"), QStringLiteral("false")});
    }
    runKWriteConfigChain(this, batches, [this]() {
        reconfigureKWinAsync();
        QTimer::singleShot(250, this, &DockTopBarBackend::refreshNightLight);
    });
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
        QDBusMessage prevMsg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.KWin"),
            QStringLiteral("/org/kde/KWin/NightLight"),
            QStringLiteral("org.kde.KWin.NightLight"),
            QStringLiteral("preview"));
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

    QList<QStringList> batches;
    batches.append({QStringLiteral("--file"), QStringLiteral("kwinrc"),
                    QStringLiteral("--group"), QStringLiteral("NightColor"),
                    QStringLiteral("--key"), QStringLiteral("NightTemperature"),
                    QString::number(kelvin)});
    if (m_nightLightActive) {
        batches.append({QStringLiteral("--file"), QStringLiteral("kwinrc"),
                        QStringLiteral("--group"), QStringLiteral("NightColor"),
                        QStringLiteral("--key"), QStringLiteral("Mode"), QStringLiteral("Constant")});
        batches.append({QStringLiteral("--file"), QStringLiteral("kwinrc"),
                        QStringLiteral("--group"), QStringLiteral("NightColor"),
                        QStringLiteral("--key"), QStringLiteral("Active"), QStringLiteral("true")});
    }

    runKWriteConfigChain(this, batches, [this]() {
        QDBusConnection bus = QDBusConnection::sessionBus();
        if (bus.isConnected()) {
            QDBusMessage stopMsg = QDBusMessage::createMethodCall(
                QStringLiteral("org.kde.KWin"),
                QStringLiteral("/org/kde/KWin/NightLight"),
                QStringLiteral("org.kde.KWin.NightLight"),
                QStringLiteral("stopPreview"));
            bus.asyncCall(stopMsg);
        }
        reconfigureKWinAsync();
        QTimer::singleShot(250, this, &DockTopBarBackend::refreshNightLight);
    });
}

void DockTopBarBackend::refreshBrightness()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }

    // 1) API moderna do KDE Plasma 6 (org.kde.ScreenBrightness): suporta tanto laptops quanto monitores HDMI/DP via DDC/CI e KWin!
    QDBusMessage listMsg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.ScreenBrightness"),
        QStringLiteral("/org/kde/ScreenBrightness"),
        QStringLiteral("org.freedesktop.DBus.Properties"),
        QStringLiteral("Get"));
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
            QStringLiteral("org.kde.ScreenBrightness"),
            QStringLiteral("/org/kde/ScreenBrightness/") + dispName,
            QStringLiteral("org.freedesktop.DBus.Properties"),
            QStringLiteral("GetAll"));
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
        QStringLiteral("org.kde.Solid.PowerManagement.Actions.BrightnessControl"),
        QStringLiteral("brightnessMax"));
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
            QStringLiteral("org.kde.Solid.PowerManagement.Actions.BrightnessControl"),
            QStringLiteral("brightness"));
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

void DockTopBarBackend::onScreenBrightnessChanged(const QString &displayName, int brightness, const QString &clientName, const QString &context)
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
            triggerOsd(QStringLiteral("display-brightness-symbolic"),
                       QStringLiteral("Brilho"),
                       pct,
                       QString::number(pct) + QLatin1Char('%'),
                       false);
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
            QStringLiteral("org.kde.ScreenBrightness.Display"),
            QStringLiteral("SetBrightness"));
        // Flag 1 = SuppressIndicator (evita spam de OSD do KDE durante o arrasto do slider)
        msg << rawTarget << static_cast<uint>(1u);
        bus.asyncCall(msg);
        return;
    }

    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.Solid.PowerManagement"),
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
        QStringLiteral("org.kde.Solid.PowerManagement.Actions.PowerProfile"),
        QStringLiteral("profileChoices"));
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
            QStringLiteral("org.kde.Solid.PowerManagement.Actions.PowerProfile"),
            QStringLiteral("currentProfile"));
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
        QStringLiteral("org.freedesktop.UPower.PowerProfiles"),
        QStringLiteral("/org/freedesktop/UPower/PowerProfiles"),
        QStringLiteral("org.freedesktop.DBus.Properties"),
        QStringLiteral("GetAll"));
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

void DockTopBarBackend::onUPowerProfilesChanged(const QString &iface,
                                                const QVariantMap &changed,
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
                QStringLiteral("org.kde.Solid.PowerManagement.Actions.PowerProfile"),
                QStringLiteral("setProfile"));
            msg << profile;
            bus.asyncCall(msg);
            return;
        }
    }
    QDBusConnection sys = QDBusConnection::systemBus();
    if (sys.isConnected()) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.UPower.PowerProfiles"),
            QStringLiteral("/org/freedesktop/UPower/PowerProfiles"),
            QStringLiteral("org.freedesktop.DBus.Properties"),
            QStringLiteral("Set"));
        msg << QStringLiteral("org.freedesktop.UPower.PowerProfiles")
            << QStringLiteral("ActiveProfile")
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
    QDBusMessage ssMsg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.ScreenSaver"),
        QStringLiteral("/ScreenSaver"),
        QStringLiteral("org.freedesktop.ScreenSaver"),
        QStringLiteral("Inhibit"));
    ssMsg << QStringLiteral("AgildoDock") << QStringLiteral("Manter tela acesa (bloqueio impedido pelo usuário)");
    auto *wSs = new QDBusPendingCallWatcher(bus.asyncCall(ssMsg, 1000), this);
    connect(wSs, &QDBusPendingCallWatcher::finished, this, [this, wSs]() {
        const QDBusPendingReply<uint> rep = *wSs;
        wSs->deleteLater();
        if (!rep.isError()) {
            const uint cookie = rep.value();
            if (!m_screenLockInhibited) {
                QDBusMessage unMsg = QDBusMessage::createMethodCall(
                    QStringLiteral("org.freedesktop.ScreenSaver"),
                    QStringLiteral("/ScreenSaver"),
                    QStringLiteral("org.freedesktop.ScreenSaver"),
                    QStringLiteral("UnInhibit"));
                unMsg << cookie;
                QDBusConnection::sessionBus().asyncCall(unMsg);
            } else {
                m_screenSaverInhibitCookie = cookie;
            }
        }
    });

    // 2) Inibe suspensão automática do sistema (PowerDevil / FreeDesktop PowerManagement)
    QDBusMessage pmMsg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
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
                    QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
                    QStringLiteral("UnInhibit"));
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
                QStringLiteral("org.freedesktop.ScreenSaver"),
                QStringLiteral("/ScreenSaver"),
                QStringLiteral("org.freedesktop.ScreenSaver"),
                QStringLiteral("UnInhibit"));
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
                QStringLiteral("org.freedesktop.PowerManagement.Inhibit"),
                QStringLiteral("UnInhibit"));
            msg << m_powerInhibitCookie;
            bus.asyncCall(msg);
        }
        m_powerInhibitCookie = 0;
    }
}

// ────────────────────────── Central de Notificações (org.freedesktop.Notifications) ──────────────────────────

void DockTopBarBackend::setDoNotDisturb(bool on)
{
    if (m_doNotDisturb == on) {
        return;
    }
    m_doNotDisturb = on;
    if (m_doNotDisturb && !m_activeToast.isEmpty()) {
        if (m_toastHideTimer) {
            m_toastHideTimer->stop();
        }
        m_activeToast.clear();
        emit activeToastChanged();
    }
    emit notificationsChanged();
}

void DockTopBarBackend::toggleDoNotDisturb()
{
    setDoNotDisturb(!m_doNotDisturb);
}

void DockTopBarBackend::markNotificationsRead()
{
    if (m_unreadNotificationCount != 0) {
        m_unreadNotificationCount = 0;
        emit notificationsChanged();
    }
}

void DockTopBarBackend::dismissNotification(uint id)
{
    handleCloseNotification(id, 2u /* dismissed by user */);
}

void DockTopBarBackend::dismissActiveToast()
{
    if (m_toastHideTimer) {
        m_toastHideTimer->stop();
    }
    m_toastHoverPaused = false;
    if (!m_activeToast.isEmpty()) {
        m_activeToast.clear();
        emit activeToastChanged();
    }
}

void DockTopBarBackend::setToastHoverPaused(bool paused)
{
    m_toastHoverPaused = paused;
    if (!m_toastHideTimer || m_activeToast.isEmpty()) {
        return;
    }
    if (paused) {
        m_toastHideTimer->stop();
    } else {
        m_toastHideTimer->start(2600);
    }
}

void DockTopBarBackend::clearAllNotifications()
{
    const QVariantList prev = m_notifications;
    m_notifications.clear();
    m_unreadNotificationCount = 0;
    if (!m_activeToast.isEmpty()) {
        if (m_toastHideTimer) {
            m_toastHideTimer->stop();
        }
        m_activeToast.clear();
        emit activeToastChanged();
    }
    if (m_notificationAdaptor) {
        for (const QVariant &v : prev) {
            const uint nid = v.toMap().value(QStringLiteral("id")).toUInt();
            if (nid > 0) {
                emit m_notificationAdaptor->NotificationClosed(nid, 2u);
            }
        }
    }
    if (m_taskBackend) {
        m_taskBackend->clearAllDesktopNotificationBadges();
    }
    emit notificationsChanged();
}

void DockTopBarBackend::invokeNotificationAction(uint id, const QString &actionKey)
{
    if (id == 0) {
        return;
    }
    if (m_notificationAdaptor) {
        emit m_notificationAdaptor->ActionInvoked(id, actionKey);
    }
    if (m_activeToast.value(QStringLiteral("id")).toUInt() == id) {
        dismissActiveToast();
    }
}

uint DockTopBarBackend::handleIncomingNotification(const QString &appName,
                                                   uint replacesId,
                                                   const QString &appIcon,
                                                   const QString &summary,
                                                   const QString &body,
                                                   const QStringList &actions,
                                                   const QVariantMap &hints,
                                                   int expireTimeout)
{
    const uint id = (replacesId > 0) ? replacesId : m_nextNotificationId++;
    if (m_nextNotificationId == 0) {
        m_nextNotificationId = 1;
    }

    const QString cleanBody = stripNotificationMarkup(body);
    const QString cleanSummary = summary.trimmed().isEmpty() ? appName.trimmed() : summary.trimmed();
    QString resolvedIcon = appIcon.trimmed();
    if (resolvedIcon.isEmpty()) {
        resolvedIcon = hints.value(QStringLiteral("desktop-entry")).toString().trimmed();
    }
    if (resolvedIcon.isEmpty()) {
        resolvedIcon = QStringLiteral("notifications-symbolic");
    }
    const int urgency = hints.value(QStringLiteral("urgency"), 1).toInt();
    const bool transient = hints.value(QStringLiteral("transient"), false).toBool();

    QVariantList parsedActions;
    for (int i = 0; i + 1 < actions.size(); i += 2) {
        QVariantMap act;
        act.insert(QStringLiteral("key"), actions.at(i));
        act.insert(QStringLiteral("label"), actions.at(i + 1));
        parsedActions.append(act);
    }

    QVariantMap item;
    item.insert(QStringLiteral("id"), id);
    item.insert(QStringLiteral("appName"), appName.trimmed().isEmpty() ? QStringLiteral("Sistema") : appName.trimmed());
    item.insert(QStringLiteral("iconName"), resolvedIcon);
    item.insert(QStringLiteral("summary"), cleanSummary);
    item.insert(QStringLiteral("body"), cleanBody);
    item.insert(QStringLiteral("otpCode"), extractOtpCode(cleanSummary, cleanBody));
    item.insert(QStringLiteral("urgency"), urgency);
    item.insert(QStringLiteral("actions"), parsedActions);
    item.insert(QStringLiteral("timestampSec"), QDateTime::currentSecsSinceEpoch());
    item.insert(QStringLiteral("timeText"), QDateTime::currentDateTime().toString(QStringLiteral("HH:mm")));

    if (!transient) {
        bool replaced = false;
        for (int i = 0; i < m_notifications.size(); ++i) {
            if (m_notifications.at(i).toMap().value(QStringLiteral("id")).toUInt() == id) {
                m_notifications[i] = item;
                replaced = true;
                break;
            }
        }
        if (!replaced) {
            m_notifications.prepend(item);
            while (m_notifications.size() > 40) {
                m_notifications.removeLast();
            }
            m_unreadNotificationCount = qMin(99, m_unreadNotificationCount + 1);
            if (m_taskBackend) {
                const QString desktopEntry = hints.value(QStringLiteral("desktop-entry")).toString().trimmed();
                const QString appLow = appName.trimmed().toLower();
                const QString activeNameLow = m_activeAppName.trimmed().toLower();
                const QString activeCmdLow = m_activeAppCmd.trimmed().toLower();
                const bool appCurrentlyFocused = (!appLow.isEmpty() && !activeNameLow.isEmpty() && activeNameLow == appLow)
                    || (!desktopEntry.isEmpty() && !activeCmdLow.isEmpty()
                        && activeCmdLow.contains(desktopEntry.toLower()));
                if (!appCurrentlyFocused) {
                    m_taskBackend->recordDesktopNotification(appName, desktopEntry);
                }
            }
        }
        emit notificationsChanged();
    }

    // Exibe toast flutuante se Não Perturbe estiver desligado (ou se for notificação crítica urgency=2)
    if (!m_doNotDisturb || urgency >= 2) {
        m_activeToast = item;
        m_toastHoverPaused = false;
        emit activeToastChanged();
        if (m_toastHideTimer) {
            const int durMs = (expireTimeout > 0) ? qBound(2500, expireTimeout, 12000) : (urgency >= 2 ? 9000 : 5200);
            m_toastHideTimer->start(durMs);
        }
    }

    return id;
}

void DockTopBarBackend::handleCloseNotification(uint id, uint reason)
{
    if (id == 0) {
        return;
    }
    bool changed = false;
    for (int i = m_notifications.size() - 1; i >= 0; --i) {
        if (m_notifications.at(i).toMap().value(QStringLiteral("id")).toUInt() == id) {
            m_notifications.removeAt(i);
            changed = true;
        }
    }
    if (m_activeToast.value(QStringLiteral("id")).toUInt() == id) {
        dismissActiveToast();
    }
    if (changed) {
        m_unreadNotificationCount = qMin(m_unreadNotificationCount, static_cast<int>(m_notifications.size()));
        emit notificationsChanged();
    }
    if (m_notificationAdaptor) {
        emit m_notificationAdaptor->NotificationClosed(id, reason);
    }
}

void DockTopBarBackend::onNetworkStateChanged()
{
    if (m_enabled) {
        refreshNetwork();
    }
}

void DockTopBarBackend::refreshNetwork()
{
    QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.NetworkManager"),
                                                      QStringLiteral("/org/freedesktop/NetworkManager"),
                                                      QStringLiteral("org.freedesktop.DBus.Properties"),
                                                      QStringLiteral("Get"));
    msg << QStringLiteral("org.freedesktop.NetworkManager") << QStringLiteral("PrimaryConnection");

    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1000), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
        const QDBusPendingReply<QDBusVariant> reply = *watcher;
        watcher->deleteLater();
        if (reply.isError()) {
            return;
        }
        const QString connPath = reply.value().variant().value<QDBusObjectPath>().path();
        if (connPath.isEmpty() || connPath == QLatin1String("/")) {
            if (m_networkConnected || m_networkType != QLatin1String("offline")) {
                m_networkConnected = false;
                m_networkType = QStringLiteral("offline");
                m_networkName.clear();
                m_networkIcon = QStringLiteral("network-offline-symbolic");
                emit networkChanged();
            }
            return;
        }

        QDBusMessage connMsg = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.NetworkManager"),
            connPath,
            QStringLiteral("org.freedesktop.DBus.Properties"),
            QStringLiteral("GetAll"));
        connMsg << QStringLiteral("org.freedesktop.NetworkManager.Connection.Active");

        auto *cw = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(connMsg, 1000), this);
        connect(cw, &QDBusPendingCallWatcher::finished, this, [this, cw]() {
            const QDBusPendingReply<QVariantMap> crep = *cw;
            cw->deleteLater();
            if (crep.isError()) {
                return;
            }
            const QVariantMap props = crep.value();
            const QString rawType = props.value(QStringLiteral("Type")).toString();
            const QString id = props.value(QStringLiteral("Id")).toString();
            const bool isWifi = rawType.contains(QLatin1String("wireless"), Qt::CaseInsensitive);
            const QString nextType = isWifi ? QStringLiteral("wifi") : QStringLiteral("ethernet");
            const QString nextIcon = isWifi
                ? QStringLiteral("network-wireless-signal-excellent-symbolic")
                : QStringLiteral("network-wired-symbolic");

            if (!m_networkConnected || m_networkType != nextType || m_networkName != id || m_networkIcon != nextIcon) {
                m_networkConnected = true;
                m_networkType = nextType;
                m_networkName = id;
                m_networkIcon = nextIcon;
                emit networkChanged();
            }
        });
    });
}

void DockTopBarBackend::refreshBluetooth()
{
    QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.bluez"),
                                                      QStringLiteral("/"),
                                                      QStringLiteral("org.freedesktop.DBus.ObjectManager"),
                                                      QStringLiteral("GetManagedObjects"));
    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg, 800), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
        const QDBusMessage reply = watcher->reply();
        watcher->deleteLater();
        if (reply.type() == QDBusMessage::ErrorMessage || reply.arguments().isEmpty()) {
            if (m_bluetoothAvailable) {
                m_bluetoothAvailable = false;
                m_bluetoothPowered = false;
                m_bluetoothAdapterPath.clear();
                emit bluetoothChanged();
            }
            return;
        }
        // Parse a{oa{sa{sv}}} procurando org.bluez.Adapter1 e dispositivos pareados org.bluez.Device1
        const QDBusArgument top = reply.arguments().first().value<QDBusArgument>();
        QString foundPath;
        bool powered = false;
        QVariantList devices;
        top.beginMap();
        while (!top.atEnd()) {
            QDBusObjectPath objPath;
            QVariantMap ifaces;
            top.beginMapEntry();
            top >> objPath >> ifaces;
            top.endMapEntry();
            if (foundPath.isEmpty() && ifaces.contains(QStringLiteral("org.bluez.Adapter1"))) {
                foundPath = objPath.path();
                const QVariant adapterVar = ifaces.value(QStringLiteral("org.bluez.Adapter1"));
                if (adapterVar.canConvert<QDBusArgument>()) {
                    QVariantMap adapterProps;
                    adapterVar.value<QDBusArgument>() >> adapterProps;
                    powered = adapterProps.value(QStringLiteral("Powered")).toBool();
                }
            }
            if (ifaces.contains(QStringLiteral("org.bluez.Device1"))) {
                const QVariant devVar = ifaces.value(QStringLiteral("org.bluez.Device1"));
                if (devVar.canConvert<QDBusArgument>()) {
                    QVariantMap devProps;
                    devVar.value<QDBusArgument>() >> devProps;
                    const bool paired = devProps.value(QStringLiteral("Paired")).toBool();
                    const bool connected = devProps.value(QStringLiteral("Connected")).toBool();
                    if (paired || connected) {
                        QString name = devProps.value(QStringLiteral("Alias")).toString().trimmed();
                        if (name.isEmpty()) {
                            name = devProps.value(QStringLiteral("Name")).toString().trimmed();
                        }
                        if (name.isEmpty()) {
                            name = devProps.value(QStringLiteral("Address")).toString().trimmed();
                        }
                        QString icon = devProps.value(QStringLiteral("Icon")).toString().trimmed();
                        if (icon.isEmpty()) {
                            icon = QStringLiteral("network-bluetooth-symbolic");
                        } else if (!icon.endsWith(QLatin1String("-symbolic"))) {
                            icon += QStringLiteral("-symbolic");
                        }
                        int batteryPct = -1;
                        if (ifaces.contains(QStringLiteral("org.bluez.Battery1"))) {
                            const QVariant batVar = ifaces.value(QStringLiteral("org.bluez.Battery1"));
                            if (batVar.canConvert<QDBusArgument>()) {
                                QVariantMap batProps;
                                batVar.value<QDBusArgument>() >> batProps;
                                if (batProps.contains(QStringLiteral("Percentage"))) {
                                    batteryPct = batProps.value(QStringLiteral("Percentage")).toInt();
                                }
                            }
                        }
                        QVariantMap row;
                        row.insert(QStringLiteral("path"), objPath.path());
                        row.insert(QStringLiteral("name"), name);
                        row.insert(QStringLiteral("address"), devProps.value(QStringLiteral("Address")).toString());
                        row.insert(QStringLiteral("iconName"), icon);
                        row.insert(QStringLiteral("connected"), connected);
                        row.insert(QStringLiteral("batteryPercent"), batteryPct);
                        devices.append(row);
                    }
                }
            }
        }
        top.endMap();

        std::sort(devices.begin(), devices.end(), [](const QVariant &a, const QVariant &b) {
            const QVariantMap ma = a.toMap();
            const QVariantMap mb = b.toMap();
            const bool ca = ma.value(QStringLiteral("connected")).toBool();
            const bool cb = mb.value(QStringLiteral("connected")).toBool();
            if (ca != cb) {
                return ca;
            }
            return QString::localeAwareCompare(ma.value(QStringLiteral("name")).toString(),
                                               mb.value(QStringLiteral("name")).toString()) < 0;
        });

        const bool avail = !foundPath.isEmpty();
        if (avail && foundPath != m_bluetoothAdapterPath) {
            QDBusConnection::systemBus().connect(
                QStringLiteral("org.bluez"),
                foundPath,
                QStringLiteral("org.freedesktop.DBus.Properties"),
                QStringLiteral("PropertiesChanged"),
                this,
                SLOT(onBluetoothPropertiesChanged(QString,QVariantMap,QStringList)));
        }
        if (avail != m_bluetoothAvailable || powered != m_bluetoothPowered
            || foundPath != m_bluetoothAdapterPath || devices != m_bluetoothDevices) {
            m_bluetoothAvailable = avail;
            m_bluetoothPowered = powered;
            m_bluetoothAdapterPath = foundPath;
            m_bluetoothDevices = std::move(devices);
            emit bluetoothChanged();
        }
    });
}

void DockTopBarBackend::refreshBluetoothDevices()
{
    refreshBluetooth();
}

void DockTopBarBackend::toggleBluetoothDevice(const QString &devicePath, bool connectDev)
{
    if (devicePath.trimmed().isEmpty()) {
        return;
    }
    QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.bluez"),
        devicePath,
        QStringLiteral("org.bluez.Device1"),
        connectDev ? QStringLiteral("Connect") : QStringLiteral("Disconnect"));
    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(msg, 12000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w]() {
        w->deleteLater();
        QTimer::singleShot(350, this, &DockTopBarBackend::refreshBluetooth);
    });
}

// ────────────────────────── Rede Expansível (Wi-Fi / VPN) ──────────────────────────

QVariantList DockTopBarBackend::parseNmcliWifiOutput(const QString &raw)
{
    QVariantList out;
    QHash<QString, int> seenIdx;
    const QStringList lines = raw.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        // nmcli -t escapa ':' como '\:'. Separa respeitando escapes.
        QStringList cols;
        QString cur;
        for (int i = 0; i < line.size(); ++i) {
            if (line[i] == QLatin1Char('\\') && i + 1 < line.size() && line[i + 1] == QLatin1Char(':')) {
                cur.append(QLatin1Char(':'));
                ++i;
            } else if (line[i] == QLatin1Char(':')) {
                cols.append(cur);
                cur.clear();
            } else {
                cur.append(line[i]);
            }
        }
        cols.append(cur);
        if (cols.size() < 4) {
            continue;
        }
        const bool active = (cols.at(0).trimmed() == QLatin1String("yes") || cols.at(0).trimmed() == QLatin1String("*"));
        const QString ssid = cols.at(1).trimmed();
        if (ssid.isEmpty()) {
            continue;
        }
        const int signal = qBound(0, cols.at(2).trimmed().toInt(), 100);
        const QString security = cols.at(3).trimmed();
        const bool secured = !security.isEmpty() && security != QLatin1String("--");

        if (seenIdx.contains(ssid)) {
            const int idx = seenIdx.value(ssid);
            QVariantMap existing = out.at(idx).toMap();
            if (active || signal > existing.value(QStringLiteral("signal")).toInt()) {
                existing.insert(QStringLiteral("active"), active || existing.value(QStringLiteral("active")).toBool());
                existing.insert(QStringLiteral("signal"), qMax(signal, existing.value(QStringLiteral("signal")).toInt()));
                out[idx] = existing;
            }
            continue;
        }

        QVariantMap row;
        row.insert(QStringLiteral("ssid"), ssid);
        row.insert(QStringLiteral("active"), active);
        row.insert(QStringLiteral("signal"), signal);
        row.insert(QStringLiteral("secured"), secured);
        row.insert(QStringLiteral("iconName"),
                   signal >= 75 ? QStringLiteral("network-wireless-signal-excellent-symbolic")
                                : (signal >= 50 ? QStringLiteral("network-wireless-signal-good-symbolic")
                                                : (signal >= 25 ? QStringLiteral("network-wireless-signal-ok-symbolic")
                                                                : QStringLiteral("network-wireless-signal-weak-symbolic"))));
        seenIdx.insert(ssid, out.size());
        out.append(row);
    }

    std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap ma = a.toMap();
        const QVariantMap mb = b.toMap();
        const bool actA = ma.value(QStringLiteral("active")).toBool();
        const bool actB = mb.value(QStringLiteral("active")).toBool();
        if (actA != actB) {
            return actA;
        }
        return ma.value(QStringLiteral("signal")).toInt() > mb.value(QStringLiteral("signal")).toInt();
    });
    if (out.size() > 10) {
        out = out.mid(0, 10);
    }
    return out;
}

QVariantList DockTopBarBackend::parseNmcliVpnOutput(const QString &raw)
{
    QVariantList out;
    const QStringList lines = raw.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        QStringList cols;
        QString cur;
        for (int i = 0; i < line.size(); ++i) {
            if (line[i] == QLatin1Char('\\') && i + 1 < line.size() && line[i + 1] == QLatin1Char(':')) {
                cur.append(QLatin1Char(':'));
                ++i;
            } else if (line[i] == QLatin1Char(':')) {
                cols.append(cur);
                cur.clear();
            } else {
                cur.append(line[i]);
            }
        }
        cols.append(cur);
        if (cols.size() < 3) {
            continue;
        }
        const QString name = cols.at(0).trimmed();
        const QString type = cols.at(1).trimmed().toLower();
        const bool active = (cols.at(2).trimmed() == QLatin1String("yes"));
        if (name.isEmpty()) {
            continue;
        }
        if (type == QLatin1String("vpn") || type == QLatin1String("wireguard")) {
            QVariantMap row;
            row.insert(QStringLiteral("name"), name);
            row.insert(QStringLiteral("type"), type);
            row.insert(QStringLiteral("active"), active);
            out.append(row);
        }
    }
    return out;
}

void DockTopBarBackend::refreshNetworkDetails(bool rescan)
{
    if (m_networkDetailsBusy) {
        return;
    }
    const QString nmcli = QStandardPaths::findExecutable(QStringLiteral("nmcli"));
    if (nmcli.isEmpty()) {
        return;
    }
    m_networkDetailsBusy = true;
    emit networkDetailsChanged();

    auto *wifiProc = new QProcess(this);
    connect(wifiProc, &QProcess::finished, this, [this, wifiProc, nmcli](int exitCode, QProcess::ExitStatus) {
        const QString wifiOut = (exitCode == 0) ? QString::fromUtf8(wifiProc->readAllStandardOutput()) : QString();
        wifiProc->deleteLater();
        m_wifiNetworks = parseNmcliWifiOutput(wifiOut);

        auto *vpnProc = new QProcess(this);
        connect(vpnProc, &QProcess::finished, this, [this, vpnProc](int vpnExit, QProcess::ExitStatus) {
            const QString vpnOut = (vpnExit == 0) ? QString::fromUtf8(vpnProc->readAllStandardOutput()) : QString();
            vpnProc->deleteLater();
            m_vpnConnections = parseNmcliVpnOutput(vpnOut);
            m_networkDetailsBusy = false;
            emit networkDetailsChanged();
        });
        connect(vpnProc, &QProcess::errorOccurred, this, [this, vpnProc](QProcess::ProcessError) {
            vpnProc->deleteLater();
            m_networkDetailsBusy = false;
            emit networkDetailsChanged();
        });
        vpnProc->start(nmcli, {QStringLiteral("-t"), QStringLiteral("-f"), QStringLiteral("NAME,TYPE,ACTIVE"),
                               QStringLiteral("connection"), QStringLiteral("show")});
    });
    connect(wifiProc, &QProcess::errorOccurred, this, [this, wifiProc](QProcess::ProcessError) {
        wifiProc->deleteLater();
        m_networkDetailsBusy = false;
        emit networkDetailsChanged();
    });
    QStringList wifiArgs = {QStringLiteral("-t"), QStringLiteral("-f"), QStringLiteral("ACTIVE,SSID,SIGNAL,SECURITY"),
                            QStringLiteral("device"), QStringLiteral("wifi"), QStringLiteral("list")};
    if (rescan) {
        wifiArgs << QStringLiteral("--rescan") << QStringLiteral("yes");
    }
    wifiProc->start(nmcli, wifiArgs);
}

void DockTopBarBackend::connectWifiNetwork(const QString &ssid)
{
    const QString trimmed = ssid.trimmed();
    const QString nmcli = QStandardPaths::findExecutable(QStringLiteral("nmcli"));
    if (trimmed.isEmpty() || nmcli.isEmpty()) {
        return;
    }
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int exitCode, QProcess::ExitStatus) {
        proc->deleteLater();
        if (exitCode != 0) {
            // Rede nova protegida por senha: abre configurações do sistema para digitar credenciais.
            openSystemSettings(QStringLiteral("kcm_networkmanagement"));
        }
        refreshNetwork();
        QTimer::singleShot(450, this, [this]() { refreshNetworkDetails(false); });
    });
    proc->start(nmcli, {QStringLiteral("device"), QStringLiteral("wifi"), QStringLiteral("connect"), trimmed});
}

void DockTopBarBackend::toggleVpnConnection(const QString &name, bool currentlyActive)
{
    const QString trimmed = name.trimmed();
    const QString nmcli = QStandardPaths::findExecutable(QStringLiteral("nmcli"));
    if (trimmed.isEmpty() || nmcli.isEmpty()) {
        return;
    }
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, this, [this, proc](int, QProcess::ExitStatus) {
        proc->deleteLater();
        refreshNetwork();
        QTimer::singleShot(400, this, [this]() { refreshNetworkDetails(false); });
    });
    proc->start(nmcli, {QStringLiteral("connection"),
                        currentlyActive ? QStringLiteral("down") : QStringLiteral("up"),
                        trimmed});
}

// ────────────────────────── Liquid Glass OSD ──────────────────────────

void DockTopBarBackend::setControlCenterOpen(bool open)
{
    m_controlCenterOpen = open;
}

void DockTopBarBackend::triggerOsd(const QString &icon,
                                   const QString &label,
                                   int value,
                                   const QString &valueText,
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
        QStringLiteral(R"(\b(c[oó]digo|code|otp|token|pin|2fa|verific\w*|autentic\w*|confirm\w*|acesso|login|seguran[cç]a|security|passcode)\b)"),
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
    const QStringList entries = ledsDir.entryList({QStringLiteral("*::capslock")}, QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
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
            triggerOsd(QStringLiteral("input-caps-on"),
                       QStringLiteral("Caps Lock"),
                       state ? 100 : 0,
                       state ? QStringLiteral("Ativado") : QStringLiteral("Desativado"),
                       state == 0);
        }
    }
}

// ────────────────────────── Previsão do Tempo (Open-Meteo) ──────────────────────────

namespace {

static QString weatherConditionForWmo(int code)
{
    if (code == 0) return QStringLiteral("Céu limpo");
    if (code == 1 || code == 2) return QStringLiteral("Parcialmente nublado");
    if (code == 3) return QStringLiteral("Nublado");
    if (code == 45 || code == 48) return QStringLiteral("Neblina");
    if (code >= 51 && code <= 57) return QStringLiteral("Garoa");
    if (code >= 61 && code <= 67) return QStringLiteral("Chuva");
    if (code >= 71 && code <= 77) return QStringLiteral("Neve");
    if (code >= 80 && code <= 82) return QStringLiteral("Pancadas de chuva");
    if (code >= 85 && code <= 86) return QStringLiteral("Neve forte");
    if (code >= 95) return QStringLiteral("Tempestade");
    return QStringLiteral("Clima");
}

static QString weatherIconForWmo(int code, bool isDay)
{
    if (code == 0) return isDay ? QStringLiteral("weather-clear-symbolic") : QStringLiteral("weather-clear-night-symbolic");
    if (code == 1 || code == 2) return isDay ? QStringLiteral("weather-few-clouds-symbolic") : QStringLiteral("weather-few-clouds-night-symbolic");
    if (code == 3) return QStringLiteral("weather-clouds-symbolic");
    if (code == 45 || code == 48) return QStringLiteral("weather-fog-symbolic");
    if (code >= 51 && code <= 57) return QStringLiteral("weather-showers-scattered-symbolic");
    if ((code >= 61 && code <= 67) || (code >= 80 && code <= 82)) return QStringLiteral("weather-showers-symbolic");
    if ((code >= 71 && code <= 77) || (code >= 85 && code <= 86)) return QStringLiteral("weather-snow-symbolic");
    if (code >= 95) return QStringLiteral("weather-storm-symbolic");
    return isDay ? QStringLiteral("weather-clear-symbolic") : QStringLiteral("weather-clear-night-symbolic");
}

} // namespace

bool DockTopBarBackend::parseOpenMeteoJson(const QByteArray &raw, int &tempC, int &minC, int &maxC, int &wmoCode, bool &isDay)
{
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(raw, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) {
        return false;
    }
    const QJsonObject root = doc.object();
    const QJsonObject cur = root.value(QStringLiteral("current")).toObject();
    if (!cur.contains(QStringLiteral("temperature_2m"))) {
        return false;
    }
    tempC = qRound(cur.value(QStringLiteral("temperature_2m")).toDouble());
    wmoCode = cur.value(QStringLiteral("weather_code")).toInt(0);
    isDay = cur.value(QStringLiteral("is_day")).toInt(1) != 0;

    minC = tempC;
    maxC = tempC;
    const QJsonObject daily = root.value(QStringLiteral("daily")).toObject();
    const QJsonArray mins = daily.value(QStringLiteral("temperature_2m_min")).toArray();
    const QJsonArray maxs = daily.value(QStringLiteral("temperature_2m_max")).toArray();
    if (!mins.isEmpty()) {
        minC = qRound(mins.first().toDouble());
    }
    if (!maxs.isEmpty()) {
        maxC = qRound(maxs.first().toDouble());
    }
    return true;
}

bool DockTopBarBackend::parseOpenMeteoGeocodeJson(const QByteArray &raw, double &lat, double &lon, QString &resolvedName)
{
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(raw, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) {
        return false;
    }
    const QJsonArray results = doc.object().value(QStringLiteral("results")).toArray();
    if (results.isEmpty() || !results.first().isObject()) {
        return false;
    }
    const QJsonObject first = results.first().toObject();
    if (!first.contains(QStringLiteral("latitude")) || !first.contains(QStringLiteral("longitude"))) {
        return false;
    }
    lat = first.value(QStringLiteral("latitude")).toDouble();
    lon = first.value(QStringLiteral("longitude")).toDouble();
    resolvedName = first.value(QStringLiteral("name")).toString().trimmed();
    return true;
}

void DockTopBarBackend::refreshWeather(bool force)
{
    if (!m_weatherEnabled || m_weatherLoading) {
        return;
    }
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    if (!force && m_weatherLoaded && (nowMs - m_lastWeatherFetchMs) < 30 * 60 * 1000) {
        return;
    }
    if (!m_netManager) {
        m_netManager = new QNetworkAccessManager(this);
    }

    m_weatherLoading = true;
    emit weatherChanged();

    const QString manualQuery = m_weatherManualCity.trimmed();
    const bool manualMatchesCache = !manualQuery.isEmpty()
        && m_hasWeatherCoords
        && manualQuery.compare(m_weatherGeocodedQuery, Qt::CaseInsensitive) == 0;
    const bool autoMatchesCache = manualQuery.isEmpty()
        && m_hasWeatherCoords
        && m_weatherGeocodedQuery.isEmpty();

    if ((manualMatchesCache || autoMatchesCache) && (!force || manualMatchesCache)) {
        fetchWeatherForCoordinates(m_weatherLat, m_weatherLon);
        return;
    }

    // Cidade manual informada pelo usuário → Geocoding Open-Meteo (sem chave de API)
    if (!manualQuery.isEmpty()) {
        const QString geoUrl = QStringLiteral(
            "https://geocoding-api.open-meteo.com/v1/search?name=%1&count=1&language=pt&format=json")
                                   .arg(QString::fromUtf8(QUrl::toPercentEncoding(manualQuery)));
        QNetworkRequest req{QUrl(geoUrl)};
        req.setTransferTimeout(6000);
        req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("AgildoDock/1.6"));
        QNetworkReply *rep = m_netManager->get(req);
        connect(rep, &QNetworkReply::finished, this, [this, rep, manualQuery]() {
            const QByteArray payload = (rep->error() == QNetworkReply::NoError) ? rep->readAll() : QByteArray();
            rep->deleteLater();
            double lat = 0.0;
            double lon = 0.0;
            QString resolvedName;
            if (parseOpenMeteoGeocodeJson(payload, lat, lon, resolvedName)) {
                m_weatherLat = lat;
                m_weatherLon = lon;
                m_hasWeatherCoords = true;
                m_weatherGeocodedQuery = manualQuery;
                m_weatherCity = resolvedName.isEmpty() ? manualQuery : resolvedName;
                QSettings cached(QStringLiteral("AgildoSoft"), QStringLiteral("AgildoDock"));
                cached.setValue(QStringLiteral("TopBarCache/weatherLat"), m_weatherLat);
                cached.setValue(QStringLiteral("TopBarCache/weatherLon"), m_weatherLon);
                cached.setValue(QStringLiteral("TopBarCache/weatherCity"), m_weatherCity);
                cached.setValue(QStringLiteral("TopBarCache/weatherGeocodedQuery"), m_weatherGeocodedQuery);
                fetchWeatherForCoordinates(m_weatherLat, m_weatherLon);
                return;
            }
            m_weatherLoading = false;
            emit weatherChanged();
        });
        return;
    }

    QNetworkRequest geoReq(QUrl(QStringLiteral("https://get.geojs.io/v1/ip/geo.json")));
    geoReq.setTransferTimeout(6000);
    geoReq.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("AgildoDock/1.6"));
    QNetworkReply *geoRep = m_netManager->get(geoReq);
    connect(geoRep, &QNetworkReply::finished, this, [this, geoRep]() {
        const QByteArray payload = (geoRep->error() == QNetworkReply::NoError) ? geoRep->readAll() : QByteArray();
        geoRep->deleteLater();
        QJsonParseError err;
        const QJsonDocument doc = QJsonDocument::fromJson(payload, &err);
        if (err.error == QJsonParseError::NoError && doc.isObject()) {
            const QJsonObject obj = doc.object();
            const double lat = obj.value(QStringLiteral("latitude")).toString().toDouble();
            const double lon = obj.value(QStringLiteral("longitude")).toString().toDouble();
            const QString city = obj.value(QStringLiteral("city")).toString().trimmed();
            if (!qFuzzyIsNull(lat) || !qFuzzyIsNull(lon)) {
                m_weatherLat = lat;
                m_weatherLon = lon;
                m_hasWeatherCoords = true;
                m_weatherGeocodedQuery.clear();
                if (!city.isEmpty()) {
                    m_weatherCity = city;
                }
                QSettings cached(QStringLiteral("AgildoSoft"), QStringLiteral("AgildoDock"));
                cached.setValue(QStringLiteral("TopBarCache/weatherLat"), m_weatherLat);
                cached.setValue(QStringLiteral("TopBarCache/weatherLon"), m_weatherLon);
                cached.setValue(QStringLiteral("TopBarCache/weatherCity"), m_weatherCity);
                cached.setValue(QStringLiteral("TopBarCache/weatherGeocodedQuery"), QString());
                fetchWeatherForCoordinates(m_weatherLat, m_weatherLon);
                return;
            }
        }
        if (m_hasWeatherCoords) {
            fetchWeatherForCoordinates(m_weatherLat, m_weatherLon);
            return;
        }
        m_weatherLoading = false;
        emit weatherChanged();
    });
}

void DockTopBarBackend::fetchWeatherForCoordinates(double lat, double lon)
{
    if (!m_netManager) {
        m_netManager = new QNetworkAccessManager(this);
    }
    const QString urlStr = QStringLiteral(
        "https://api.open-meteo.com/v1/forecast?latitude=%1&longitude=%2"
        "&current=temperature_2m,weather_code,is_day"
        "&daily=temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=1")
                               .arg(QString::number(lat, 'f', 4), QString::number(lon, 'f', 4));
    QNetworkRequest req{QUrl(urlStr)};
    req.setTransferTimeout(7000);
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("AgildoDock/1.6"));
    QNetworkReply *rep = m_netManager->get(req);
    connect(rep, &QNetworkReply::finished, this, [this, rep]() {
        const QByteArray body = (rep->error() == QNetworkReply::NoError) ? rep->readAll() : QByteArray();
        rep->deleteLater();
        int tempC = 0;
        int minC = 0;
        int maxC = 0;
        int wmo = 0;
        bool isDay = true;
        if (parseOpenMeteoJson(body, tempC, minC, maxC, wmo, isDay)) {
            m_weatherTempC = tempC;
            m_weatherMinC = minC;
            m_weatherMaxC = maxC;
            m_weatherCondition = weatherConditionForWmo(wmo);
            m_weatherIconName = weatherIconForWmo(wmo, isDay);
            m_weatherLoaded = true;
            m_lastWeatherFetchMs = QDateTime::currentMSecsSinceEpoch();
        }
        m_weatherLoading = false;
        emit weatherChanged();
    });
}

// ────────────────────────── Modo Foco / Pomodoro ──────────────────────────

QString DockTopBarBackend::focusTimeText() const
{
    const int rem = qMax(0, m_focusRemainingSec);
    const int mins = rem / 60;
    const int secs = rem % 60;
    return QStringLiteral("%1:%2")
        .arg(mins, 2, 10, QLatin1Char('0'))
        .arg(secs, 2, 10, QLatin1Char('0'));
}

void DockTopBarBackend::startFocusTimer(int minutes, bool autoDnd)
{
    const int clampedMin = qBound(1, minutes, 180);
    m_focusDurationSec = clampedMin * 60;
    m_focusRemainingSec = m_focusDurationSec;
    m_focusRunning = true;
    m_focusPaused = false;

    if (autoDnd && !m_focusAutoDndActive) {
        m_focusPrevDndState = m_doNotDisturb;
        m_focusAutoDndActive = true;
        if (!m_doNotDisturb) {
            setDoNotDisturb(true);
        }
    }
    if (m_focusTimer) {
        m_focusTimer->start();
    }
    emit focusTimerChanged();
    triggerOsd(QStringLiteral("chronometer-symbolic"),
               QStringLiteral("Modo Foco"),
               100,
               QString::number(clampedMin) + QStringLiteral(" min"),
               false);
}

void DockTopBarBackend::togglePauseFocusTimer()
{
    if (!m_focusRunning) {
        return;
    }
    m_focusPaused = !m_focusPaused;
    if (m_focusTimer) {
        if (m_focusPaused) {
            m_focusTimer->stop();
        } else {
            m_focusTimer->start();
        }
    }
    emit focusTimerChanged();
}

void DockTopBarBackend::stopFocusTimer()
{
    if (m_focusTimer) {
        m_focusTimer->stop();
    }
    const bool wasRunning = m_focusRunning;
    m_focusRunning = false;
    m_focusPaused = false;
    m_focusRemainingSec = 0;
    if (m_focusAutoDndActive) {
        m_focusAutoDndActive = false;
        if (m_doNotDisturb != m_focusPrevDndState) {
            setDoNotDisturb(m_focusPrevDndState);
        }
    }
    if (wasRunning) {
        emit focusTimerChanged();
    }
}

void DockTopBarBackend::onFocusTimerTick()
{
    if (!m_focusRunning || m_focusPaused) {
        return;
    }
    if (m_focusRemainingSec > 1) {
        --m_focusRemainingSec;
        emit focusTimerChanged();
        return;
    }

    stopFocusTimer();
    QVariantMap hints;
    hints.insert(QStringLiteral("urgency"), 2);
    handleIncomingNotification(
        QStringLiteral("AgildoDock"),
        0,
        QStringLiteral("chronometer-symbolic"),
        QStringLiteral("Sessão de Foco concluída!"),
        QStringLiteral("Hora de fazer uma breve pausa."),
        {},
        hints,
        7000);
    triggerOsd(QStringLiteral("chronometer-symbolic"),
               QStringLiteral("Foco concluído"),
               100,
               QStringLiteral("OK"),
               false);
}

void DockTopBarBackend::onBluetoothPropertiesChanged(const QString &iface,
                                                     const QVariantMap &changed,
                                                     const QStringList &invalidated)
{
    Q_UNUSED(invalidated);
    if (iface == QLatin1String("org.bluez.Adapter1") && changed.contains(QStringLiteral("Powered"))) {
        const bool next = changed.value(QStringLiteral("Powered")).toBool();
        if (next != m_bluetoothPowered) {
            m_bluetoothPowered = next;
            emit bluetoothChanged();
        }
    }
}

void DockTopBarBackend::toggleBluetooth()
{
    if (!m_bluetoothAvailable || m_bluetoothAdapterPath.isEmpty()) {
        return;
    }
    const bool next = !m_bluetoothPowered;
    m_bluetoothPowered = next;
    emit bluetoothChanged();

    QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.bluez"),
                                                      m_bluetoothAdapterPath,
                                                      QStringLiteral("org.freedesktop.DBus.Properties"),
                                                      QStringLiteral("Set"));
    msg << QStringLiteral("org.bluez.Adapter1")
        << QStringLiteral("Powered")
        << QVariant::fromValue(QDBusVariant(next));
    QDBusConnection::systemBus().asyncCall(msg);
}

// ────────────────────────── MPRIS2 Media ──────────────────────────

void DockTopBarBackend::onDbusNameOwnerChanged(const QString &name,
                                               const QString &oldOwner,
                                               const QString &newOwner)
{
    Q_UNUSED(oldOwner);
    if (!m_enabled) {
        return;
    }
    if (name.startsWith(QLatin1String("org.mpris.MediaPlayer2."))) {
        refreshMprisPlayers();
    } else if (name == QLatin1String("org.freedesktop.Notifications") && newOwner.isEmpty() && !m_notificationServerOwned) {
        syncNotificationServerRegistration();
    }
}

void DockTopBarBackend::onMprisPropertiesChanged(const QString &iface,
                                                 const QVariantMap &changed,
                                                 const QStringList &invalidated)
{
    Q_UNUSED(changed);
    Q_UNUSED(invalidated);
    if (!m_enabled || iface != QLatin1String("org.mpris.MediaPlayer2.Player")) {
        return;
    }
    if (!m_activeMprisService.isEmpty()) {
        queryMprisPlayer(m_activeMprisService);
    }
}

void DockTopBarBackend::refreshMprisPlayers()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || !bus.interface()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.DBus"),
                                                      QStringLiteral("/org/freedesktop/DBus"),
                                                      QStringLiteral("org.freedesktop.DBus"),
                                                      QStringLiteral("ListNames"));
    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1000), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher]() {
        const QDBusPendingReply<QStringList> reply = *watcher;
        watcher->deleteLater();
        if (reply.isError()) {
            return;
        }
        QStringList players;
        for (const QString &svc : reply.value()) {
            if (svc.startsWith(QLatin1String("org.mpris.MediaPlayer2."))) {
                players.append(svc);
            }
        }
        m_mprisServices = players;

        if (players.isEmpty()) {
            if (m_mediaActive || m_mediaPlaying || !m_mediaTitle.isEmpty() || !m_mediaPlayers.isEmpty()) {
                m_activeMprisService.clear();
                m_mediaActive = false;
                m_mediaPlaying = false;
                m_mediaTitle.clear();
                m_mediaArtist.clear();
                m_mediaArtUrl.clear();
                m_mediaPlayerName.clear();
                m_mediaTrackId.clear();
                m_mediaLengthUs = 0;
                m_mediaPositionUs = 0;
                m_mediaCanSeek = false;
                m_mediaPlayers.clear();
                emit mediaChanged();
                emit mediaPositionChanged();
            }
            return;
        }

        const QString target = players.contains(m_activeMprisService) ? m_activeMprisService : players.first();
        QVariantList playersList;
        playersList.reserve(players.size());
        for (const QString &svc : players) {
            QString nice = svc.mid(23).section(QLatin1Char('.'), 0, 0);
            if (!nice.isEmpty()) {
                nice[0] = nice[0].toUpper();
            }
            QVariantMap p;
            p.insert(QStringLiteral("service"), svc);
            p.insert(QStringLiteral("label"), nice);
            p.insert(QStringLiteral("active"), svc == target);
            playersList.append(p);
        }
        const bool listChanged = (playersList != m_mediaPlayers);
        m_mediaPlayers = playersList;

        if (target != m_activeMprisService) {
            QDBusConnection sbus = QDBusConnection::sessionBus();
            if (!m_activeMprisService.isEmpty()) {
                sbus.disconnect(m_activeMprisService,
                                QStringLiteral("/org/mpris/MediaPlayer2"),
                                QStringLiteral("org.freedesktop.DBus.Properties"),
                                QStringLiteral("PropertiesChanged"),
                                this,
                                SLOT(onMprisPropertiesChanged(QString,QVariantMap,QStringList)));
            }
            m_activeMprisService = target;
            sbus.connect(m_activeMprisService,
                         QStringLiteral("/org/mpris/MediaPlayer2"),
                         QStringLiteral("org.freedesktop.DBus.Properties"),
                         QStringLiteral("PropertiesChanged"),
                         this,
                         SLOT(onMprisPropertiesChanged(QString,QVariantMap,QStringList)));
        }
        if (listChanged) {
            emit mediaChanged();
        }
        queryMprisPlayer(m_activeMprisService);
    });
}

void DockTopBarBackend::queryMprisPlayer(const QString &serviceName)
{
    if (serviceName.isEmpty()) {
        return;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(serviceName,
                                                      QStringLiteral("/org/mpris/MediaPlayer2"),
                                                      QStringLiteral("org.freedesktop.DBus.Properties"),
                                                      QStringLiteral("GetAll"));
    msg << QStringLiteral("org.mpris.MediaPlayer2.Player");

    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1000), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, serviceName]() {
        const QDBusPendingReply<QVariantMap> reply = *watcher;
        watcher->deleteLater();
        if (reply.isError() || serviceName != m_activeMprisService) {
            return;
        }
        const QVariantMap props = reply.value();
        const QString status = props.value(QStringLiteral("PlaybackStatus")).toString();
        const bool playing = (status == QLatin1String("Playing"));

        QVariantMap meta;
        const QVariant metaVar = props.value(QStringLiteral("Metadata"));
        if (metaVar.canConvert<QDBusArgument>()) {
            metaVar.value<QDBusArgument>() >> meta;
        } else {
            meta = metaVar.toMap();
        }

        const QString title = meta.value(QStringLiteral("xesam:title")).toString().trimmed();
        const QStringList artists = meta.value(QStringLiteral("xesam:artist")).toStringList();
        const QString artist = artists.join(QStringLiteral(", ")).trimmed();
        const QString artUrl = meta.value(QStringLiteral("mpris:artUrl")).toString().trimmed();
        const qint64 lengthUs = meta.value(QStringLiteral("mpris:length")).toLongLong();
        const qint64 posUs = props.value(QStringLiteral("Position")).toLongLong();
        const bool canSeek = props.value(QStringLiteral("CanSeek")).toBool() && lengthUs > 0;

        QString trackId;
        const QVariant tidVar = meta.value(QStringLiteral("mpris:trackid"));
        if (tidVar.canConvert<QDBusObjectPath>()) {
            trackId = tidVar.value<QDBusObjectPath>().path();
        } else {
            trackId = tidVar.toString();
        }

        QString playerNice = serviceName.mid(23).section(QLatin1Char('.'), 0, 0);
        if (!playerNice.isEmpty()) {
            playerNice[0] = playerNice[0].toUpper();
        }

        const bool active = !title.isEmpty() || playing || status == QLatin1String("Paused");
        const bool posChanged = (posUs != m_mediaPositionUs);
        m_mediaTrackId = trackId;
        m_mediaPositionUs = qMax<qint64>(0, posUs);

        if (active != m_mediaActive || playing != m_mediaPlaying || title != m_mediaTitle
            || artist != m_mediaArtist || artUrl != m_mediaArtUrl || playerNice != m_mediaPlayerName
            || lengthUs != m_mediaLengthUs || canSeek != m_mediaCanSeek) {
            m_mediaActive = active;
            m_mediaPlaying = playing;
            m_mediaTitle = title;
            m_mediaArtist = artist;
            m_mediaArtUrl = artUrl;
            m_mediaPlayerName = playerNice;
            m_mediaLengthUs = qMax<qint64>(0, lengthUs);
            m_mediaCanSeek = canSeek;
            emit mediaChanged();
        }
        if (posChanged) {
            emit mediaPositionChanged();
        }
    });
}

void DockTopBarBackend::selectMediaPlayer(const QString &serviceName)
{
    if (serviceName.isEmpty() || !m_mprisServices.contains(serviceName) || serviceName == m_activeMprisService) {
        return;
    }
    QDBusConnection sbus = QDBusConnection::sessionBus();
    if (!m_activeMprisService.isEmpty()) {
        sbus.disconnect(m_activeMprisService,
                        QStringLiteral("/org/mpris/MediaPlayer2"),
                        QStringLiteral("org.freedesktop.DBus.Properties"),
                        QStringLiteral("PropertiesChanged"),
                        this,
                        SLOT(onMprisPropertiesChanged(QString,QVariantMap,QStringList)));
    }
    m_activeMprisService = serviceName;
    sbus.connect(m_activeMprisService,
                 QStringLiteral("/org/mpris/MediaPlayer2"),
                 QStringLiteral("org.freedesktop.DBus.Properties"),
                 QStringLiteral("PropertiesChanged"),
                 this,
                 SLOT(onMprisPropertiesChanged(QString,QVariantMap,QStringList)));
    for (int i = 0; i < m_mediaPlayers.size(); ++i) {
        QVariantMap p = m_mediaPlayers.at(i).toMap();
        p.insert(QStringLiteral("active"), p.value(QStringLiteral("service")).toString() == serviceName);
        m_mediaPlayers[i] = p;
    }
    emit mediaChanged();
    queryMprisPlayer(m_activeMprisService);
}

void DockTopBarBackend::seekMediaToRatio(double ratio)
{
    if (m_activeMprisService.isEmpty() || !m_mediaCanSeek || m_mediaLengthUs <= 0 || m_mediaTrackId.isEmpty()) {
        return;
    }
    const double clamped = qBound(0.0, ratio, 1.0);
    const qint64 targetUs = static_cast<qint64>(clamped * static_cast<double>(m_mediaLengthUs));
    m_mediaPositionUs = targetUs;
    emit mediaPositionChanged();

    QDBusMessage msg = QDBusMessage::createMethodCall(m_activeMprisService,
                                                      QStringLiteral("/org/mpris/MediaPlayer2"),
                                                      QStringLiteral("org.mpris.MediaPlayer2.Player"),
                                                      QStringLiteral("SetPosition"));
    msg << QVariant::fromValue(QDBusObjectPath(m_mediaTrackId)) << targetUs;
    QDBusConnection::sessionBus().asyncCall(msg);
}

void DockTopBarBackend::refreshMediaPosition()
{
    if (m_activeMprisService.isEmpty() || !m_mediaActive) {
        return;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(m_activeMprisService,
                                                      QStringLiteral("/org/mpris/MediaPlayer2"),
                                                      QStringLiteral("org.freedesktop.DBus.Properties"),
                                                      QStringLiteral("Get"));
    msg << QStringLiteral("org.mpris.MediaPlayer2.Player") << QStringLiteral("Position");
    const QString svc = m_activeMprisService;
    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(msg, 600), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, svc]() {
        const QDBusPendingReply<QDBusVariant> rep = *w;
        w->deleteLater();
        if (rep.isError() || svc != m_activeMprisService) {
            return;
        }
        const qint64 posUs = qMax<qint64>(0, rep.value().variant().toLongLong());
        if (posUs != m_mediaPositionUs) {
            m_mediaPositionUs = posUs;
            emit mediaPositionChanged();
        }
    });
}

void DockTopBarBackend::mediaPlayPause()
{
    if (m_activeMprisService.isEmpty()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(m_activeMprisService,
                                                      QStringLiteral("/org/mpris/MediaPlayer2"),
                                                      QStringLiteral("org.mpris.MediaPlayer2.Player"),
                                                      QStringLiteral("PlayPause"));
    QDBusConnection::sessionBus().asyncCall(msg);
}

void DockTopBarBackend::mediaNext()
{
    if (m_activeMprisService.isEmpty()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(m_activeMprisService,
                                                      QStringLiteral("/org/mpris/MediaPlayer2"),
                                                      QStringLiteral("org.mpris.MediaPlayer2.Player"),
                                                      QStringLiteral("Next"));
    QDBusConnection::sessionBus().asyncCall(msg);
}

void DockTopBarBackend::mediaPrevious()
{
    if (m_activeMprisService.isEmpty()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(m_activeMprisService,
                                                      QStringLiteral("/org/mpris/MediaPlayer2"),
                                                      QStringLiteral("org.mpris.MediaPlayer2.Player"),
                                                      QStringLiteral("Previous"));
    QDBusConnection::sessionBus().asyncCall(msg);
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
        charging = (st.compare(QLatin1String("Charging"), Qt::CaseInsensitive) == 0
                    || st.compare(QLatin1String("Full"), Qt::CaseInsensitive) == 0);
        break;
    }

    if (found != m_hasBattery || pct != m_batteryPercent || charging != m_batteryCharging) {
        m_hasBattery = found;
        m_batteryPercent = pct;
        m_batteryCharging = charging;
        emit batteryChanged();
    }
}

// ────────────────────────── Ações do Menu da Distro ──────────────────────────

void DockTopBarBackend::lockScreen()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (bus.isConnected()) {
        QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.ScreenSaver"),
                                                          QStringLiteral("/ScreenSaver"),
                                                          QStringLiteral("org.freedesktop.ScreenSaver"),
                                                          QStringLiteral("Lock"));
        bus.asyncCall(msg);
        return;
    }
    startDetachedClean(QStringLiteral("loginctl"), {QStringLiteral("lock-session")});
}

void DockTopBarBackend::suspendSystem()
{
    QDBusConnection sys = QDBusConnection::systemBus();
    if (sys.isConnected()) {
        QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.login1"),
                                                          QStringLiteral("/org/freedesktop/login1"),
                                                          QStringLiteral("org.freedesktop.login1.Manager"),
                                                          QStringLiteral("Suspend"));
        msg << true;
        sys.asyncCall(msg);
        return;
    }
    startDetachedClean(QStringLiteral("systemctl"), {QStringLiteral("suspend")});
}

namespace {

void callPlasmaPowerOrFallback(QObject *ctx,
                               const QString &promptMethod,
                               const QString &shutdownMethod,
                               const std::function<void()> &fallback)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        if (fallback) {
            fallback();
        }
        return;
    }

    // 1) org.kde.LogoutPrompt e org.kde.Shutdown são serviços D-Bus ATIVÁVEIS sob demanda no KDE Plasma 6.
    //    Chamar isServiceRegistered() antes sempre retornava false, caindo direto em `loginctl terminate-user`
    //    e travando a sessão/SDDM! Aqui invocamos assincronamente para o D-Bus ativar o plasma-logout-greeter nativo.
    QDBusMessage promptMsg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.LogoutPrompt"),
        QStringLiteral("/LogoutPrompt"),
        QStringLiteral("org.kde.LogoutPrompt"),
        promptMethod);

    auto *pw = new QDBusPendingCallWatcher(bus.asyncCall(promptMsg, 3000), ctx);
    QObject::connect(pw, &QDBusPendingCallWatcher::finished, ctx, [ctx, pw, shutdownMethod, fallback]() {
        const bool promptErr = pw->isError();
        pw->deleteLater();
        if (!promptErr) {
            return;
        }

        // 2) Fallback KDE direto sem tela de confirmação: org.kde.Shutdown (também ativável via D-Bus).
        QDBusMessage shutMsg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.Shutdown"),
            QStringLiteral("/Shutdown"),
            QStringLiteral("org.kde.Shutdown"),
            shutdownMethod);
        auto *sw = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(shutMsg, 3000), ctx);
        QObject::connect(sw, &QDBusPendingCallWatcher::finished, ctx, [sw, fallback]() {
            const bool shutErr = sw->isError();
            sw->deleteLater();
            if (shutErr && fallback) {
                fallback();
            }
        });
    });
}

} // namespace

void DockTopBarBackend::rebootSystem()
{
    callPlasmaPowerOrFallback(this, QStringLiteral("promptReboot"), QStringLiteral("logoutAndReboot"), []() {
        QDBusConnection sys = QDBusConnection::systemBus();
        if (sys.isConnected()) {
            QDBusMessage msg = QDBusMessage::createMethodCall(
                QStringLiteral("org.freedesktop.login1"),
                QStringLiteral("/org/freedesktop/login1"),
                QStringLiteral("org.freedesktop.login1.Manager"),
                QStringLiteral("Reboot"));
            msg << true;
            sys.asyncCall(msg);
            return;
        }
        startDetachedClean(QStringLiteral("systemctl"), {QStringLiteral("reboot")});
    });
}

void DockTopBarBackend::shutdownSystem()
{
    callPlasmaPowerOrFallback(this, QStringLiteral("promptShutDown"), QStringLiteral("logoutAndShutdown"), []() {
        QDBusConnection sys = QDBusConnection::systemBus();
        if (sys.isConnected()) {
            QDBusMessage msg = QDBusMessage::createMethodCall(
                QStringLiteral("org.freedesktop.login1"),
                QStringLiteral("/org/freedesktop/login1"),
                QStringLiteral("org.freedesktop.login1.Manager"),
                QStringLiteral("PowerOff"));
            msg << true;
            sys.asyncCall(msg);
            return;
        }
        startDetachedClean(QStringLiteral("systemctl"), {QStringLiteral("poweroff")});
    });
}

void DockTopBarBackend::logoutSession()
{
    callPlasmaPowerOrFallback(this, QStringLiteral("promptLogout"), QStringLiteral("logout"), []() {
        if (DockHyprlandHelper::isHyprlandActive()) {
            startDetachedClean(QStringLiteral("hyprctl"), {QStringLiteral("dispatch"), QStringLiteral("exit")});
            return;
        }
        const QString sid = qEnvironmentVariable("XDG_SESSION_ID").trimmed();
        if (!sid.isEmpty()) {
            startDetachedClean(QStringLiteral("loginctl"), {QStringLiteral("terminate-session"), sid});
        }
    });
}

void DockTopBarBackend::openSystemSettings(const QString &module)
{
    if (!module.isEmpty() && !QStandardPaths::findExecutable(QStringLiteral("kcmshell6")).isEmpty()) {
        startDetachedClean(QStringLiteral("kcmshell6"), {module});
        return;
    }
    if (!QStandardPaths::findExecutable(QStringLiteral("systemsettings")).isEmpty()) {
        startDetachedClean(QStringLiteral("systemsettings"), module.isEmpty() ? QStringList{} : QStringList{module});
    }
}

void DockTopBarBackend::openAboutSystem()
{
    if (!QStandardPaths::findExecutable(QStringLiteral("kinfocenter")).isEmpty()) {
        startDetachedClean(QStringLiteral("kinfocenter"), {});
        return;
    }
    openSystemSettings(QStringLiteral("kcm_about-distro"));
}

void DockTopBarBackend::openSystemMonitor()
{
    if (!QStandardPaths::findExecutable(QStringLiteral("plasma-systemmonitor")).isEmpty()) {
        startDetachedClean(QStringLiteral("plasma-systemmonitor"), {});
        return;
    }
    if (!QStandardPaths::findExecutable(QStringLiteral("ksysguard")).isEmpty()) {
        startDetachedClean(QStringLiteral("ksysguard"), {});
    }
}

void DockTopBarBackend::openSearch()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (bus.isConnected()) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.krunner"),
            QStringLiteral("/App"),
            QStringLiteral("org.kde.krunner.App"),
            QStringLiteral("toggleDisplay"));
        // Chama KRunner (ativa automaticamente via D-Bus no KDE Plasma)
        auto *w = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1200), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [w]() {
            const bool err = w->isError();
            w->deleteLater();
            if (err) {
                if (!QStandardPaths::findExecutable(QStringLiteral("rofi")).isEmpty()) {
                    startDetachedClean(QStringLiteral("rofi"), {QStringLiteral("-show"), QStringLiteral("drun")});
                } else if (!QStandardPaths::findExecutable(QStringLiteral("wofi")).isEmpty()) {
                    startDetachedClean(QStringLiteral("wofi"), {QStringLiteral("--show"), QStringLiteral("drun")});
                }
            }
        });
        return;
    }
    if (!QStandardPaths::findExecutable(QStringLiteral("rofi")).isEmpty()) {
        startDetachedClean(QStringLiteral("rofi"), {QStringLiteral("-show"), QStringLiteral("drun")});
    }
}

void DockTopBarBackend::triggerWindowOverview()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (bus.isConnected() && bus.interface() && bus.interface()->isServiceRegistered(QStringLiteral("org.kde.kglobalaccel"))) {
        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.kglobalaccel"),
            QStringLiteral("/component/kwin"),
            QStringLiteral("org.kde.kglobalaccel.Component"),
            QStringLiteral("invokeShortcut"));
        msg << QStringLiteral("Overview");
        bus.asyncCall(msg);
        return;
    }
    if (DockHyprlandHelper::isHyprlandActive()) {
        startDetachedClean(QStringLiteral("hyprctl"), {QStringLiteral("dispatch"), QStringLiteral("overview:toggle")});
    }
}

void DockTopBarBackend::switchVirtualDesktopDelta(int delta)
{
    if (delta == 0 || m_virtualDesktops.size() < 2) {
        return;
    }
    int curIdx = -1;
    for (int i = 0; i < m_virtualDesktops.size(); ++i) {
        if (m_virtualDesktops.at(i).toMap().value(QStringLiteral("active")).toBool()) {
            curIdx = i;
            break;
        }
    }
    if (curIdx < 0) {
        curIdx = 0;
    }
    const int nextIdx = qBound(0, curIdx + (delta > 0 ? 1 : -1), static_cast<int>(m_virtualDesktops.size()) - 1);
    if (nextIdx == curIdx) {
        return;
    }
    const QString nextId = m_virtualDesktops.at(nextIdx).toMap().value(QStringLiteral("id")).toString();
    if (!nextId.isEmpty()) {
        activateVirtualDesktop(nextId);
    }
}

void DockTopBarBackend::takeScreenshot(const QString &mode)
{
    const QString m = mode.trimmed().toLower();
    // Pequeno atraso para que popups/menus da barra fechem completamente antes de congelar a tela.
    QTimer::singleShot(180, this, [m]() {
        if (!QStandardPaths::findExecutable(QStringLiteral("spectacle")).isEmpty()) {
            QStringList args;
            if (m == QLatin1String("fullscreen")) {
                args << QStringLiteral("-f");
            } else if (m == QLatin1String("window")) {
                args << QStringLiteral("-a");
            } else {
                args << QStringLiteral("-r");
            }
            startDetachedClean(QStringLiteral("spectacle"), args);
            return;
        }
        if (!QStandardPaths::findExecutable(QStringLiteral("grim")).isEmpty()) {
            const QString outFile = QDir::homePath() + QStringLiteral("/Pictures/Screenshot_")
                + QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd_HHmmss")) + QStringLiteral(".png");
            QDir().mkpath(QFileInfo(outFile).absolutePath());
            startDetachedClean(QStringLiteral("grim"), {outFile});
        }
    });
}

// ────────────────────────── DockNotificationAdaptor ──────────────────────────

DockNotificationAdaptor::DockNotificationAdaptor(DockTopBarBackend *parent)
    : QDBusAbstractAdaptor(parent)
    , m_backend(parent)
{
}

QStringList DockNotificationAdaptor::GetCapabilities()
{
    return {
        QStringLiteral("body"),
        QStringLiteral("body-markup"),
        QStringLiteral("actions"),
        QStringLiteral("icon-static"),
        QStringLiteral("persistence"),
    };
}

QString DockNotificationAdaptor::GetServerInformation(QString &vendor, QString &version, QString &spec_version)
{
    vendor = QStringLiteral("AgildoSoft");
    version = QStringLiteral(AGILDO_DOCK_VERSION);
    spec_version = QStringLiteral("1.2");
    return QStringLiteral("AgildoDock");
}

uint DockNotificationAdaptor::Notify(const QString &app_name,
                                     uint replaces_id,
                                     const QString &app_icon,
                                     const QString &summary,
                                     const QString &body,
                                     const QStringList &actions,
                                     const QVariantMap &hints,
                                     int expire_timeout)
{
    if (!m_backend) {
        return 0;
    }
    return m_backend->handleIncomingNotification(app_name, replaces_id, app_icon, summary, body, actions, hints, expire_timeout);
}

void DockNotificationAdaptor::CloseNotification(uint id)
{
    if (m_backend) {
        m_backend->handleCloseNotification(id, 3u /* closed by CloseNotification call */);
    }
}

// ────────────────────────── DockSniIconProvider ──────────────────────────

DockSniIconProvider::DockSniIconProvider(DockTopBarBackend *backend)
    : QQuickImageProvider(QQuickImageProvider::Image)
    , m_backend(backend)
{
}

QImage DockSniIconProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    QString key = id;
    const int qPos = key.indexOf(QLatin1Char('?'));
    if (qPos >= 0) {
        key = key.left(qPos);
    }
    key = QUrl::fromPercentEncoding(key.toUtf8());

    QImage img = m_backend ? m_backend->sniPixmapForKey(key) : QImage();
    if (img.isNull()) {
        if (size) {
            *size = QSize();
        }
        return {};
    }
    if (requestedSize.isValid() && requestedSize.width() > 0 && requestedSize.height() > 0
        && (img.width() > requestedSize.width() || img.height() > requestedSize.height())) {
        img = img.scaled(requestedSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    }
    if (size) {
        *size = img.size();
    }
    return img;
}
