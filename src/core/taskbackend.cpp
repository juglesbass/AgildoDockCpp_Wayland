#include "taskbackend.h"
#include "dock_app_launcher.h"
#include "dock_audio_client.h"
#include "dock_browser_integration.h"
#include "dock_config_manager.h"
#include "dock_hyprland_helper.h"
#include "dock_hyprland_capture.h"
#include "dock_icon_provider.h"
#include "dock_process_scanner.h"
#include "dock_window_management.h"
#include "plasma_wayland_manager.h"

#include <KConfigGroup>
#include <KSharedConfig>
#include <QClipboard>
#include <QDBusConnection>
#include <QDir>
#include <QEvent>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QIcon>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaObject>
#include <QPixmapCache>
#include <QPointer>
#include <QProcess>
#include <QProcessEnvironment>
#include <QQuickWindow>
#include <QScreen>
#include <QSettings>
#include <QStandardPaths>
#include <QStyleHints>
#include <QTextStream>
#include <QTimer>
#include <QUrl>
#include <utility>

#if defined(__GLIBC__)
#include <malloc.h>
#endif

namespace
{
/// Intervalo do timer: escaneamento /proc é pesado em máquinas com muitos processos (fallback sem protocolo nativo).
constexpr int kSystemPollIntervalMs = 1400;

static bool debugEnabledFromEnv()
{
    const QByteArray v = qgetenv("AGILDO_DOCK_DEBUG").trimmed();
    if (v.isEmpty()) {
        return false;
    }
    return v != "0" && v.toLower() != "false" && v.toLower() != "off";
}

static QStringList debugCategoriesFromEnv()
{
    const QString raw = QString::fromUtf8(qgetenv("AGILDO_DOCK_DEBUG_CATS")).trimmed().toLower();
    if (raw.isEmpty()) {
        return {};
    }
    QStringList out;
    const QStringList parts = raw.split(',', Qt::SkipEmptyParts);
    for (const QString &p : parts) {
        const QString cat = p.trimmed();
        if (!cat.isEmpty()) {
            out << cat;
        }
    }
    return out;
}
} // namespace

bool TaskBackend::isDolphinScopedCommand(const QString &commandLower)
{
    if (!commandLower.startsWith(QStringLiteral("dolphin"))) {
        return false;
    }
    return commandLower.contains(QStringLiteral("trash:/")) || commandLower.contains(QStringLiteral("~/downloads")) ||
           commandLower.contains(QStringLiteral("/downloads"));
}

QString TaskBackend::readProcCmdlineFile(const QString &path)
{
    return DockProcessScanner::readProcCmdlineFile(path);
}

TaskBackend::TaskBackend(QObject *parent, bool deferStartupWork) : QObject(parent)
{
    m_fullscreenBrowserClassesSet = DockHyprlandHelper::parseBrowserClassList(m_fullscreenBrowserClasses);
    m_debugLogsEnabled = debugEnabledFromEnv();
    m_audioClient = new DockAudioClient(this);
    const bool isHypr = DockHyprlandHelper::isHyprlandActive();

    // Garante tema de ícones + fallback antes de o QML instanciar Kirigami.Icon
    // (essencial em sessões Hyprland puras sem plasma-integration ou antes de qt6ct).
    const QString initialIconTheme = readConfiguredIconTheme();
    if (!initialIconTheme.isEmpty() && QIcon::themeName() != initialIconTheme) {
        QIcon::setThemeName(initialIconTheme);
    }
    if (QIcon::fallbackThemeName().isEmpty()) {
        QIcon::setFallbackThemeName(QStringLiteral("breeze-dark"));
    }

    if (isHypr && m_debugLogsEnabled) {
        qInfo() << "AgildoDock[hyprland]: Compositor Hyprland detectado e ativo.";
    }

#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    m_waylandManager = PlasmaWaylandManager::instance();
    // Sob Hyprland a ausencia deste protocolo e' esperada, nao um problema: o
    // aviso so' assustava. O efeito de minimizar-para-o-icone fica sem efeito,
    // porque nao ha' equivalente a set_minimized_geometry no Hyprland.
    if (!m_waylandManager->isAvailable() && !isHypr) {
        qWarning() << "AgildoDock: plasma-window-management interface indisponivel no Wayland!";
    }
#endif

    if (!windowManagementAvailable()) {
        qWarning() << "AgildoDock: sem integração nativa de janelas (Plasma Wayland, Hyprland ou X11) disponível nesta "
                      "sessão.";
    }
    if (m_debugLogsEnabled) {
        qInfo() << "AgildoDock[debug]: logs de debug ativos (AGILDO_DOCK_DEBUG)";
    }

    if (!deferStartupWork) {
        loadKnownApps();
        ensurePlasmaBrowserIntegrationHosts();

        setupNotificationBadgeWatcher();
        setupUnityLauncherProgressWatcher();
        setupBrowserDownloadWatcher();
        setupTrashWatcher();
        setupApplicationsWatcher();
        setupIconThemeWatcher();
    }

    if (QStyleHints *hints = QGuiApplication::styleHints()) {
        connect(hints, &QStyleHints::colorSchemeChanged, this,
                [this](Qt::ColorScheme) { emit systemPrefersDarkChanged(); });
    }

    m_screenReapplyTimer = new QTimer(this);
    m_screenReapplyTimer->setSingleShot(true);
    m_screenReapplyTimer->setInterval(150);
    connect(m_screenReapplyTimer, &QTimer::timeout, this, [this]() {
        if (m_mainWindow) {
            m_appliedScreenName.clear();
            applyLayerShellScreen(m_desiredScreenName);
            m_hasLastBlur = false;
        }
    });

    if (qGuiApp) {
        auto onScreensUpdated = [this]() {
            emit screensChanged();
            if (m_screenReapplyTimer) {
                m_screenReapplyTimer->start();
            }
        };
        connect(qGuiApp, &QGuiApplication::screenAdded, this, onScreensUpdated);
        connect(qGuiApp, &QGuiApplication::screenRemoved, this, onScreensUpdated);
        connect(qGuiApp, &QGuiApplication::primaryScreenChanged, this, onScreensUpdated);
    }

    m_progressNotifyTimer = new QTimer(this);
    m_progressNotifyTimer->setSingleShot(true);
    m_progressNotifyTimer->setInterval(16);
    connect(m_progressNotifyTimer, &QTimer::timeout, this, [this]() {
        const QSet<QString> cmds = std::exchange(m_pendingProgressNotifyCmds, {});
        for (const QString &cmd : cmds) {
            emit launcherProgressForCommandChanged(cmd);
        }
    });

    if (isPlasmaWaylandNativeActive()) {
        m_clearLastActiveTimer = new QTimer(this);
        m_clearLastActiveTimer->setSingleShot(true);
        m_clearLastActiveTimer->setInterval(200);
        connect(m_clearLastActiveTimer, &QTimer::timeout, this, [this]() {
            if (isPlasmaWaylandNativeActive() && m_waylandManager->activeWindow().uuid.isEmpty() &&
                !isOwnDockSurfaceActive()) {
                if (!m_lastActiveWindowUuid.isEmpty()) {
                    m_lastActiveWindowUuid.clear();
                    emitWindowsUpdatedCoalesced();
                }
            }
        });
        if (qGuiApp) {
            connect(qGuiApp, &QGuiApplication::focusWindowChanged, this, [this](QWindow *focusWindow) {
                if (!focusWindow && isPlasmaWaylandNativeActive()) {
                    if (m_waylandManager->activeWindow().uuid.isEmpty() && !m_lastActiveWindowUuid.isEmpty() &&
                        m_clearLastActiveTimer) {
                        m_clearLastActiveTimer->start();
                    }
                    QTimer::singleShot(0, this, &TaskBackend::syncFromPlasmaWayland);
                }
            });
        }
        m_overviewExitTimer = new QTimer(this);
        m_overviewExitTimer->setSingleShot(true);
        m_overviewExitTimer->setInterval(180);
        connect(m_overviewExitTimer, &QTimer::timeout, this, &TaskBackend::syncFromPlasmaWayland);
        connect(m_waylandManager, &PlasmaWaylandManager::windowsChanged, this, &TaskBackend::syncFromPlasmaWayland);
        connect(m_waylandManager, &PlasmaWaylandManager::windowRemoved, this, [this](const QString &uuid) {
            cancelPendingSnapshot(uuid);
            evictWindowThumbnail(uuid);
        });
        connect(m_waylandManager, &PlasmaWaylandManager::windowMinimized, this, [this](const QString &uuid) {
            if (m_autoCaptureMinimizedThumbnails && screencastAvailable()) {
                captureWindowSnapshot(uuid, false);
            }
        });
        connect(m_waylandManager, &PlasmaWaylandManager::windowStreamReady, this,
                [this](const QString &uuid, quint32 nodeId, quint64 objectSerial) {
                    if (m_pendingSnapshotUuids.contains(uuid)) {
                        startPendingSnapshotStream(uuid, nodeId, objectSerial);
                    }
                    emit windowStreamReady(uuid, nodeId, objectSerial);
                });
        connect(m_waylandManager, &PlasmaWaylandManager::windowStreamClosed, this, [this](const QString &uuid) {
            cancelPendingSnapshot(uuid);
            emit windowStreamClosed(uuid);
        });
        syncFromPlasmaWayland();
    } else if (DockHyprlandHelper::isHyprlandActive()) {
        // No Hyprland eventos chegam por .socket2.sock; apenas aquecemos o cache inicial uma vez.
        QTimer::singleShot(250, this, &TaskBackend::updateSystemState);
    } else {
        auto *timer = new QTimer(this);
        connect(timer, &QTimer::timeout, this, &TaskBackend::updateSystemState);
        timer->start(kSystemPollIntervalMs);
        QTimer::singleShot(250, this, &TaskBackend::updateSystemState);
    }
}

void TaskBackend::startDeferredInitialization()
{
    if (m_deferredInitStarted) {
        return;
    }
    m_deferredInitStarted = true;

    loadKnownAppsAsync();

    auto startWatchers = [this]() {
        if (m_deferredWatchersStarted) {
            return;
        }
        m_deferredWatchersStarted = true;
        ensurePlasmaBrowserIntegrationHosts();
        setupNotificationBadgeWatcher();
        setupUnityLauncherProgressWatcher();
        setupBrowserDownloadWatcher();
        setupTrashWatcher();
        setupApplicationsWatcher();
        setupIconThemeWatcher();
    };

    if (auto *quickWin = qobject_cast<QQuickWindow *>(m_mainWindow); quickWin && quickWin->isVisible()) {
        QObject::connect(
            quickWin, &QQuickWindow::frameSwapped, this,
            [this, startWatchers]() { QTimer::singleShot(0, this, startWatchers); }, Qt::SingleShotConnection);
        QTimer::singleShot(250, this, startWatchers);
    } else {
        QTimer::singleShot(0, this, startWatchers);
    }
}

TaskBackend::~TaskBackend()
{
    if (m_knownAppsFuture.isRunning()) {
        m_knownAppsFuture.waitForFinished();
    }
    shutdownSnapshotWorker();
}

bool TaskBackend::isPlasmaWaylandNativeActive() const
{
    return !DockHyprlandHelper::isHyprlandActive() && m_waylandManager != nullptr && m_waylandManager->isAvailable();
}

bool TaskBackend::windowManagementAvailable() const
{
    return DockHyprlandHelper::isHyprlandActive() || isPlasmaWaylandNativeActive() ||
           DockWindowManagement::fullForeignWindowCtlAvailable();
}

bool TaskBackend::screencastAvailable() const
{
    return isPlasmaWaylandNativeActive() && m_waylandManager != nullptr && m_waylandManager->isScreencastAvailable();
}

bool TaskBackend::windowThumbnailsAvailable() const
{
    return screencastAvailable() || (DockHyprlandHelper::isHyprlandActive() && DockHyprlandCapture::isSupported());
}

bool TaskBackend::systemPrefersDark() const
{
    if (const QStyleHints *hints = QGuiApplication::styleHints()) {
        return hints->colorScheme() != Qt::ColorScheme::Light;
    }
    return true;
}

QVariantList TaskBackend::availableScreens() const
{
    QVariantList out;
    const QList<QScreen *> screens = QGuiApplication::screens();
    QScreen *primary = QGuiApplication::primaryScreen();
    out.reserve(screens.size());
    for (QScreen *sc : screens) {
        if (!sc) {
            continue;
        }
        const QRect geom = sc->geometry();
        QVariantMap entry;
        entry.insert(QStringLiteral("name"), sc->name());
        entry.insert(QStringLiteral("model"), sc->model());
        entry.insert(QStringLiteral("manufacturer"), sc->manufacturer());
        entry.insert(QStringLiteral("width"), geom.width());
        entry.insert(QStringLiteral("height"), geom.height());
        entry.insert(QStringLiteral("primary"), sc == primary);
        out.append(entry);
    }
    return out;
}

bool TaskBackend::filterByCurrentDesktop() const
{
    return m_filterByCurrentDesktop;
}

void TaskBackend::setFilterByCurrentDesktop(bool enabled)
{
    if (m_filterByCurrentDesktop == enabled) {
        return;
    }
    m_filterByCurrentDesktop = enabled;
    if (m_waylandManager) {
        m_waylandManager->setFilterByCurrentDesktop(enabled);
    }
    emit filterByCurrentDesktopChanged();
    emitWindowsUpdatedCoalesced();
}

QString TaskBackend::detectDistroLogoIcon() const
{
    // Preserva o logo personalizado do utilizador se presente localmente.
    const QString customUserLogo = QDir::homePath() + QStringLiteral("/.local/share/icons/arch-logo.svg");
    if (QFileInfo::exists(customUserLogo)) {
        return customUserLogo;
    }

    QString osReleaseLogo;
    const QStringList osReleasePaths = {QStringLiteral("/etc/os-release"), QStringLiteral("/usr/lib/os-release")};
    for (const QString &osPath : osReleasePaths) {
        QFile file(osPath);
        if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
            continue;
        }
        QTextStream in(&file);
        while (!in.atEnd()) {
            const QString line = in.readLine().trimmed();
            if (line.startsWith(QLatin1String("LOGO="))) {
                QString val = line.mid(5).trimmed();
                if (val.size() >= 2 && ((val.startsWith(QLatin1Char('"')) && val.endsWith(QLatin1Char('"'))) ||
                                        (val.startsWith(QLatin1Char('\'')) && val.endsWith(QLatin1Char('\''))))) {
                    val = val.mid(1, val.size() - 2);
                }
                if (!val.isEmpty()) {
                    osReleaseLogo = val;
                    break;
                }
            }
        }
        if (!osReleaseLogo.isEmpty()) {
            break;
        }
    }

    QStringList candidates;
    if (!osReleaseLogo.isEmpty()) {
        candidates << osReleaseLogo;
    }
    candidates << QStringLiteral("cachyos") << QStringLiteral("distributor-logo-cachyos")
               << QStringLiteral("org.cachyos.hello") << QStringLiteral("archlinux-logo")
               << QStringLiteral("distributor-logo-archlinux") << QStringLiteral("start-here-kde")
               << QStringLiteral("start-here-kde-plasma") << QStringLiteral("distributor-logo")
               << QStringLiteral("kde");

    for (const QString &cand : std::as_const(candidates)) {
        if (cand.isEmpty()) {
            continue;
        }
        if (QFileInfo::exists(cand) || QIcon::hasThemeIcon(cand)) {
            return cand;
        }
    }

    return osReleaseLogo.isEmpty() ? QStringLiteral("start-here-kde") : osReleaseLogo;
}

void TaskBackend::setMainWindow(QWindow *win)
{
    if (m_mainWindow == win) {
        return;
    }
    if (m_mainWindow) {
        m_mainWindow->removeEventFilter(this);
    }
    m_mainWindow = win;
    if (win) {
        win->installEventFilter(this);
        connect(win, &QWindow::widthChanged, this, [this] { m_hasLastBlur = false; });
        connect(win, &QWindow::heightChanged, this, [this] { m_hasLastBlur = false; });
    }
}

QString TaskBackend::dockAppsSnapshotPath()
{
    return DockConfigManager::dockAppsSnapshotPath();
}

QString TaskBackend::dockAppsSnapshotBackupPath()
{
    return DockConfigManager::dockAppsSnapshotBackupPath();
}

bool TaskBackend::saveDockAppsSnapshot(const QString &dockAppsJson) const
{
    return DockConfigManager::saveDockAppsSnapshot(dockAppsJson);
}

QString TaskBackend::loadDockAppsSnapshot() const
{
    return DockConfigManager::loadDockAppsSnapshot();
}

QString TaskBackend::appDataPathForFile(const QString &relativeName)
{
    return DockConfigManager::appDataPathForFile(relativeName);
}

bool TaskBackend::debugCategoryEnabled(const QString &category) const
{
    if (!m_debugLogsEnabled) {
        return false;
    }
    const QStringList cats = debugCategoriesFromEnv();
    if (cats.isEmpty()) {
        return true;
    }
    return cats.contains(category.trimmed().toLower());
}

bool TaskBackend::writeUserJsonFile(const QString &relativeName, const QString &jsonText) const
{
    return DockConfigManager::writeUserJsonFile(relativeName, jsonText);
}

QString TaskBackend::readUserJsonFile(const QString &relativeName) const
{
    return DockConfigManager::readUserJsonFile(relativeName);
}

void TaskBackend::debugLog(const QString &category, const QString &message) const
{
    const QString cat = category.trimmed().toLower();
    if (!debugCategoryEnabled(cat)) {
        return;
    }
    qInfo() << "AgildoDock[debug][" + cat + "]:" << message;
}

bool TaskBackend::shouldHideFromDock(const QString &cmd, const QString &name) const
{
    const QString c = cmd.toLower();
    const QString n = name.toLower();
    // CORREÇÃO: Impede a doca de aparecer nela mesma
    return c.contains(QStringLiteral("agildomonitor")) || n.contains(QStringLiteral("agildo monitor")) ||
           c.contains(QStringLiteral("agildodock")) || n.contains(QStringLiteral("agildo dock"));
}

void TaskBackend::setWindowOverviewOnRefocus(bool enabled)
{
    if (m_windowOverviewOnRefocus == enabled) {
        return;
    }
    m_windowOverviewOnRefocus = enabled;
    emit windowOverviewOnRefocusChanged();
}

void TaskBackend::setAutoCaptureMinimizedThumbnails(bool enabled)
{
    if (m_autoCaptureMinimizedThumbnails == enabled) {
        return;
    }
    m_autoCaptureMinimizedThumbnails = enabled;
    emit autoCaptureMinimizedThumbnailsChanged();
}

void TaskBackend::trimMemory() const
{
#if defined(__GLIBC__)
    ::malloc_trim(0);
#endif
}

QVariantMap TaskBackend::exportFullBackup(const QString &filePathOrUrl) const
{
    return DockConfigManager::exportFullBackup(filePathOrUrl);
}

QVariantMap TaskBackend::importFullBackup(const QString &filePathOrUrl) const
{
    return DockConfigManager::importFullBackup(filePathOrUrl);
}

QVariantMap TaskBackend::appLaunchCounts() const
{
    if (!m_launchCountsLoaded) {
        m_launchCountsLoaded = true;
        const QString raw = DockConfigManager::readUserJsonFile(QStringLiteral("app_launch_counts.json"));
        if (!raw.isEmpty()) {
            const QJsonDocument doc = QJsonDocument::fromJson(raw.toUtf8());
            if (doc.isObject()) {
                const QJsonObject obj = doc.object();
                for (auto it = obj.constBegin(); it != obj.constEnd(); ++it) {
                    const int cnt = it.value().toInt(0);
                    if (cnt > 0) {
                        m_appLaunchCounts.insert(it.key(), cnt);
                    }
                }
            }
        }
    }
    QVariantMap out;
    for (auto it = m_appLaunchCounts.constBegin(); it != m_appLaunchCounts.constEnd(); ++it) {
        out.insert(it.key(), it.value());
    }
    return out;
}

void TaskBackend::recordAppLaunch(const QString &command)
{
    const QString key = command.trimmed();
    if (key.isEmpty() || key.startsWith(QLatin1String("dolphin trash:/"), Qt::CaseInsensitive)) {
        return;
    }
    if (!m_launchCountsLoaded) {
        (void)appLaunchCounts();
    }
    m_appLaunchCounts.insert(key, m_appLaunchCounts.value(key, 0) + 1);
    QJsonObject obj;
    for (auto it = m_appLaunchCounts.constBegin(); it != m_appLaunchCounts.constEnd(); ++it) {
        obj.insert(it.key(), it.value());
    }
    DockConfigManager::writeUserJsonFile(QStringLiteral("app_launch_counts.json"),
                                         QString::fromUtf8(QJsonDocument(obj).toJson(QJsonDocument::Compact)));
}

void TaskBackend::copyTextToClipboard(const QString &text) const
{
    if (text.isEmpty()) {
        return;
    }
    if (QClipboard *cb = QGuiApplication::clipboard()) {
        cb->setText(text);
    }
}

void TaskBackend::openContainingFolder(const QString &pathOrUrl) const
{
    QString local = pathOrUrl.trimmed();
    if (local.startsWith(QLatin1String("file://"), Qt::CaseInsensitive)) {
        local = QUrl(local).toLocalFile();
    }
    if (local.isEmpty()) {
        return;
    }
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.remove(QStringLiteral("QT_WAYLAND_SHELL_INTEGRATION"));
    if (!QStandardPaths::findExecutable(QStringLiteral("dolphin")).isEmpty()) {
        DockAppLauncher::startDetachedInAppScope(QStringLiteral("dolphin"), {QStringLiteral("--select"), local},
                                                 QString(), env, QStringLiteral("dolphin"));
        return;
    }
    const QString parentDir = QFileInfo(local).absolutePath();
    if (!parentDir.isEmpty()) {
        DockAppLauncher::startDetachedInAppScope(QStringLiteral("xdg-open"), {parentDir}, QString(), env,
                                                 QStringLiteral("xdg-open"));
    }
}

QString TaskBackend::readConfiguredIconTheme() const
{
    const QString configRoot = QStandardPaths::writableLocation(QStandardPaths::ConfigLocation);
    const bool preferQt6ct =
        QString::fromLocal8Bit(qgetenv("QT_QPA_PLATFORMTHEME")).contains(QLatin1String("qt6ct"), Qt::CaseInsensitive);

    auto readQt6ct = [&configRoot]() -> QString {
        if (configRoot.isEmpty()) {
            return {};
        }
        const QString qt6ctPath = QDir(configRoot).filePath(QStringLiteral("qt6ct/qt6ct.conf"));
        if (!QFileInfo::exists(qt6ctPath)) {
            return {};
        }
        QSettings qt6ct(qt6ctPath, QSettings::IniFormat);
        return qt6ct.value(QStringLiteral("Appearance/icon_theme")).toString().trimmed();
    };

    auto readKdeGlobals = []() -> QString {
        auto kdeGlobals = KSharedConfig::openConfig(QStringLiteral("kdeglobals"));
        if (!kdeGlobals) {
            return {};
        }
        kdeGlobals->reparseConfiguration();
        return kdeGlobals->group(QStringLiteral("Icons")).readEntry(QStringLiteral("Theme"), QString()).trimmed();
    };

    if (preferQt6ct) {
        if (const QString t = readQt6ct(); !t.isEmpty()) {
            return t;
        }
    }
    if (const QString t = readKdeGlobals(); !t.isEmpty()) {
        return t;
    }
    if (!preferQt6ct) {
        if (const QString t = readQt6ct(); !t.isEmpty()) {
            return t;
        }
    }

    const QString current = QIcon::themeName().trimmed();
    return current.isEmpty() ? QStringLiteral("breeze-dark") : current;
}

void TaskBackend::setupIconThemeWatcher()
{
    m_lastAppliedIconTheme = readConfiguredIconTheme();
    if (!m_lastAppliedIconTheme.isEmpty() && QIcon::themeName() != m_lastAppliedIconTheme) {
        QIcon::setThemeName(m_lastAppliedIconTheme);
    }
    if (QIcon::fallbackThemeName().isEmpty()) {
        QIcon::setFallbackThemeName(QStringLiteral("breeze-dark"));
    }

    m_iconThemeRefreshTimer = new QTimer(this);
    m_iconThemeRefreshTimer->setSingleShot(true);
    m_iconThemeRefreshTimer->setInterval(100);
    connect(m_iconThemeRefreshTimer, &QTimer::timeout, this, &TaskBackend::refreshSystemIconTheme);

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (bus.isConnected()) {
        bus.connect(QString(), QStringLiteral("/KIconLoader"), QStringLiteral("org.kde.KIconLoader"),
                    QStringLiteral("iconChanged"), this, SLOT(onKdeIconThemeChanged(int)));
        bus.connect(QString(), QStringLiteral("/KGlobalSettings"), QStringLiteral("org.kde.KGlobalSettings"),
                    QStringLiteral("notifyChange"), this, SLOT(onKdeGlobalSettingsChanged(int, int)));
    }

    if (qGuiApp) {
        qGuiApp->installEventFilter(this);
    }

    m_iconThemeWatcher = new QFileSystemWatcher(this);
    const QString configRoot = QStandardPaths::writableLocation(QStandardPaths::ConfigLocation);
    if (!configRoot.isEmpty()) {
        const QDir configDir(configRoot);
        if (configDir.exists()) {
            m_iconThemeWatcher->addPath(configDir.absolutePath());
        }
        const QString kdeGlobalsPath = configDir.filePath(QStringLiteral("kdeglobals"));
        if (QFileInfo::exists(kdeGlobalsPath)) {
            m_iconThemeWatcher->addPath(kdeGlobalsPath);
        }
        const QString qt6ctDir = configDir.filePath(QStringLiteral("qt6ct"));
        if (QFileInfo::exists(qt6ctDir)) {
            m_iconThemeWatcher->addPath(qt6ctDir);
        }
        const QString qt6ctConf = configDir.filePath(QStringLiteral("qt6ct/qt6ct.conf"));
        if (QFileInfo::exists(qt6ctConf)) {
            m_iconThemeWatcher->addPath(qt6ctConf);
        }

        auto rearmConfigFiles = [this, kdeGlobalsPath, qt6ctConf]() {
            if (!m_iconThemeWatcher) {
                return;
            }
            const QStringList watched = m_iconThemeWatcher->files();
            if (QFileInfo::exists(kdeGlobalsPath) && !watched.contains(kdeGlobalsPath)) {
                m_iconThemeWatcher->addPath(kdeGlobalsPath);
            }
            if (QFileInfo::exists(qt6ctConf) && !watched.contains(qt6ctConf)) {
                m_iconThemeWatcher->addPath(qt6ctConf);
            }
        };

        connect(m_iconThemeWatcher, &QFileSystemWatcher::fileChanged, this, [this](const QString &path) {
            if (m_iconThemeWatcher && QFileInfo::exists(path) && !m_iconThemeWatcher->files().contains(path)) {
                m_iconThemeWatcher->addPath(path);
            }
            scheduleIconThemeRefresh(false);
        });
        connect(m_iconThemeWatcher, &QFileSystemWatcher::directoryChanged, this,
                [this, rearmConfigFiles](const QString &) {
                    rearmConfigFiles();
                    scheduleIconThemeRefresh(false);
                });
    }
}

bool TaskBackend::eventFilter(QObject *watched, QEvent *event)
{
    if (watched == qGuiApp && event && event->type() == QEvent::ThemeChange) {
        scheduleIconThemeRefresh(true);
    } else if (watched == m_mainWindow && event) {
        if (event->type() == QEvent::Leave) {
            Q_EMIT mainWindowPointerLeft();
        } else if (event->type() == QEvent::Hide) {
            // Ao ocultar a janela principal, a wl_surface pode ser recriada no próximo show():
            // invalida caches de blur e input_region para forçar reaplicação no Wayland.
            m_hasLastBlur = false;
            m_hasPointerMask = false;
            m_lastPointerMaskUsesRect = false;
            m_lastPointerMaskRect = QRect();
        }
    }
    return QObject::eventFilter(watched, event);
}

void TaskBackend::onKdeIconThemeChanged(int)
{
    scheduleIconThemeRefresh(true);
}

void TaskBackend::onKdeGlobalSettingsChanged(int type, int)
{
    // KGlobalSettings::IconChanged == 4
    if (type == 4) {
        scheduleIconThemeRefresh(true);
    }
}

void TaskBackend::scheduleIconThemeRefresh(bool force)
{
    if (force) {
        m_iconThemeRefreshForced = true;
    }
    if (m_iconThemeRefreshTimer) {
        m_iconThemeRefreshTimer->start();
    }
}

void TaskBackend::refreshSystemIconTheme()
{
    const bool forced = std::exchange(m_iconThemeRefreshForced, false);
    const QString configuredTheme = readConfiguredIconTheme();
    const bool themeChanged = !configuredTheme.isEmpty() && configuredTheme != m_lastAppliedIconTheme;
    if (!forced && !themeChanged) {
        return;
    }

    if (!configuredTheme.isEmpty()) {
        m_lastAppliedIconTheme = configuredTheme;
        if (QIcon::themeName() != configuredTheme) {
            QIcon::setThemeName(configuredTheme);
        }
    }
    QPixmapCache::clear();
    DockIconProvider::clearCache();
    ++m_iconThemeRevision;
    emit iconThemeRevisionChanged();
}
