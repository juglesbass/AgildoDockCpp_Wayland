#include "taskbackend.h"
#include "dock_browser_utils.h"
#include "dock_window_management.h"
#include "dock_browser_integration.h"
#include "kwin_dbus_helper.h"
#include "plasma_wayland_manager.h"
#include "dock_config_manager.h"
#include "dock_app_launcher.h"
#include "dock_process_scanner.h"
#include "dock_hyprland_helper.h"

#include <QClipboard>
#include <QDateTime>
#include <QDirIterator>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QIcon>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaObject>
#include <QSaveFile>
#include <QStandardPaths>
#include <QStyleHints>
#include <QPainterPath>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QRegion>
#include <QStringList>
#include <QTextStream>
#include <QTimer>
#include <QPointer>
#include <QDesktopServices>
#include <QMimeDatabase>
#include <QMimeType>
#include <QUrl>
#include <QXmlStreamReader>
#include <QtConcurrent/QtConcurrentRun>
#include <QMutex>
#include <QMutexLocker>
#include <utility>

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QSharedPointer>
#include <QQuickWindow>
#include <QScreen>
#include <wayland-client.h>
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
#include <QtGui/qpa/qplatformwindow_p.h>
#endif

#include <LayerShellQt/Window>
#include <KWindowEffects>
#include <KPipeWire/PipeWireSourceStream>

#include <QElapsedTimer>

#include <fcntl.h>
#include <unistd.h>

#include <dirent.h>
#if defined(__GLIBC__)
#include <malloc.h>
#endif

namespace {
    /// Intervalo do timer: escaneamento /proc é pesado em máquinas com muitos processos.
    constexpr int kSystemPollIntervalMs = 1400;
    /// No Plasma Wayland nativo (event-driven), /proc serve apenas como rede de segurança leve.
    constexpr int kSystemPollIntervalNativeMs = 5000;
    constexpr int kWindowsUpdatedCoalesceMs = 45;
    constexpr int kWindowCountCacheTtlMs = 2500;
    /// Rede de segurança assíncrona leve para badges SNI (mudanças imediatas vêm por sinal do StatusNotifierWatcher).
    constexpr int kSniBadgePollMs = 30000;

    struct WindowCountCacheEntry {
        int count = 0;
        qint64 timestampMs = 0;
    };
    static QHash<QString, WindowCountCacheEntry> s_windowCountCache;
    static QMutex s_windowCountCacheMutex;

    static bool isLactCommand(const QString &cmd)
    {
        const QString c = cmd.trimmed().toLower();
        const QString exec = c.split(QLatin1Char(' ')).constFirst().section(QLatin1Char('/'), -1);
        return exec == QLatin1String("lact");
    }

    static bool debugEnabledFromEnv()
    {
        const QByteArray v = qgetenv("AGILDO_DOCK_DEBUG").trimmed();
        if (v.isEmpty()) {
            return false;
        }
        return v != "0" && v.toLower() != "false" && v.toLower() != "off";
    }

    /// Nome do executável (ex.: "/usr/bin/chromium" → "chromium").
    static QString execBasename(const QString &cmd)
    {
        QString token = cmd.trimmed().toLower();
        if (token.isEmpty()) {
            return token;
        }
        token = token.split(QLatin1Char(' ')).first();
        const int slash = token.lastIndexOf(QLatin1Char('/'));
        if (slash >= 0) {
            token = token.mid(slash + 1);
        }
        token.remove(QLatin1Char('"')).remove(QLatin1Char('\''));
        return token;
    }

    static bool pinnedContainsCommand(const QSet<QString> &pinnedCmds, const QString &matchCmd)
    {
        if (pinnedCmds.contains(matchCmd)) {
            return true;
        }
        const QString matchExec = execBasename(matchCmd);
        if (matchExec.isEmpty()) {
            return false;
        }
        for (const QString &pinned : pinnedCmds) {
            if (execBasename(pinned) == matchExec) {
                return true;
            }
        }
        return false;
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

    // Atalhos de sistema que usam Dolphin com localização específica.



    static bool titleLooksLikeDownloads(QStringView titleLower)
    {
        const QString t = titleLower.toString();
        return t.contains(QStringLiteral("download"))   // EN / PT / DE
            || t.contains(QStringLiteral("transfer"))   // PT "Transferências"
            || t.contains(QStringLiteral("télécharg"))  // FR "Téléchargements"
            || t.contains(QStringLiteral("descargas"))  // ES
            || t.contains(QStringLiteral("scaricati"))  // IT
            || t.contains(QStringLiteral("scarica"))    // IT alternativo
            || t.contains(QStringLiteral("herunterlad")); // DE "Herunterladen"
    }

    static bool titleLooksLikeTrash(QStringView titleLower)
    {
        const QString t = titleLower.toString();
        return t.contains(QStringLiteral("trash"))      // EN
            || t.contains(QStringLiteral("lixeira"))    // PT-BR
            || t.contains(QStringLiteral("reciclagem")) // PT-PT
            || t.contains(QStringLiteral("papierkorb")) // DE
            || t.contains(QStringLiteral("corbeille"))  // FR
            || t.contains(QStringLiteral("papelera"))   // ES
            || t.contains(QStringLiteral("cestino"));   // IT
    }

    static bool activeDolphinMatchesScopedTarget(const QString &commandLower,
                                                 QStringView activeClassLower,
                                                 QStringView activeTitleLower)
    {
        const QString cls = activeClassLower.toString();
        if (!cls.contains(QStringLiteral("dolphin"))) {
            return false;
        }
        if (commandLower.contains(QStringLiteral("trash:/"))) {
            return titleLooksLikeTrash(activeTitleLower);
        }
        return titleLooksLikeDownloads(activeTitleLower);
    }
} // namespace

bool TaskBackend::isDolphinScopedCommand(const QString &commandLower)
{
    if (!commandLower.startsWith(QStringLiteral("dolphin"))) {
        return false;
    }
    return commandLower.contains(QStringLiteral("trash:/"))
        || commandLower.contains(QStringLiteral("~/downloads"))
        || commandLower.contains(QStringLiteral("/downloads"));
}

QString TaskBackend::readProcCmdlineFile(const QString &path)
{
    return DockProcessScanner::readProcCmdlineFile(path);
}

TaskBackend::TaskBackend(QObject *parent)
: QObject(parent)
{
    m_debugLogsEnabled = debugEnabledFromEnv();
    const bool isHypr = DockHyprlandHelper::isHyprlandActive();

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
        qWarning() << "AgildoDock: sem integração nativa de janelas (Plasma Wayland, Hyprland ou X11) disponível nesta sessão.";
    }
    if (m_debugLogsEnabled) {
        qInfo() << "AgildoDock[debug]: logs de debug ativos (AGILDO_DOCK_DEBUG)";
    }

    loadKnownApps();
    ensurePlasmaBrowserIntegrationHosts();

    setupNotificationBadgeWatcher();
    setupUnityLauncherProgressWatcher();
    setupBrowserDownloadWatcher();
    setupTrashWatcher();
    setupApplicationsWatcher();

    if (QStyleHints *hints = QGuiApplication::styleHints()) {
        connect(hints, &QStyleHints::colorSchemeChanged, this, [this](Qt::ColorScheme) {
            emit systemPrefersDarkChanged();
        });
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
        connect(m_waylandManager, &PlasmaWaylandManager::windowsChanged,
                this, &TaskBackend::syncFromPlasmaWayland);
        auto *unmapProcTimer = new QTimer(this);
        unmapProcTimer->setSingleShot(true);
        unmapProcTimer->setInterval(180);
        connect(unmapProcTimer, &QTimer::timeout, this, &TaskBackend::updateSystemState);
        connect(m_waylandManager, &PlasmaWaylandManager::windowUnmapped,
                unmapProcTimer, qOverload<>(&QTimer::start));
        connect(m_waylandManager, &PlasmaWaylandManager::windowRemoved,
                this, [this](const QString &uuid) {
                    cancelPendingSnapshot(uuid);
                    evictWindowThumbnail(uuid);
                });
        connect(m_waylandManager, &PlasmaWaylandManager::windowStreamReady,
                this, [this](const QString &uuid, quint32 nodeId, quint64 objectSerial) {
                    if (m_pendingSnapshotUuids.contains(uuid)) {
                        startPendingSnapshotStream(uuid, nodeId, objectSerial);
                    }
                    emit windowStreamReady(uuid, nodeId, objectSerial);
                });
        connect(m_waylandManager, &PlasmaWaylandManager::windowStreamClosed,
                this, [this](const QString &uuid) {
                    cancelPendingSnapshot(uuid);
                    emit windowStreamClosed(uuid);
                });
        syncFromPlasmaWayland();
    }

    auto *timer = new QTimer(this);
    connect(timer, &QTimer::timeout, this, &TaskBackend::updateSystemState);
    timer->start(isPlasmaWaylandNativeActive() ? kSystemPollIntervalNativeMs : kSystemPollIntervalMs);
    QTimer::singleShot(250, this, &TaskBackend::updateSystemState);
}

bool TaskBackend::isPlasmaWaylandNativeActive() const
{
    return !DockHyprlandHelper::isHyprlandActive()
        && m_waylandManager != nullptr
        && m_waylandManager->isAvailable();
}

bool TaskBackend::windowManagementAvailable() const
{
    return DockHyprlandHelper::isHyprlandActive()
        || isPlasmaWaylandNativeActive()
        || DockWindowManagement::fullForeignWindowCtlAvailable();
}

bool TaskBackend::screencastAvailable() const
{
    return isPlasmaWaylandNativeActive()
        && m_waylandManager != nullptr
        && m_waylandManager->isScreencastAvailable();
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
    const QStringList osReleasePaths = {
        QStringLiteral("/etc/os-release"),
        QStringLiteral("/usr/lib/os-release")
    };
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
                if (val.size() >= 2 && ((val.startsWith(QLatin1Char('"')) && val.endsWith(QLatin1Char('"')))
                                        || (val.startsWith(QLatin1Char('\'')) && val.endsWith(QLatin1Char('\''))))) {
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
    candidates << QStringLiteral("cachyos")
               << QStringLiteral("distributor-logo-cachyos")
               << QStringLiteral("archlinux-logo")
               << QStringLiteral("distributor-logo-archlinux")
               << QStringLiteral("start-here-kde")
               << QStringLiteral("start-here-kde-plasma")
               << QStringLiteral("distributor-logo")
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

QVariantList TaskBackend::defaultFirstRunApps() const
{
    QVariantList result;
    QSet<QString> chosenCmds;

    auto findFirstMatch = [this, &chosenCmds](const QStringList &keys) -> QVariantMap {
        for (const QString &rawKey : keys) {
            const QString key = rawKey.toLower();
            QString cmd = m_desktopEntryToCmd.value(key);
            if (cmd.isEmpty()) {
                cmd = m_desktopBasenameToCmd.value(key + QStringLiteral(".desktop"));
            }
            if (cmd.isEmpty()) {
                cmd = m_execBasenameToCmd.value(key);
            }
            if (!cmd.isEmpty() && !chosenCmds.contains(cmd) && knownApps.contains(cmd)) {
                const QVariantMap app = knownApps.value(cmd);
                if (!app.isEmpty()) {
                    chosenCmds.insert(cmd);
                    QVariantMap item;
                    item.insert(QStringLiteral("name"), app.value(QStringLiteral("name")).toString());
                    item.insert(QStringLiteral("icon"), app.value(QStringLiteral("icon")).toString());
                    item.insert(QStringLiteral("cmd"), cmd);
                    return item;
                }
            }
        }
        return {};
    };

    const QList<QStringList> categories = {
        {QStringLiteral("org.kde.dolphin"), QStringLiteral("dolphin"), QStringLiteral("org.gnome.nautilus"), QStringLiteral("thunar"), QStringLiteral("pcmanfm-qt")},
        {QStringLiteral("cachy-browser"), QStringLiteral("zen-browser"), QStringLiteral("zen"), QStringLiteral("firefox"), QStringLiteral("org.mozilla.firefox"), QStringLiteral("chromium"), QStringLiteral("google-chrome"), QStringLiteral("brave-browser"), QStringLiteral("vivaldi-stable"), QStringLiteral("librewolf")},
        {QStringLiteral("org.kde.konsole"), QStringLiteral("konsole"), QStringLiteral("alacritty"), QStringLiteral("kitty"), QStringLiteral("com.mitchellh.ghostty"), QStringLiteral("ghostty"), QStringLiteral("wezterm"), QStringLiteral("foot")},
        {QStringLiteral("org.kde.discover"), QStringLiteral("plasma-discover"), QStringLiteral("octopi"), QStringLiteral("pamac-manager"), QStringLiteral("cachyos-packageinstaller")},
        {QStringLiteral("systemsettings"), QStringLiteral("kdesystemsettings")}
    };

    for (const QStringList &candidates : categories) {
        const QVariantMap found = findFirstMatch(candidates);
        if (!found.isEmpty()) {
            result.append(found);
        }
    }

    if (result.isEmpty()) {
        QVariantMap files;
        files.insert(QStringLiteral("name"), QStringLiteral("Ficheiros"));
        files.insert(QStringLiteral("icon"), QStringLiteral("system-file-manager"));
        files.insert(QStringLiteral("cmd"), QStringLiteral("dolphin"));
        result.append(files);

        QVariantMap term;
        term.insert(QStringLiteral("name"), QStringLiteral("Terminal"));
        term.insert(QStringLiteral("icon"), QStringLiteral("utilities-terminal"));
        term.insert(QStringLiteral("cmd"), QStringLiteral("konsole"));
        result.append(term);
    }

    return result;
}

static QString normalizeLocalDropPath(const QString &urlOrPath)
{
    QString path = urlOrPath.trimmed();
    if (path.startsWith(QLatin1Char('"')) && path.endsWith(QLatin1Char('"')) && path.size() >= 2) {
        path = path.mid(1, path.size() - 2).trimmed();
    } else if (path.startsWith(QLatin1Char('\'')) && path.endsWith(QLatin1Char('\'')) && path.size() >= 2) {
        path = path.mid(1, path.size() - 2).trimmed();
    }
    if (path.startsWith(QLatin1String("file://"), Qt::CaseInsensitive)) {
        path = QUrl(path).toLocalFile();
    }
    if (path.startsWith(QLatin1Char('~'))) {
        path.replace(0, 1, QDir::homePath());
    }
    return path;
}

bool TaskBackend::isLocalDirectory(const QString &urlOrPath) const
{
    const QString path = normalizeLocalDropPath(urlOrPath);
    if (path.isEmpty()) {
        return false;
    }
    const QFileInfo fi(path);
    return fi.exists() && fi.isDir();
}

QVariantMap TaskBackend::parseFolderDropInfo(const QString &urlOrPath) const
{
    const QString path = normalizeLocalDropPath(urlOrPath);
    if (path.isEmpty()) {
        return {};
    }
    const QFileInfo fi(path);
    if (!fi.exists() || !fi.isDir()) {
        return {};
    }

    const QString canonical = fi.canonicalFilePath().isEmpty() ? fi.absoluteFilePath() : fi.canonicalFilePath();
    const QString homePath = QDir::homePath();

    QString label = fi.fileName();
    if (canonical == homePath) {
        label = QStringLiteral("Pasta pessoal");
    } else if (label.isEmpty()) {
        label = canonical;
    }

    QString iconName = QStringLiteral("folder");
    if (canonical == homePath) {
        iconName = QStringLiteral("user-home");
    } else if (canonical == QStandardPaths::writableLocation(QStandardPaths::DownloadLocation)) {
        iconName = QStringLiteral("folder-downloads");
    } else if (canonical == QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation)) {
        iconName = QStringLiteral("folder-documents");
    } else if (canonical == QStandardPaths::writableLocation(QStandardPaths::PicturesLocation)) {
        iconName = QStringLiteral("folder-pictures");
    } else if (canonical == QStandardPaths::writableLocation(QStandardPaths::MusicLocation)) {
        iconName = QStringLiteral("folder-music");
    } else if (canonical == QStandardPaths::writableLocation(QStandardPaths::MoviesLocation)) {
        iconName = QStringLiteral("folder-videos");
    } else if (canonical == QStandardPaths::writableLocation(QStandardPaths::DesktopLocation)) {
        iconName = QStringLiteral("user-desktop");
    }

    QString escapedPath = canonical;
    escapedPath.replace(QLatin1Char('"'), QStringLiteral("\\\""));

    QVariantMap out;
    out.insert(QStringLiteral("name"), label);
    out.insert(QStringLiteral("icon"), iconName);
    out.insert(QStringLiteral("folderPath"), canonical);
    out.insert(QStringLiteral("cmd"), QStringLiteral("dolphin \"%1\"").arg(escapedPath));
    out.insert(QStringLiteral("isFolderStack"), true);
    return out;
}

void TaskBackend::setMainWindow(QWindow *win)
{
    m_mainWindow = win;
    if (win) {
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

/*!
 * O compositor avisou que as janelas mudaram (ver DockHyprlandEventListener).
 *
 * A releitura de `hyprctl clients -j` e' bloqueante, por isso corre numa
 * thread secundaria: quando o QML perguntar se a app esta' aberta ou em foco,
 * encontra a cache ja' quente em vez de pagar o processo na thread da GUI.
 */
void TaskBackend::notifyExternalWindowsChanged()
{
    // Rajadas sao normais (abrir uma app dispara openwindow + activewindow +
    // movewindow). Uma releitura de cada vez basta: as seguintes encontrariam
    // o mesmo estado.
    if (m_externalWindowRefreshRunning) {
        return;
    }
    m_externalWindowRefreshRunning = true;

    QPointer<TaskBackend> guard = this;
    (void)QtConcurrent::run([guard]() {
        DockHyprlandHelper::refreshClientsCache();
        TaskBackend *self = guard.data();
        if (!self) {
            return;
        }
        QMetaObject::invokeMethod(self, [guard]() {
            TaskBackend *alvo = guard.data();
            if (!alvo) {
                return;
            }
            alvo->m_externalWindowRefreshRunning = false;
            alvo->pollActiveForegroundHints();
            alvo->emitWindowsUpdatedCoalesced();
        });
    });
}

void TaskBackend::emitWindowsUpdatedCoalesced()
{
    if (m_windowsUpdatedPending) {
        return;
    }
    m_windowsUpdatedPending = true;
    QTimer::singleShot(kWindowsUpdatedCoalesceMs, this, [this]() {
        m_windowsUpdatedPending = false;
        emit windowsUpdated();
    });
}

void TaskBackend::applyLayerShellKeyboardMode(int keyboardMode)
{
    if (!m_mainWindow) {
        return;
    }
    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(m_mainWindow);
    if (!layerWindow) {
        return;
    }
    int clamped = qBound(0, keyboardMode, 2);
    layerWindow->setKeyboardInteractivity(static_cast<LayerShellQt::Window::KeyboardInteractivity>(clamped));
    m_mainWindow->requestUpdate();
}

void TaskBackend::setLayerShellActivateOnShow(bool activate)
{
    if (!m_mainWindow) {
        return;
    }
    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(m_mainWindow);
    if (!layerWindow) {
        return;
    }
    layerWindow->setActivateOnShow(activate);
    m_mainWindow->requestUpdate();
}

void TaskBackend::applyLayerShellEdge(int edge)
{
    if (!m_mainWindow) {
        return;
    }
    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(m_mainWindow);
    if (!layerWindow) {
        return;
    }
    LayerShellQt::Window::Anchors anchors = LayerShellQt::Window::AnchorBottom;
    switch (edge) {
    case 1: // Top
        anchors = LayerShellQt::Window::AnchorTop;
        break;
    case 2: // Left
        anchors = LayerShellQt::Window::AnchorLeft;
        break;
    case 3: // Right
        anchors = LayerShellQt::Window::AnchorRight;
        break;
    case 0: // Bottom
    default:
        anchors = LayerShellQt::Window::AnchorBottom;
        break;
    }
    if (layerWindow->anchors() == anchors) {
        return;
    }

    // No KWin Wayland, mudar a âncora de uma zwlr_layer_surface_v1 já mapeada deixa o
    // org_kde_kwin_blur e a geometria de superfície desatualizados (quadrado grande de blur).
    // Remapear a janela limpa o blur antigo e garante a nova borda com dimensões corretas.
    const bool wasVisible = m_mainWindow->isVisible();
    clearBlurRegion();
    m_hasPointerMask = false;
    m_lastPointerMaskUsesRect = false;
    m_lastPointerMaskExcludeTop = -1;
    m_lastPointerMaskRect = QRect();
    m_lastPointerMaskAnchors = -1;
    if (wasVisible) {
        m_mainWindow->hide();
    }
    layerWindow->setAnchors(anchors);
    m_hasLastBlur = false;
    if (wasVisible) {
        m_mainWindow->show();
    }
    m_mainWindow->requestUpdate();
}

void TaskBackend::applyLayerShellScreen(const QString &screenName)
{
    const QString desired = screenName.trimmed();
    m_desiredScreenName = desired;

    if (!m_mainWindow) {
        return;
    }
    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(m_mainWindow);
    if (!layerWindow) {
        return;
    }

    if (desired == QLatin1String("__active__")) {
        if (m_appliedScreenName == desired && layerWindow->wantsToBeOnActiveScreen()) {
            return;
        }
        const bool wasVisible = m_mainWindow->isVisible();
        if (wasVisible) {
            m_mainWindow->hide();
        }
        layerWindow->setWantsToBeOnActiveScreen(true);
        m_appliedScreenName = desired;
        m_hasLastBlur = false;
        if (wasVisible) {
            m_mainWindow->show();
        } else {
            m_mainWindow->requestUpdate();
        }
        return;
    }

    QScreen *target = nullptr;
    if (!desired.isEmpty()) {
        const QList<QScreen *> screens = QGuiApplication::screens();
        for (QScreen *sc : screens) {
            if (sc && sc->name() == desired) {
                target = sc;
                break;
            }
        }
    }
    if (!target) {
        target = QGuiApplication::primaryScreen();
    }
    if (!target) {
        return;
    }

    const QString resolvedName = target->name();
    if (!layerWindow->wantsToBeOnActiveScreen()
        && layerWindow->screen() == target
        && m_mainWindow->screen() == target
        && m_appliedScreenName == resolvedName) {
        return;
    }

    const bool wasVisible = m_mainWindow->isVisible();
    if (wasVisible) {
        m_mainWindow->hide();
    }
    layerWindow->setWantsToBeOnActiveScreen(false);
    layerWindow->setScreen(target);
    m_mainWindow->setScreen(target);
    m_appliedScreenName = resolvedName;
    m_hasLastBlur = false;
    if (wasVisible) {
        m_mainWindow->show();
    } else {
        m_mainWindow->requestUpdate();
    }
}

void TaskBackend::initLayerShellPopup(QQuickWindow *win, const QString &scopeName)
{
    if (!win) {
        return;
    }
    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(win);
    if (layerWindow) {
        layerWindow->setScope(scopeName);
        layerWindow->setLayer(LayerShellQt::Window::LayerOverlay);
        layerWindow->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityOnDemand);
        layerWindow->setCloseOnDismissed(true);
        layerWindow->setExclusiveZone(-1);
        layerWindow->setAnchors(LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorBottom) | LayerShellQt::Window::AnchorLeft);
        if (m_mainWindow && m_mainWindow->screen()) {
            layerWindow->setScreen(m_mainWindow->screen());
            if (win->screen() != m_mainWindow->screen()) {
                win->setScreen(m_mainWindow->screen());
            }
        }
    }
}

void TaskBackend::repositionLayerShellPopup(QQuickWindow *win, int edge, int marginX, int marginY)
{
    if (!win) {
        return;
    }
    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(win);
    if (!layerWindow) {
        return;
    }
    if (m_mainWindow && m_mainWindow->screen() && (!win->isVisible() || win->screen() != m_mainWindow->screen())) {
        layerWindow->setScreen(m_mainWindow->screen());
        if (win->screen() != m_mainWindow->screen()) {
            win->setScreen(m_mainWindow->screen());
        }
    }

    LayerShellQt::Window::Anchors anchors = LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorBottom) | LayerShellQt::Window::AnchorLeft;
    QMargins margins(0, 0, 0, 0);

    if (edge == 1) { // Top
        anchors = LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) | LayerShellQt::Window::AnchorLeft;
        margins = QMargins(marginX, marginY, 0, 0);
    } else if (edge == 2) { // Left
        anchors = LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorLeft) | LayerShellQt::Window::AnchorTop;
        margins = QMargins(marginX, marginY, 0, 0);
    } else if (edge == 3) { // Right
        anchors = LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorRight) | LayerShellQt::Window::AnchorTop;
        margins = QMargins(0, marginY, marginX, 0);
    } else { // Bottom
        anchors = LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorBottom) | LayerShellQt::Window::AnchorLeft;
        margins = QMargins(marginX, 0, 0, marginY);
    }
    layerWindow->setAnchors(anchors);
    layerWindow->setMargins(margins);
    win->requestUpdate();
}

void TaskBackend::syncFromPlasmaWayland()
{
    if (!isPlasmaWaylandNativeActive()) {
        return;
    }
    QScreen *targetScreen = (m_mainWindow && m_mainWindow->screen())
        ? m_mainWindow->screen()
        : QGuiApplication::primaryScreen();
    const QRect screenGeom = targetScreen ? targetScreen->geometry() : QRect();

    const PlasmaWindowInfo active = m_waylandManager->activeWindow();
    const bool fullscreen = m_waylandManager->hasFullscreenWindowOnScreen(screenGeom)
        || (!active.uuid.isEmpty() && active.isFullscreen());
    const bool maximized = fullscreen || m_waylandManager->hasMaximizedWindowOnScreen(screenGeom);

    if (fullscreen != m_activeWindowFullscreen) {
        m_activeWindowFullscreen = fullscreen;
        emit activeWindowFullscreenChanged();
    }
    if (maximized != m_activeWindowMaximized) {
        m_activeWindowMaximized = maximized;
        emit activeWindowMaximizedChanged();
    }

    if (!active.uuid.isEmpty()) {
        m_activeAppClass = active.combinedClassLower();
        m_activeAppTitle = active.title.toLower();

        bool covers = maximized || active.isFullscreen() || active.isMaximized();
        if (!covers && active.geometry.isValid() && screenGeom.isValid()) {
            covers = DockWindowManagement::activeWindowProbablyCoversWorkArea(
                active.geometry.size(), screenGeom.size());
        }
        if (covers != m_activeWindowCoversWorkArea) {
            m_activeWindowCoversWorkArea = covers;
            emit activeWindowCoversWorkAreaChanged();
        }
    } else {
        m_activeAppClass.clear();
        m_activeAppTitle.clear();
        const bool covers = maximized;
        if (covers != m_activeWindowCoversWorkArea) {
            m_activeWindowCoversWorkArea = covers;
            emit activeWindowCoversWorkAreaChanged();
        }
    }
    emitWindowsUpdatedCoalesced();
}

void TaskBackend::pollActiveForegroundHints()
{
    if (DockHyprlandHelper::isHyprlandActive()) {
        QScreen *targetScreen = (m_mainWindow && m_mainWindow->screen())
            ? m_mainWindow->screen()
            : QGuiApplication::primaryScreen();
        const QRect screenGeom = targetScreen ? targetScreen->geometry() : QRect();
        const HyprClient active = DockHyprlandHelper::getActiveWindow();
        const bool fullscreen = active.fullscreen || DockHyprlandHelper::hasFullscreenWindowOnScreen(screenGeom);
        const bool maximized = fullscreen || DockHyprlandHelper::hasMaximizedWindowOnScreen(screenGeom);
        if (fullscreen != m_activeWindowFullscreen) {
            m_activeWindowFullscreen = fullscreen;
            emit activeWindowFullscreenChanged();
        }
        if (maximized != m_activeWindowMaximized) {
            m_activeWindowMaximized = maximized;
            emit activeWindowMaximizedChanged();
        }
        const bool covers = maximized;
        if (covers != m_activeWindowCoversWorkArea) {
            m_activeWindowCoversWorkArea = covers;
            emit activeWindowCoversWorkAreaChanged();
        }
        if (!active.address.isEmpty()) {
            const QString clsLower = active.cls.toLower();
            const QString titleLower = active.title.toLower();
            if (m_activeAppClass != clsLower || m_activeAppTitle != titleLower) {
                m_activeAppClass = clsLower;
                m_activeAppTitle = titleLower;
                emitWindowsUpdatedCoalesced();
            }
        }
        return;
    }

    if (isPlasmaWaylandNativeActive()) {
        syncFromPlasmaWayland();
        return;
    }

    QString clsNative;
    QString ttlNative;
    QSize innerGeom;
    if (DockWindowManagement::fillActiveHintsFromNativeStacking(clsNative, ttlNative, &innerGeom, nullptr)) {
        if (applyActiveWindowHints(clsNative, ttlNative, innerGeom)) {
            emitWindowsUpdatedCoalesced();
        }
        return;
    }

    if (m_foregroundPollRunning) {
        return;
    }

    if (KWinDBusHelper::instance()->isAvailable()) {
        m_foregroundPollRunning = true;
        QPointer<TaskBackend> guard = this;
        (void)QtConcurrent::run([guard]() {
            // Chamada bloqueante (até 1000ms) — roda fora da GUI thread.
            const QString info = KWinDBusHelper::instance()->getActiveWindowInfo();

            QString classLower;
            QString titleLower;
            QSize windowSize;
            bool valid = false;

            if (!info.isEmpty()) {
                const QStringList lines = info.split(QLatin1Char('\n'));
                if (lines.size() >= 4) {
                    classLower = lines[1].toLower();
                    titleLower = lines[2].toLower();
                    const QStringList geomParts = lines[3].split(QLatin1Char('x'));
                    if (geomParts.size() == 2) {
                        windowSize = QSize(geomParts[0].toInt(), geomParts[1].toInt());
                    }
                    valid = true;
                }
            }

            TaskBackend *self = guard.data();
            if (!self) {
                return;
            }
            QMetaObject::invokeMethod(
                self,
                [guard, valid, classLower, titleLower, windowSize]() {
                    TaskBackend *alvo = guard.data();
                    if (!alvo) {
                        return;
                    }
                    alvo->m_foregroundPollRunning = false;
                    if (valid && alvo->applyActiveWindowHints(classLower, titleLower, windowSize)) {
                        alvo->emitWindowsUpdatedCoalesced();
                    }
                },
                Qt::QueuedConnection);
        });
        return;
    }
}

bool TaskBackend::applyActiveWindowHints(const QString &classLower, const QString &titleLower, const QSize &windowSize)
{
    const bool changed = (m_activeAppClass != classLower || m_activeAppTitle != titleLower);
    m_activeAppClass = classLower;
    m_activeAppTitle = titleLower;

    // Limpa automaticamente badges de notificação não lida quando o app ganha foco.
    if (changed && !m_desktopNotificationBadges.isEmpty() && (!classLower.isEmpty() || !titleLower.isEmpty())) {
        QStringList toClear;
        for (auto it = m_desktopNotificationBadges.constBegin(); it != m_desktopNotificationBadges.constEnd(); ++it) {
            const QString &cmd = it.key();
            const QString base = DockBrowserUtils::execBasenameFromCommand(cmd).toLower();
            const QVariantMap app = knownApps.value(cmd);
            const QString wm = app.value(QStringLiteral("wmclass")).toString().toLower();
            const QString name = app.value(QStringLiteral("name")).toString().toLower();
            const bool matched = (!classLower.isEmpty() && ((!base.isEmpty() && (classLower.contains(base) || base.contains(classLower)))
                                                            || (!wm.isEmpty() && (classLower.contains(wm) || wm.contains(classLower)))
                                                            || (!name.isEmpty() && classLower.contains(name))))
                || (!titleLower.isEmpty() && !name.isEmpty() && name.size() >= 3 && titleLower.contains(name));
            if (matched) {
                toClear.append(cmd);
            }
        }
        if (!toClear.isEmpty()) {
            for (const QString &cmd : toClear) {
                m_desktopNotificationBadges.remove(cmd);
            }
            rebuildMergedNotificationBadges();
        }
    }

    if (windowSize.isValid() && m_mainWindow && m_mainWindow->screen()) {
        const QRect sg = m_mainWindow->screen()->geometry();
        const bool covers = DockWindowManagement::activeWindowProbablyCoversWorkArea(
            windowSize, QSize(sg.width(), sg.height()));
        if (covers != m_activeWindowCoversWorkArea) {
            m_activeWindowCoversWorkArea = covers;
            emit activeWindowCoversWorkAreaChanged();
        }
    }
    return changed;
}

void TaskBackend::updateSystemState()
{
    if (m_procScanRunning) {
        return;
    }
    m_procScanRunning = true;

    const bool plasmaNative = isPlasmaWaylandNativeActive();
    QPointer<TaskBackend> guard = this;
    (void)QtConcurrent::run([guard, plasmaNative]() {
        QSet<QString> next;
        DIR *dir = opendir("/proc");
        if (dir) {
            struct dirent *ent;
            while ((ent = readdir(dir)) != nullptr) {
                if (ent->d_name[0] >= '1' && ent->d_name[0] <= '9') {
                    const QString path = QStringLiteral("/proc/%1/cmdline").arg(QString::fromUtf8(ent->d_name));
                    const QString line = readProcCmdlineFile(path);
                    if (!line.isEmpty()) {
                        next.insert(line);
                    }
                }
            }
            closedir(dir);
        }

        TaskBackend *self = guard.data();
        if (!self) {
            return;
        }
        QMetaObject::invokeMethod(
            self,
            [guard, next, plasmaNative]() {
                TaskBackend *alvo = guard.data();
                if (!alvo) {
                    return;
                }
                alvo->m_procScanRunning = false;
                if (alvo->m_runningCmdLines != next || DockHyprlandHelper::isHyprlandActive()) {
                    alvo->m_runningCmdLines = next;
                    alvo->emitWindowsUpdatedCoalesced();
                }

                // No Plasma Wayland nativo o estado da janela ativa vem por push do compositor.
                if (plasmaNative) {
                    return;
                }

                if (DockHyprlandHelper::isHyprlandActive() || DockWindowManagement::fullForeignWindowCtlAvailable()) {
                    alvo->pollActiveForegroundHints();
                }
            },
            Qt::QueuedConnection);
    });
}



void TaskBackend::updateExclusiveZone(int size)
{
    if (!m_mainWindow) {
        return;
    }

    const int effectiveSize = m_dockFullscreenHidden ? 0 : size;
    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(m_mainWindow);
    if (layerWindow) {
        if (layerWindow->exclusionZone() == effectiveSize) {
            return;
        }
        layerWindow->setExclusiveZone(effectiveSize);
        if (m_mainWindow->isVisible()) {
            m_mainWindow->requestUpdate();
        }
    }
}

void TaskBackend::setDockFullscreenHidden(bool hidden, int restoreExclusiveZone)
{
    if (m_dockFullscreenHidden == hidden) {
        return;
    }
    m_dockFullscreenHidden = hidden;

    if (!m_mainWindow) {
        return;
    }

    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(m_mainWindow);
    if (hidden) {
        clearBlurRegion();
        if (layerWindow) {
            layerWindow->setExclusiveZone(0);
        }
        if (m_mainWindow->isVisible()) {
            m_mainWindow->hide();
        }
    } else {
        if (layerWindow) {
            layerWindow->setLayer(LayerShellQt::Window::LayerTop);
            layerWindow->setCloseOnDismissed(false);
            if (restoreExclusiveZone >= 0) {
                layerWindow->setExclusiveZone(restoreExclusiveZone);
            }
        }
        m_hasLastBlur = false;
        m_hasPointerMask = false;
        m_lastPointerMaskUsesRect = false;
        m_lastPointerMaskRect = QRect();
        if (!m_mainWindow->isVisible()) {
            m_mainWindow->show();
        }
        m_mainWindow->requestUpdate();
    }
}

static wl_surface *waylandSurfaceForWindow(QWindow *window)
{
    if (!window) {
        return nullptr;
    }
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    if (auto *waylandWindow = window->nativeInterface<QNativeInterface::Private::QWaylandWindow>()) {
        return waylandWindow->surface();
    }
#endif
    return nullptr;
}

static bool commitWaylandWindowInputRegion(QWindow *window)
{
    wl_surface *surface = waylandSurfaceForWindow(window);
    if (!surface) {
        return false;
    }
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    wl_surface_commit(surface);
    if (auto *waylandApp = qGuiApp ? qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>() : nullptr) {
        if (wl_display *display = waylandApp->display()) {
            wl_display_flush(display);
        }
    }
    return true;
#else
    return false;
#endif
}

void TaskBackend::setPointerInputExcludeTop(int excludeTopPixels)
{
    if (!m_mainWindow) {
        return;
    }

    if (!QGuiApplication::platformName().contains(QStringLiteral("wayland"), Qt::CaseInsensitive)) {
        return;
    }

    if (!waylandSurfaceForWindow(m_mainWindow)) {
        m_hasPointerMask = false;
        return;
    }

    const int w = m_mainWindow->width();
    const int h = m_mainWindow->height();
    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(m_mainWindow);
    const LayerShellQt::Window::Anchors anchors = layerWindow ? layerWindow->anchors() : LayerShellQt::Window::AnchorBottom;
    const int effectiveExclude = (w <= 10 || h <= 10 || excludeTopPixels <= 0) ? 0 : excludeTopPixels;
    const QSize curSize(w, h);
    const int anchorsInt = static_cast<int>(anchors);

    // Evita reenviar wl_surface.set_input_region + commit quando a máscara não mudou.
    if (m_hasPointerMask
        && !m_lastPointerMaskUsesRect
        && m_lastPointerMaskExcludeTop == effectiveExclude
        && m_lastPointerMaskWindowSize == curSize
        && m_lastPointerMaskAnchors == anchorsInt) {
        return;
    }

    if (effectiveExclude <= 0) {
        m_mainWindow->setMask(QRegion());
    } else {
        QRegion maskRegion;
        if (anchors.testFlag(LayerShellQt::Window::AnchorBottom)) {
            const int safeY = qBound(0, effectiveExclude, h - 10);
            maskRegion = QRegion(0, safeY, w, h - safeY);
        } else if (anchors.testFlag(LayerShellQt::Window::AnchorTop)) {
            const int safeH = qMax(10, h - effectiveExclude);
            maskRegion = QRegion(0, 0, w, safeH);
        } else if (anchors.testFlag(LayerShellQt::Window::AnchorLeft)) {
            const int safeW = qMax(10, w - effectiveExclude);
            maskRegion = QRegion(0, 0, safeW, h);
        } else if (anchors.testFlag(LayerShellQt::Window::AnchorRight)) {
            const int safeX = qBound(0, effectiveExclude, w - 10);
            maskRegion = QRegion(safeX, 0, w - safeX, h);
        } else {
            maskRegion = QRegion(0, 0, w, h);
        }
        m_mainWindow->setMask(maskRegion);
    }

    // QWaylandWindow::setMask() envia wl_surface.set_input_region sem wl_surface.commit();
    // em cena QML parada, requestUpdate() não faz swap/commit e o compositor nunca aplica a máscara.
    if (commitWaylandWindowInputRegion(m_mainWindow)) {
        m_hasPointerMask = true;
        m_lastPointerMaskUsesRect = false;
        m_lastPointerMaskExcludeTop = effectiveExclude;
        m_lastPointerMaskRect = QRect();
        m_lastPointerMaskWindowSize = curSize;
        m_lastPointerMaskAnchors = anchorsInt;
    } else {
        m_hasPointerMask = false;
        m_mainWindow->requestUpdate();
    }
}

void TaskBackend::setPointerInputRect(int x, int y, int w, int h)
{
    if (!m_mainWindow) {
        return;
    }

    if (!QGuiApplication::platformName().contains(QStringLiteral("wayland"), Qt::CaseInsensitive)) {
        return;
    }

    if (!waylandSurfaceForWindow(m_mainWindow)) {
        m_hasPointerMask = false;
        return;
    }

    const int winW = m_mainWindow->width();
    const int winH = m_mainWindow->height();
    const QSize curSize(winW, winH);

    QRect clamped;
    if (winW > 10 && winH > 10 && w > 0 && h > 0) {
        const int rx = qBound(0, x, winW - 1);
        const int ry = qBound(0, y, winH - 1);
        const int rw = qBound(1, w - (rx - x), winW - rx);
        const int rh = qBound(1, h - (ry - y), winH - ry);
        clamped = QRect(rx, ry, rw, rh);
        if (clamped == QRect(0, 0, winW, winH)) {
            clamped = QRect();
        }
    }

    if (m_hasPointerMask
        && m_lastPointerMaskUsesRect
        && m_lastPointerMaskRect == clamped
        && m_lastPointerMaskWindowSize == curSize) {
        return;
    }

    if (clamped.isEmpty()) {
        m_mainWindow->setMask(QRegion());
    } else {
        m_mainWindow->setMask(QRegion(clamped));
    }

    // Garante que wl_surface.set_input_region (estado double-buffered no Wayland) entre em vigor
    // imediatamente no compositor mesmo com a doca parada (sem frame QSG sujo).
    if (commitWaylandWindowInputRegion(m_mainWindow)) {
        m_hasPointerMask = true;
        m_lastPointerMaskUsesRect = true;
        m_lastPointerMaskExcludeTop = -1;
        m_lastPointerMaskRect = clamped;
        m_lastPointerMaskWindowSize = curSize;
    } else {
        m_hasPointerMask = false;
        m_mainWindow->requestUpdate();
    }
}

bool TaskBackend::areaHasWindowBehind(int x, int y, int w, int h) const
{
    if (w <= 0 || h <= 0) {
        return false;
    }
    if (DockHyprlandHelper::isHyprlandActive()) {
        return DockHyprlandHelper::areaCoveredByWindow(QRect(x, y, w, h));
    }
    if (isPlasmaWaylandNativeActive()) {
        return m_waylandManager->areaCoveredByWindow(QRect(x, y, w, h));
    }
    // Falha fechada em compositores sem geometria de janelas disponível.
    return true;
}

void TaskBackend::setBlurRegion(int x, int y, int w, int h, int radius, bool immediate)
{
    m_pendingBlurX = x;
    m_pendingBlurY = y;
    m_pendingBlurW = w;
    m_pendingBlurH = h;
    m_pendingBlurRadius = radius;

    if (immediate) {
        m_blurFlushPending = false;
        flushBlurRegion();
        return;
    }

    if (!m_blurFlushPending) {
        m_blurFlushPending = true;
        QMetaObject::invokeMethod(this, "flushBlurRegion", Qt::QueuedConnection);
    }
}

void TaskBackend::flushBlurRegion()
{
    m_blurFlushPending = false;
    if (m_dockFullscreenHidden || !m_mainWindow || !m_mainWindow->isVisible()) {
        return;
    }

    // Ignora frames fantasmas ou layout inválido vindo do QML
    if (m_pendingBlurW < 10 || m_pendingBlurH < 10) {
        return;
    }

    int safeX = qMax(0, m_pendingBlurX);
    int safeY = qMax(0, m_pendingBlurY);
    int adjW = m_pendingBlurW - (safeX - m_pendingBlurX);
    int adjH = m_pendingBlurH - (safeY - m_pendingBlurY);

    int safeW = qBound(0, adjW, m_mainWindow->width() - safeX);
    int safeH = qBound(0, adjH, m_mainWindow->height() - safeY);

    if (safeW < 10 || safeH < 10) {
        clearBlurRegion();
        return;
    }



    // Mesmo retângulo visual — sem expandir (expansão criava “fade”/halo em toda a borda).
    // +1 no raio cobre o AA dos cantos sem blur a extravasar nas arestas retas.
    const int radius = qBound(0, m_pendingBlurRadius + 1, qMin(safeW, safeH) / 2);

    if (m_hasLastBlur && m_lastBlurX == safeX && m_lastBlurY == safeY
        && m_lastBlurW == safeW && m_lastBlurH == safeH && m_lastBlurRadius == radius) {
        return;
    }

    m_hasLastBlur = true;
    m_lastBlurX = safeX;
    m_lastBlurY = safeY;
    m_lastBlurW = safeW;
    m_lastBlurH = safeH;
    m_lastBlurRadius = radius;

    // Polígono arredondado; dimensões inteiras evitam cantos “partidos” no KWin
    QPainterPath path;
    path.addRoundedRect(QRectF(safeX, safeY, safeW, safeH), radius, radius);
    QPolygon poly = path.toFillPolygon().toPolygon();
    if (poly.isEmpty()) {
        return;
    }
    KWindowEffects::enableBlurBehind(m_mainWindow, true, QRegion(poly));
    commitWaylandWindowInputRegion(m_mainWindow);
}

void TaskBackend::clearBlurRegion()
{
    m_blurFlushPending = false;
    m_hasLastBlur = false;
    m_pendingBlurW = 0;
    m_pendingBlurH = 0;
    m_pendingBlurX = 0;
    m_pendingBlurY = 0;
    m_pendingBlurRadius = 0;
    m_lastBlurX = -1;
    m_lastBlurY = -1;
    m_lastBlurW = -1;
    m_lastBlurH = -1;
    m_lastBlurRadius = -1;
    if (!m_mainWindow) {
        return;
    }
    KWindowEffects::enableBlurBehind(m_mainWindow, false, QRegion());
    commitWaylandWindowInputRegion(m_mainWindow);
}

void TaskBackend::enableWindowBlur(QQuickWindow *win, bool enable, int x, int y, int w, int h, int radius)
{
    if (!win) {
        return;
    }
    if (!win->isVisible() || !win->handle() || win->width() <= 10 || win->height() <= 10) {
        return;
    }

    if (!enable) {
        KWindowEffects::enableBlurBehind(win, false);
        win->requestUpdate();
        return;
    }

    if (w <= 0 || h <= 0) {
        w = win->width();
        h = win->height();
        x = 0;
        y = 0;
    }

    if (w < 10 || h < 10) {
        return;
    }

    if (radius > 0 && (x > 2 || y > 2 || w < win->width() - 4 || h < win->height() - 4)) {
        QPainterPath path;
        path.addRoundedRect(QRectF(x, y, w, h), radius, radius);
        QPolygon poly = path.toFillPolygon().toPolygon();
        KWindowEffects::enableBlurBehind(win, true, QRegion(poly));
    } else {
        KWindowEffects::enableBlurBehind(win, true);
    }
    win->requestUpdate();
}

void TaskBackend::loadKnownApps()
{
    const QString homePath = QProcessEnvironment::systemEnvironment().value(QStringLiteral("HOME"))
    + QStringLiteral("/.local/share/applications");
    QStringList sysPaths = {homePath, QStringLiteral("/usr/share/applications"), QStringLiteral("/usr/local/share/applications")};

    const QStringList blacklist = {
        QStringLiteral("discord"), QStringLiteral("telegram-desktop"),
        QStringLiteral("obsidian"), QStringLiteral("kded5"),     QStringLiteral("kded6"), QStringLiteral("polkit"),
        QStringLiteral("kwallet"),  QStringLiteral("powerdevil"), QStringLiteral("ksmserver"), QStringLiteral("plasmashell"),
        QStringLiteral("kwin_wayland"), QStringLiteral("agent"), QStringLiteral("agildo thermo"), QStringLiteral("agildothermo"),
        QStringLiteral("agildodock"), QStringLiteral("agildocontrol"), QStringLiteral("noctalia")};

    for (const QString &path : std::as_const(sysPaths)) {
        QDirIterator it(path, QStringList() << QStringLiteral("*.desktop"), QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            const QString filePath = it.next();
            QVariantMap app = parseDropInfo(QStringLiteral("file://") + filePath);

            if (app.contains(QStringLiteral("cmd")) && !app.contains(QStringLiteral("error")) && !app.contains(QStringLiteral("nodisplay"))) {
                const QString fullCmd = app[QStringLiteral("cmd")].toString().toLower();
                const QString appName = app[QStringLiteral("name")].toString().toLower();

                bool isBlacklisted = false;
                for (const QString &b : blacklist) {
                    if (fullCmd.contains(b) || appName.contains(b)) {
                        isBlacklisted = true;
                        break;
                    }
                }

                if (isBlacklisted) {
                    continue;
                }

                const QString cmdKey = app[QStringLiteral("cmd")].toString();
                if (!cmdKey.isEmpty() && !knownApps.contains(cmdKey)) {
                    knownApps[cmdKey] = app;
                }
            }
        }
    }

    rebuildExecIndex();
}

void TaskBackend::rebuildExecIndex()
{
    m_appsByExec.clear();
    m_desktopBasenameToCmd.clear();
    m_desktopEntryToCmd.clear();
    m_execBasenameToCmd.clear();
    for (auto it = knownApps.constBegin(); it != knownApps.constEnd(); ++it) {
        const QString cmd = it.key();
        const QVariantMap &app = it.value();
        const QString appExec = DockBrowserUtils::execBasenameFromCommand(cmd);
        if (!appExec.isEmpty()) {
            m_appsByExec.insert(appExec, app);
            if (!m_execBasenameToCmd.contains(appExec)) {
                m_execBasenameToCmd.insert(appExec, cmd);
            }
            if (appExec == QLatin1String("google-chrome-stable") || appExec == QLatin1String("google-chrome")) {
                m_appsByExec.insert(QStringLiteral("chrome"), app);
                m_appsByExec.insert(QStringLiteral("google-chrome"), app);
                m_appsByExec.insert(QStringLiteral("google-chrome-stable"), app);
                if (!m_execBasenameToCmd.contains(QStringLiteral("chrome"))) m_execBasenameToCmd.insert(QStringLiteral("chrome"), cmd);
                if (!m_execBasenameToCmd.contains(QStringLiteral("google-chrome"))) m_execBasenameToCmd.insert(QStringLiteral("google-chrome"), cmd);
            } else if (appExec == QLatin1String("microsoft-edge-stable") || appExec == QLatin1String("microsoft-edge")) {
                m_appsByExec.insert(QStringLiteral("msedge"), app);
                m_appsByExec.insert(QStringLiteral("microsoft-edge"), app);
                m_appsByExec.insert(QStringLiteral("microsoft-edge-stable"), app);
            } else if (appExec == QLatin1String("brave-browser") || appExec == QLatin1String("brave")) {
                m_appsByExec.insert(QStringLiteral("brave"), app);
                m_appsByExec.insert(QStringLiteral("brave-browser"), app);
            } else if (appExec == QLatin1String("zen-browser") || appExec == QLatin1String("zen") || appExec == QLatin1String("zen-bin")) {
                m_appsByExec.insert(QStringLiteral("zen"), app);
                m_appsByExec.insert(QStringLiteral("zen-browser"), app);
                m_appsByExec.insert(QStringLiteral("zen-bin"), app);
                if (!m_execBasenameToCmd.contains(QStringLiteral("zen"))) m_execBasenameToCmd.insert(QStringLiteral("zen"), cmd);
                if (!m_execBasenameToCmd.contains(QStringLiteral("zen-browser"))) m_execBasenameToCmd.insert(QStringLiteral("zen-browser"), cmd);
            }
        }
        const QString desktopPath = app.value(QStringLiteral("desktopPath")).toString();
        if (desktopPath.isEmpty()) {
            continue;
        }
        const QString baseName = QFileInfo(desktopPath).fileName().toLower();
        if (!m_desktopBasenameToCmd.contains(baseName)) {
            m_desktopBasenameToCmd.insert(baseName, cmd);
        }
        QString entryId = baseName;
        if (entryId.endsWith(QStringLiteral(".desktop"))) {
            entryId.chop(8);
        }
        if (!m_desktopEntryToCmd.contains(entryId.toLower())) {
            m_desktopEntryToCmd.insert(entryId.toLower(), cmd);
        }
    }
    updateBrowserDownloadCommand();
}

bool TaskBackend::appMatchesRunningCmdLine(const QString &cmdLineLower, const QVariantMap &app)
{
    return DockProcessScanner::appMatchesRunningCmdLine(cmdLineLower, app);
}

QVariantMap TaskBackend::matchRunningLineToApp(const QString &cmdLineLower) const
{
    const QString execTok = cmdLineLower.split(' ').first().split('/').last().toLower();
    QString tok = execTok;
    if (tok == QLatin1String("noctalia")) {
        return {};
    }

    const QList<QVariantMap> candidates = m_appsByExec.values(tok);
    for (const QVariantMap &app : candidates) {
        if (appMatchesRunningCmdLine(cmdLineLower, app)) {
            return app;
        }
    }

    for (auto it = knownApps.constBegin(), end = knownApps.constEnd(); it != end; ++it) {
        if (appMatchesRunningCmdLine(cmdLineLower, it.value())) {
            return it.value();
        }
    }
    return {};
}

QVariantList TaskBackend::getUnpinnedApps(const QVariantList &pinnedCmdsVar)
{
    QVariantList unpinned;
    QSet<QString> pinnedCmds;

    for (const QVariant &v : pinnedCmdsVar) {
        pinnedCmds.insert(v.toString());
    }

    QSet<QString> addedCmds;

    for (const QString &cmdLine : std::as_const(m_runningCmdLines)) {
        // Ignora serviços/daemons conhecidos em segundo plano
        if (cmdLine.contains(QStringLiteral("lact daemon"), Qt::CaseInsensitive)
            || cmdLine.contains(QStringLiteral("lact-daemon"), Qt::CaseInsensitive)
            || cmdLine.contains(QStringLiteral("noctalia"), Qt::CaseInsensitive)) {
            continue;
        }

        const QVariantMap bestMatch = matchRunningLineToApp(cmdLine);
        if (bestMatch.isEmpty()) {
            continue;
        }

        const QString matchCmd = bestMatch[QStringLiteral("cmd")].toString();
        if (pinnedContainsCommand(pinnedCmds, matchCmd) || addedCmds.contains(matchCmd)) {
            continue;
        }
        if (isLactCommand(matchCmd) && !lactHasVisibleWindow(matchCmd)) {
            continue;
        }
        unpinned.append(bestMatch);
        addedCmds.insert(matchCmd);
    }
    return unpinned;
}

QVariantList TaskBackend::getAllInstalledApps() const
{
    QVariantList list;
    QSet<QString> seenKeys;
    QList<QVariantMap> apps = knownApps.values();

    std::sort(apps.begin(), apps.end(), [](const QVariantMap &a, const QVariantMap &b) {
        return a[QStringLiteral("name")].toString().localeAwareCompare(b[QStringLiteral("name")].toString()) < 0;
    });

    for (const QVariantMap &app : apps) {
        const QString name = app[QStringLiteral("name")].toString().trimmed();
        const QString cmd = app[QStringLiteral("cmd")].toString().trimmed();
        if (name.isEmpty() || cmd.isEmpty()) {
            continue;
        }
        if (shouldHideFromDock(cmd, name)) {
            continue;
        }
        const QString key = name.toLower() + QLatin1Char('|') + execBasename(cmd);
        if (seenKeys.contains(key)) {
            continue;
        }
        seenKeys.insert(key);
        list.append(app);
    }

    return list;
}

bool TaskBackend::lactHasVisibleWindow(const QString &command) const
{
    QString lactCmd = command;
    if (!knownApps.contains(lactCmd)) {
        for (auto it = knownApps.constBegin(); it != knownApps.constEnd(); ++it) {
            if (isLactCommand(it.key())) {
                lactCmd = it.key();
                break;
            }
        }
    }
    if (lactCmd.isEmpty()) {
        lactCmd = QStringLiteral("lact gui");
    }

    if (DockHyprlandHelper::isHyprlandActive()) {
        return DockHyprlandHelper::appWindowCount(lactCmd, knownApps) > 0;
    }
    if (isPlasmaWaylandNativeActive()) {
        return !m_waylandManager->windowUuidsForCommand(lactCmd, knownApps).isEmpty();
    }
    return const_cast<TaskBackend*>(this)->appWindowCount(lactCmd) > 0;
}

void TaskBackend::forceLaunchApp(const QString &command)
{
    recordAppLaunch(command);
    DockAppLauncher(this).forceLaunchApp(command);
}

bool TaskBackend::tryShowAppWindowOverview(const QString &command)
{
    return DockAppLauncher(this).tryShowAppWindowOverview(command);
}

QStringList TaskBackend::windowHandlesForCommand(const QString &command, const QHash<QString, QVariantMap> &apps)
{
    if (command.isEmpty()) {
        return {};
    }
    if (DockHyprlandHelper::isHyprlandActive()) {
        return DockHyprlandHelper::windowAddressesForCommand(command, apps);
    }
    if (isPlasmaWaylandNativeActive()) {
        return m_waylandManager->windowUuidsForCommand(command, apps);
    }
    return DockWindowManagement::resolveAllWindowHandlesForLaunch(command, apps);
}

void TaskBackend::completeLaunchApp(const QString &command, const QString &winToken)
{
    DockAppLauncher(this).completeLaunchApp(command, winToken);
}

void TaskBackend::launchApp(const QString &command)
{
    recordAppLaunch(command);
    DockAppLauncher(this).launchApp(command);
}

void TaskBackend::launchAppWithUrls(const QString &command, const QVariantList &urlsOrPaths)
{
    if (command.isEmpty()) {
        return;
    }

    QStringList targets;
    targets.reserve(urlsOrPaths.size());
    for (const QVariant &v : urlsOrPaths) {
        const QString raw = v.toString().trimmed();
        if (raw.isEmpty()) {
            continue;
        }
        if (raw.startsWith(QLatin1String("file://"), Qt::CaseInsensitive)) {
            const QString local = QUrl(raw).toLocalFile();
            if (!local.isEmpty()) {
                targets.append(local);
            }
        } else {
            targets.append(raw);
        }
    }

    if (targets.isEmpty()) {
        launchApp(command);
        return;
    }

    // Remove placeholders de .desktop (%u, %U, %f, %F, %i, %c, %k) antes de anexar os alvos.
    QStringList parts = QProcess::splitCommand(command);
    QStringList args;
    QString program;
    for (const QString &tok : std::as_const(parts)) {
        if (tok == QLatin1String("%u") || tok == QLatin1String("%U")
            || tok == QLatin1String("%f") || tok == QLatin1String("%F")
            || tok == QLatin1String("%i") || tok == QLatin1String("%c")
            || tok == QLatin1String("%k")) {
            continue;
        }
        if (program.isEmpty()) {
            program = tok;
        } else {
            args.append(tok);
        }
    }
    if (program.isEmpty()) {
        return;
    }
    args.append(targets);

    QProcess process;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.remove(QStringLiteral("QT_WAYLAND_SHELL_INTEGRATION"));
    process.setProcessEnvironment(env);
    process.setProgram(program);
    process.setArguments(args);
    process.startDetached();
}

QVariantList TaskBackend::listRecentFolderItems(const QString &folderPathOrCmd, int maxItems) const
{
    QVariantList out;
    QString dirPath = folderPathOrCmd.trimmed();
    if (dirPath.startsWith(QLatin1String("dolphin "), Qt::CaseInsensitive)) {
        dirPath = dirPath.mid(8).trimmed();
    }
    if (dirPath.startsWith(QLatin1Char('"')) && dirPath.endsWith(QLatin1Char('"')) && dirPath.size() >= 2) {
        dirPath = dirPath.mid(1, dirPath.size() - 2);
    }
    if (dirPath.startsWith(QLatin1Char('~'))) {
        dirPath.replace(0, 1, QDir::homePath());
    }
    if (dirPath.isEmpty() || !QDir(dirPath).exists()) {
        const bool requestedDownloads = dirPath.isEmpty()
            || folderPathOrCmd.trimmed().endsWith(QLatin1String("downloads"), Qt::CaseInsensitive)
            || folderPathOrCmd.trimmed().endsWith(QLatin1String("downloads\""), Qt::CaseInsensitive);
        if (requestedDownloads) {
            const QString dl = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
            if (!dl.isEmpty() && QDir(dl).exists()) {
                dirPath = dl;
            } else {
                return out;
            }
        } else {
            return out;
        }
    }

    QDir dir(dirPath);
    const QFileInfoList entries = dir.entryInfoList(
        QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot,
        QDir::Time);

    const QMimeDatabase mimeDb;
    const QDateTime now = QDateTime::currentDateTime();
    const int limit = qBound(1, maxItems, 30);

    auto formatBytes = [](qint64 bytes) -> QString {
        if (bytes < 1024) {
            return QString::number(bytes) + QStringLiteral(" B");
        }
        if (bytes < 1024 * 1024) {
            return QString::number(bytes / 1024.0, 'f', 0) + QStringLiteral(" KB");
        }
        if (bytes < 1024LL * 1024 * 1024) {
            return QString::number(bytes / (1024.0 * 1024.0), 'f', 1) + QStringLiteral(" MB");
        }
        return QString::number(bytes / (1024.0 * 1024.0 * 1024.0), 'f', 2) + QStringLiteral(" GB");
    };

    auto formatRelTime = [&now](const QDateTime &dt) -> QString {
        if (!dt.isValid()) {
            return {};
        }
        const qint64 secs = dt.secsTo(now);
        if (secs < 60) {
            return QStringLiteral("agora");
        }
        if (secs < 3600) {
            return QString::number(secs / 60) + QStringLiteral(" min");
        }
        if (secs < 86400) {
            return QString::number(secs / 3600) + QStringLiteral(" h");
        }
        if (secs < 172800) {
            return QStringLiteral("ontem");
        }
        return dt.toString(QStringLiteral("dd MMM"));
    };

    for (const QFileInfo &fi : entries) {
        if (out.size() >= limit) {
            break;
        }
        if (fi.fileName().startsWith(QLatin1Char('.'))) {
            continue;
        }
        const bool isDir = fi.isDir();
        const QMimeType mime = isDir ? QMimeType() : mimeDb.mimeTypeForFile(fi.absoluteFilePath(), QMimeDatabase::MatchExtension);
        const QString iconName = isDir
            ? QStringLiteral("folder")
            : (mime.iconName().isEmpty() ? QStringLiteral("application-octet-stream") : mime.iconName());
        const bool isImage = !isDir && mime.name().startsWith(QLatin1String("image/"))
            && fi.size() > 0 && fi.size() <= (15LL * 1024 * 1024);

        QVariantMap item;
        item.insert(QStringLiteral("name"), fi.fileName());
        item.insert(QStringLiteral("path"), fi.absoluteFilePath());
        item.insert(QStringLiteral("url"), QUrl::fromLocalFile(fi.absoluteFilePath()).toString());
        item.insert(QStringLiteral("iconName"), iconName);
        item.insert(QStringLiteral("isDir"), isDir);
        item.insert(QStringLiteral("isImage"), isImage);
        item.insert(QStringLiteral("sizeText"), isDir ? QStringLiteral("Pasta") : formatBytes(fi.size()));
        item.insert(QStringLiteral("modifiedText"), formatRelTime(fi.lastModified()));
        out.append(item);
    }

    return out;
}

void TaskBackend::completeCloseApp(const QString &command, const QString &winToken)
{
    DockAppLauncher(this).completeCloseApp(command, winToken);
}

void TaskBackend::closeApp(const QString &command)
{
    DockAppLauncher(this).closeApp(command);
}

bool TaskBackend::isAppRunning(const QString &command)
{
    if (command.isEmpty()) {
        return false;
    }

    if (DockHyprlandHelper::isHyprlandActive()) {
        return DockHyprlandHelper::isAppRunning(command, knownApps, m_runningCmdLines);
    }

    const QString cmdLower = command.toLower();
    if (isPlasmaWaylandNativeActive()) {
        if (!m_waylandManager->windowUuidsForCommand(command, knownApps).isEmpty()) {
            return true;
        }
        const QString execBase = DockBrowserUtils::execBasenameFromCommand(command).toLower();
        // Dolphin (normal e scoped) e LACT dependem estritamente de janelas mapeadas.
        if (isDolphinScopedCommand(cmdLower)
            || execBase == QLatin1String("dolphin") || execBase.contains(QLatin1String("dolphin"))
            || isLactCommand(command)) {
            return false;
        }
    }

    // Downloads/Lixeira não devem acender com "qualquer Dolphin" aberto.
    if (isDolphinScopedCommand(cmdLower)) {
        return false;
    }

    QString execName = command.split(' ').first().split('/').last().toLower();
    execName.remove('"').remove('\'');

    // Fallback por /proc (sessões sem protocolo nativo de janelas).
    if (execName == QStringLiteral("dolphin") || execName.contains(QStringLiteral("dolphin"))) {
        for (const QString &r : std::as_const(m_runningCmdLines)) {
            if (r.startsWith(QStringLiteral("dolphin")) || r.contains(QStringLiteral("/dolphin")) || r.contains(QStringLiteral("org.kde.dolphin"))) {
                return true;
            }
        }
        return false;
    }

    if (isLactCommand(command)) {
        bool procRunning = false;
        for (const QString &r : std::as_const(m_runningCmdLines)) {
            if (r.startsWith(execName) || r.contains(QStringLiteral("/") + execName)) {
                procRunning = true;
                break;
            }
        }
        if (!procRunning) {
            return false;
        }
        return lactHasVisibleWindow(command);
    }

    if (cmdLower.contains(QStringLiteral("--app-id"))) {
        QString appId;
        const QStringList parts = cmdLower.split(' ');
        for (const QString &p : parts) {
            if (p.startsWith(QStringLiteral("--app-id="))) {
                appId = p;
                appId.remove('"').remove('\'');
                break;
            }
        }

        if (!appId.isEmpty()) {
            for (const QString &r : std::as_const(m_runningCmdLines)) {
                if (r.contains(appId)) {
                    return true;
                }
            }
        }
        return false;
    }

    const bool isChromiumOrZen = execName.contains(QStringLiteral("chromium")) || execName.contains(QStringLiteral("chrome")) || execName.contains(QStringLiteral("edge"))
        || execName.contains(QStringLiteral("zen"));

    QStringList altExecs;
    altExecs << execName;
    if (execName == QLatin1String("google-chrome-stable") || execName == QLatin1String("google-chrome") || execName == QLatin1String("chrome")) {
        altExecs << QStringLiteral("google-chrome-stable") << QStringLiteral("google-chrome") << QStringLiteral("chrome");
    } else if (execName == QLatin1String("microsoft-edge-stable") || execName == QLatin1String("microsoft-edge") || execName == QLatin1String("msedge")) {
        altExecs << QStringLiteral("microsoft-edge-stable") << QStringLiteral("microsoft-edge") << QStringLiteral("msedge");
    } else if (execName == QLatin1String("brave-browser") || execName == QLatin1String("brave")) {
        altExecs << QStringLiteral("brave-browser") << QStringLiteral("brave");
    }

    if (isChromiumOrZen) {
        for (const QString &r : std::as_const(m_runningCmdLines)) {
            if (!r.contains(QStringLiteral("--app-id")) && !r.contains(QStringLiteral("--type=renderer")) && !r.contains(QStringLiteral("--type=zygote"))) {
                for (const QString &alt : altExecs) {
                    if (r.startsWith(alt) || r.contains(QStringLiteral("/") + alt)) {
                        return true;
                    }
                }
            }
        }
        return false;
    }

    const bool isAgildoMonitor = execName.contains(QStringLiteral("agildomonitor"));

    for (const QString &r : std::as_const(m_runningCmdLines)) {
        if (isAgildoMonitor) {
            if (r.contains(QStringLiteral("agildomonitor"))) {
                return true;
            }
            continue;
        }

        if (r.startsWith(execName) || r.contains(QStringLiteral("/") + execName)) {
            return true;
        }
        if (execName.contains(QStringLiteral("faugus")) && r.contains(QStringLiteral("faugus"))) {
            return true;
        }
    }

    return false;
}

bool TaskBackend::isAppFocused(const QString &command)
{
    if (command.isEmpty()) {
        return false;
    }
    if (DockHyprlandHelper::isHyprlandActive()) {
        return DockHyprlandHelper::isAppFocused(command, knownApps);
    }
    if (isPlasmaWaylandNativeActive()) {
        const PlasmaWindowInfo active = m_waylandManager->activeWindow();
        if (active.uuid.isEmpty()) {
            return false;
        }
        const QStringList uuids = m_waylandManager->windowUuidsForCommand(command, knownApps);
        return uuids.contains(active.uuid);
    }
    if (m_activeAppClass.trimmed().isEmpty() && m_activeAppTitle.trimmed().isEmpty()) {
        return false;
    }

    const QString cmdLower = command.toLower();
    if (isDolphinScopedCommand(cmdLower)) {
        return activeDolphinMatchesScopedTarget(cmdLower, m_activeAppClass, m_activeAppTitle);
    }

    return DockWindowManagement::commandMatchesForegroundHints(command,
                                                              m_activeAppClass,
                                                              m_activeAppTitle,
                                                              knownApps);
}

bool TaskBackend::isAppDemandingAttention(const QString &command) const
{
    if (command.isEmpty()) {
        return false;
    }
    if (isPlasmaWaylandNativeActive()) {
        return m_waylandManager->commandDemandsAttention(command, knownApps);
    }
    return false;
}

QVariantList TaskBackend::openWindowsForCommand(const QString &command) const
{
    QVariantList result;
    if (command.isEmpty()) {
        return result;
    }

    if (isPlasmaWaylandNativeActive()) {
        const QList<PlasmaWindowInfo> wins = m_waylandManager->windowsForCommand(command, knownApps);
        result.reserve(wins.size());
        for (const PlasmaWindowInfo &w : wins) {
            QVariantMap entry;
            entry.insert(QStringLiteral("uuid"), w.uuid);
            entry.insert(QStringLiteral("title"), w.title.trimmed().isEmpty() ? w.appId : w.title.trimmed());
            entry.insert(QStringLiteral("isActive"), w.isActive());
            entry.insert(QStringLiteral("isMinimized"), w.isMinimized());
            result.append(entry);
        }
        return result;
    }

    if (DockHyprlandHelper::isHyprlandActive()) {
        const QStringList addrs = DockHyprlandHelper::windowAddressesForCommand(command, knownApps);
        if (addrs.isEmpty()) {
            return result;
        }
        const QSet<QString> addrSet(addrs.cbegin(), addrs.cend());
        const QString activeAddr = DockHyprlandHelper::getActiveWindow().address;
        const QList<HyprClient> clients = DockHyprlandHelper::getClients();
        for (const HyprClient &c : clients) {
            if (!addrSet.contains(c.address)) {
                continue;
            }
            QVariantMap entry;
            entry.insert(QStringLiteral("uuid"), c.address);
            entry.insert(QStringLiteral("title"), c.title.trimmed().isEmpty() ? c.cls : c.title.trimmed());
            entry.insert(QStringLiteral("isActive"), !activeAddr.isEmpty() && c.address == activeAddr);
            entry.insert(QStringLiteral("isMinimized"), c.hidden);
            result.append(entry);
        }
        return result;
    }

    return result;
}

void TaskBackend::focusWindowById(const QString &winId)
{
    if (winId.isEmpty()) {
        return;
    }
    if (DockHyprlandHelper::isHyprlandActive()) {
        DockHyprlandHelper::focusWindow(winId);
        return;
    }
    if (isPlasmaWaylandNativeActive()) {
        m_waylandManager->activateWindow(winId);
        return;
    }
}

void TaskBackend::closeWindowById(const QString &winId)
{
    if (winId.isEmpty()) {
        return;
    }
    if (DockHyprlandHelper::isHyprlandActive()) {
        DockHyprlandHelper::closeWindow(winId);
        return;
    }
    if (isPlasmaWaylandNativeActive()) {
        m_waylandManager->closeWindow(winId);
        return;
    }
}

QVariantMap TaskBackend::resolveAppMetadata(const QString &combinedClassLower,
                                            const QString &titleLower,
                                            const QString &procCmdLower,
                                            const QString &rawAppId) const
{
    QVariantMap out;
    for (auto it = knownApps.cbegin(), end = knownApps.cend(); it != end; ++it) {
        const QString &cmd = it.key();
        if (DockWindowManagement::commandMatchesForegroundHints(cmd, combinedClassLower, titleLower, knownApps)) {
            out.insert(QStringLiteral("cmd"), cmd);
            out.insert(QStringLiteral("name"), it.value().value(QStringLiteral("name")).toString());
            out.insert(QStringLiteral("icon"), it.value().value(QStringLiteral("icon")).toString());
            return out;
        }
    }
    if (!procCmdLower.isEmpty()) {
        const QVariantMap m = matchRunningLineToApp(procCmdLower);
        if (!m.isEmpty()) {
            out.insert(QStringLiteral("cmd"), m.value(QStringLiteral("cmd")).toString());
            out.insert(QStringLiteral("name"), m.value(QStringLiteral("name")).toString());
            out.insert(QStringLiteral("icon"), m.value(QStringLiteral("icon")).toString());
            return out;
        }
    }
    QString fallbackName = rawAppId;
    if (fallbackName.contains(QLatin1Char('.'))) {
        fallbackName = fallbackName.section(QLatin1Char('.'), -1);
    }
    if (!fallbackName.isEmpty()) {
        fallbackName[0] = fallbackName[0].toUpper();
    }
    out.insert(QStringLiteral("cmd"), rawAppId);
    out.insert(QStringLiteral("name"), fallbackName.isEmpty() ? QStringLiteral("Janela") : fallbackName);
    out.insert(QStringLiteral("icon"), rawAppId.isEmpty() ? QStringLiteral("preferences-system-windows") : rawAppId.toLower());
    return out;
}

QVariantList TaskBackend::minimizedWindows() const
{
    QVariantList result;

    auto resolveAppMeta = [this](const QString &combinedClsLower,
                                 const QString &titleLower,
                                 const QString &procCmdLower,
                                 const QString &rawAppId,
                                 QString &outCmd,
                                 QString &outName,
                                 QString &outIcon) {
        // 1º passe: tenta bater via knownApps (classe/título)
        for (auto it = knownApps.cbegin(), end = knownApps.cend(); it != end; ++it) {
            const QString &cmd = it.key();
            if (DockWindowManagement::commandMatchesForegroundHints(cmd, combinedClsLower, titleLower, knownApps)) {
                outCmd = cmd;
                outName = it.value().value(QStringLiteral("name")).toString();
                outIcon = it.value().value(QStringLiteral("icon")).toString();
                return;
            }
        }
        // 2º passe: tenta por cmdline do PID
        if (!procCmdLower.isEmpty()) {
            const QVariantMap m = matchRunningLineToApp(procCmdLower);
            if (!m.isEmpty()) {
                outCmd = m.value(QStringLiteral("cmd")).toString();
                outName = m.value(QStringLiteral("name")).toString();
                outIcon = m.value(QStringLiteral("icon")).toString();
                return;
            }
        }
        // Fallback limpo usando appId / classe
        outCmd = rawAppId;
        outName = rawAppId.isEmpty() ? QStringLiteral("Janela") : rawAppId;
        outIcon = rawAppId.isEmpty() ? QStringLiteral("preferences-system-windows") : rawAppId.toLower();
    };

    if (isPlasmaWaylandNativeActive()) {
        const QList<PlasmaWindowInfo> mins = m_waylandManager->minimizedWindows();
        result.reserve(mins.size());
        for (const PlasmaWindowInfo &w : mins) {
            QString cmd, name, icon;
            resolveAppMeta(w.combinedClassLower(), w.title.toLower(), w.procCmdlineLower, w.appId, cmd, name, icon);
            if (shouldHideFromDock(cmd, name)) {
                continue;
            }
            QVariantMap entry;
            entry.insert(QStringLiteral("uuid"), w.uuid);
            entry.insert(QStringLiteral("title"), w.title.trimmed().isEmpty() ? name : w.title.trimmed());
            entry.insert(QStringLiteral("appId"), w.appId);
            entry.insert(QStringLiteral("cmd"), cmd);
            entry.insert(QStringLiteral("name"), name);
            entry.insert(QStringLiteral("icon"), icon);
            entry.insert(QStringLiteral("thumbRev"), thumbnailRevision(w.uuid));
            result.append(entry);
        }
        return result;
    }

    if (DockHyprlandHelper::isHyprlandActive()) {
        const QList<HyprClient> clients = DockHyprlandHelper::getClients();
        for (const HyprClient &c : clients) {
            if (!c.hidden || !c.mapped || c.address.isEmpty()) {
                continue;
            }
            QString cmd, name, icon;
            resolveAppMeta(c.cls.toLower(), c.title.toLower(), QString(), c.cls, cmd, name, icon);
            if (shouldHideFromDock(cmd, name)) {
                continue;
            }
            QVariantMap entry;
            entry.insert(QStringLiteral("uuid"), c.address);
            entry.insert(QStringLiteral("title"), c.title.trimmed().isEmpty() ? name : c.title.trimmed());
            entry.insert(QStringLiteral("appId"), c.cls);
            entry.insert(QStringLiteral("cmd"), cmd);
            entry.insert(QStringLiteral("name"), name);
            entry.insert(QStringLiteral("icon"), icon);
            entry.insert(QStringLiteral("thumbRev"), thumbnailRevision(c.address));
            result.append(entry);
        }
    }

    return result;
}

void TaskBackend::acquireWindowStream(const QString &uuid)
{
    if (isPlasmaWaylandNativeActive()) {
        m_waylandManager->acquireWindowStream(uuid);
    }
}

void TaskBackend::releaseWindowStream(const QString &uuid)
{
    if (isPlasmaWaylandNativeActive()) {
        m_waylandManager->releaseWindowStream(uuid);
    }
}

void TaskBackend::releaseAllWindowStreams()
{
    if (isPlasmaWaylandNativeActive()) {
        m_waylandManager->releaseAllWindowStreams();
    }
}

QVariantMap TaskBackend::windowStreamInfo(const QString &uuid) const
{
    if (isPlasmaWaylandNativeActive()) {
        return m_waylandManager->windowStreamInfo(uuid);
    }
    return {};
}

void TaskBackend::captureWindowSnapshot(const QString &uuid)
{
    if (!screencastAvailable() || uuid.isEmpty()) {
        return;
    }
    if (m_pendingSnapshotUuids.contains(uuid) || m_activeSnapshotStreams.contains(uuid)) {
        return;
    }
    m_pendingSnapshotUuids.insert(uuid);
    m_waylandManager->acquireWindowStream(uuid);

    QPointer<TaskBackend> guard(this);
    QTimer::singleShot(1800, this, [guard, uuid]() {
        if (guard) {
            guard->cancelPendingSnapshot(uuid);
        }
    });
}

void TaskBackend::startPendingSnapshotStream(const QString &uuid, quint32 nodeId, quint64 objectSerial)
{
    Q_UNUSED(nodeId);
    if (!m_pendingSnapshotUuids.remove(uuid)) {
        return;
    }
    if (m_activeSnapshotStreams.contains(uuid) || objectSerial == 0) {
        if (isPlasmaWaylandNativeActive()) {
            m_waylandManager->releaseWindowStream(uuid);
        }
        return;
    }

    auto *stream = new PipeWireSourceStream(this);
    m_activeSnapshotStreams.insert(uuid, stream);
    stream->setAllowDmaBuf(false);
    stream->setMaxFramerate(Fraction{15, 1});
    stream->setUsageHint(PipeWireSourceStream::UsageHint::Render);

    QPointer<TaskBackend> guard(this);
    QPointer<PipeWireSourceStream> streamGuard(stream);
    connect(stream, &PipeWireSourceStream::frameReceived, this, [guard, streamGuard, uuid](const PipeWireFrame &frame) {
        if (!guard || !streamGuard || !frame.dataFrame) {
            return;
        }
        const QImage raw = frame.dataFrame->toImage();
        if (raw.isNull() || raw.width() <= 4 || raw.height() <= 4) {
            return;
        }
        QImage scaled = (raw.width() > 220 || raw.height() > 150)
            ? raw.scaled(220, 150, Qt::KeepAspectRatio, Qt::SmoothTransformation)
            : raw.copy();
        guard->cacheWindowThumbnail(uuid, QVariant::fromValue(scaled));
        if (guard->hasCachedThumbnail(uuid)) {
            guard->cancelPendingSnapshot(uuid);
        }
    });

    if (!stream->createStream(objectSerial, 0)) {
        cancelPendingSnapshot(uuid);
    } else {
        stream->setActive(true);
    }
}

void TaskBackend::cancelPendingSnapshot(const QString &uuid)
{
    bool heldRef = m_pendingSnapshotUuids.remove(uuid);
    if (m_activeSnapshotStreams.contains(uuid)) {
        QPointer<QObject> obj = m_activeSnapshotStreams.take(uuid);
        heldRef = true;
        if (auto *stream = qobject_cast<PipeWireSourceStream *>(obj.data())) {
            stream->setActive(false);
            stream->deleteLater();
        }
    }
    if (heldRef && isPlasmaWaylandNativeActive()) {
        m_waylandManager->releaseWindowStream(uuid);
    }
}

void TaskBackend::cacheWindowThumbnail(const QString &uuid, const QVariant &imageVar)
{
    if (uuid.isEmpty()) {
        return;
    }
    QImage img = imageVar.value<QImage>();
    if (img.isNull() || img.width() <= 0 || img.height() <= 0) {
        return;
    }
    // Reduz para snapshot leve (~220x150 máx., ~120 KB RAM) mantendo nitidez em HiDPI.
    if (img.width() > 220 || img.height() > 150) {
        img = img.scaled(220, 150, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    }
    if (img.format() != QImage::Format_ARGB32_Premultiplied) {
        img = img.convertToFormat(QImage::Format_ARGB32_Premultiplied);
    }

    // Rejeita frames completamente vazios/transparentes ou 100% pretos (ex.: buffer ainda não pintado).
    bool hasContent = false;
    const int stepX = qMax(1, img.width() / 8);
    const int stepY = qMax(1, img.height() / 8);
    for (int y = stepY / 2; y < img.height() && !hasContent; y += stepY) {
        const QRgb *line = reinterpret_cast<const QRgb *>(img.constScanLine(y));
        for (int x = stepX / 2; x < img.width(); x += stepX) {
            const QRgb px = line[x];
            if (qAlpha(px) > 20 && (qRed(px) + qGreen(px) + qBlue(px)) > 9) {
                hasContent = true;
                break;
            }
        }
    }
    if (!hasContent) {
        return;
    }

    int rev = 0;
    {
        QMutexLocker locker(&m_thumbCacheMutex);
        m_windowThumbCache.insert(uuid, img);
        rev = m_windowThumbRev.value(uuid, 0) + 1;
        m_windowThumbRev.insert(uuid, rev);
        m_windowThumbLru.removeAll(uuid);
        m_windowThumbLru.append(uuid);
        constexpr int kMaxCachedThumbs = 12;
        while (m_windowThumbLru.size() > kMaxCachedThumbs) {
            const QString oldest = m_windowThumbLru.takeFirst();
            m_windowThumbCache.remove(oldest);
            m_windowThumbRev.remove(oldest);
        }
    }
    emit windowThumbnailCached(uuid, rev);
}

bool TaskBackend::hasCachedThumbnail(const QString &uuid) const
{
    if (uuid.isEmpty()) {
        return false;
    }
    QMutexLocker locker(&m_thumbCacheMutex);
    return m_windowThumbCache.contains(uuid);
}

int TaskBackend::thumbnailRevision(const QString &uuid) const
{
    if (uuid.isEmpty()) {
        return 0;
    }
    QMutexLocker locker(&m_thumbCacheMutex);
    return m_windowThumbRev.value(uuid, 0);
}

QImage TaskBackend::cachedWindowThumbnail(const QString &uuid) const
{
    if (uuid.isEmpty()) {
        return {};
    }
    QMutexLocker locker(&m_thumbCacheMutex);
    return m_windowThumbCache.value(uuid);
}

void TaskBackend::evictWindowThumbnail(const QString &uuid)
{
    if (uuid.isEmpty()) {
        return;
    }
    QMutexLocker locker(&m_thumbCacheMutex);
    m_windowThumbCache.remove(uuid);
    m_windowThumbRev.remove(uuid);
    m_windowThumbLru.removeAll(uuid);
}

DockWindowThumbProvider::DockWindowThumbProvider(TaskBackend *backend)
    : QQuickImageProvider(QQuickImageProvider::Image)
    , m_backend(backend)
{
}

QImage DockWindowThumbProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    QString uuid = id;
    const int qPos = uuid.indexOf(QLatin1Char('?'));
    if (qPos >= 0) {
        uuid = uuid.left(qPos);
    }
    uuid = QUrl::fromPercentEncoding(uuid.toUtf8());

    QImage img = m_backend ? m_backend->cachedWindowThumbnail(uuid) : QImage();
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

QVariantMap TaskBackend::parseDropInfo(const QString &urlStr)
{
    QString path = urlStr.trimmed();
    if (path.startsWith(QStringLiteral("file://"))) {
        path = QUrl(path).toLocalFile();
    }
    if (path.startsWith(QStringLiteral("\"")) && path.endsWith(QStringLiteral("\""))) {
        path = path.mid(1, path.length() - 2);
    }
    if (path.startsWith(QStringLiteral("'")) && path.endsWith(QStringLiteral("'"))) {
        path = path.mid(1, path.length() - 2);
    }

    QVariantMap map;

    if (path.startsWith(QStringLiteral("applications:"))) {
        QString desktopName = path.mid(13); // remove applications:
        // Try to find the file in standard locations
        QStringList searchPaths = {
            QDir::homePath() + QStringLiteral("/.local/share/applications/"),
            QStringLiteral("/usr/share/applications/"),
            QStringLiteral("/usr/local/share/applications/"),
            QStringLiteral("/var/lib/flatpak/exports/share/applications/"),
            QStringLiteral("/var/lib/snapd/desktop/applications/")
        };
        for (const QString &dir : searchPaths) {
            QString fullPath = dir + desktopName;
            if (QFileInfo::exists(fullPath)) {
                path = fullPath;
                break;
            }
        }
    }

    if (path.endsWith(QStringLiteral(".desktop"))) {
        map[QStringLiteral("desktopPath")] = path;
        QFile file(path);
        if (file.open(QIODevice::ReadOnly | QIODevice::Text)) {
            QTextStream in(&file);
            bool foundName = false;
            bool foundIcon = false;
            bool foundCmd = false;
            bool foundWmClass = false;
            while (!in.atEnd()) {
                const QString line = in.readLine().trimmed();
                if (line == QStringLiteral("NoDisplay=true")) {
                    map[QStringLiteral("nodisplay")] = true;
                } else if (!foundName && line.startsWith(QStringLiteral("Name="))) {
                    map[QStringLiteral("name")] = line.mid(5);
                    foundName = true;
                } else if (!foundIcon && line.startsWith(QStringLiteral("Icon="))) {
                    map[QStringLiteral("icon")] = line.mid(5);
                    foundIcon = true;
                } else if (!foundCmd && line.startsWith(QStringLiteral("Exec="))) {
                    map[QStringLiteral("cmd")] = line.mid(5).split(QStringLiteral(" %")).first();
                    foundCmd = true;
                } else if (!foundWmClass && line.startsWith(QStringLiteral("StartupWMClass="))) {
                    map[QStringLiteral("wmclass")] = line.mid(15);
                    foundWmClass = true;
                } else if (line.startsWith(QStringLiteral("Categories="))) {
                    map[QStringLiteral("categories")] = line.mid(11);
                } else if (line.startsWith(QStringLiteral("Comment="))) {
                    map[QStringLiteral("comment")] = line.mid(8);
                }
            }
            file.close();
        }
    } else {
        QFileInfo fi(path);
        if (fi.exists()) {
            map[QStringLiteral("name")] = fi.completeBaseName();
            map[QStringLiteral("cmd")] = path;
            if (fi.isDir()) {
                map[QStringLiteral("icon")] = QStringLiteral("folder");
            } else if (fi.isExecutable()) {
                map[QStringLiteral("icon")] = QStringLiteral("application-x-executable");
            } else {
                map[QStringLiteral("icon")] = QStringLiteral("document-open");
            }
        } else if (!path.isEmpty()) {
            map[QStringLiteral("name")] = path.split(' ').first().split('/').last();
            map[QStringLiteral("cmd")] = path;
            map[QStringLiteral("icon")] = QStringLiteral("application-x-executable");
        }
    }

    if (!map.contains(QStringLiteral("name")) || map[QStringLiteral("name")].toString().isEmpty()) {
        map[QStringLiteral("name")] = QStringLiteral("App");
    }
    if (!map.contains(QStringLiteral("icon")) || map[QStringLiteral("icon")].toString().isEmpty()) {
        map[QStringLiteral("icon")] = QStringLiteral("application-x-executable");
    }
    return map;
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

void TaskBackend::trimMemory() const
{
#if defined(__GLIBC__)
    ::malloc_trim(0);
#endif
}

int TaskBackend::appWindowCount(const QString &command)
{
    if (command.isEmpty()) {
        return 0;
    }
    if (isPlasmaWaylandNativeActive()) {
        return m_waylandManager->windowUuidsForCommand(command, knownApps).size();
    }
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();

    {
        QMutexLocker locker(&s_windowCountCacheMutex);
        const auto it = s_windowCountCache.constFind(command);
        if (it != s_windowCountCache.cend() && (nowMs - it->timestampMs) < kWindowCountCacheTtlMs) {
            return it->count;
        }
    }

    int lastCount = 0;
    {
        QMutexLocker locker(&s_windowCountCacheMutex);
        const auto it = s_windowCountCache.constFind(command);
        lastCount = (it != s_windowCountCache.cend()) ? it->count : 0;
        s_windowCountCache.insert(command, WindowCountCacheEntry{lastCount, nowMs});
    }

    const QHash<QString, QVariantMap> currentKnownApps = knownApps;
    QPointer<TaskBackend> guard = this;
    (void)QtConcurrent::run([guard, command, currentKnownApps, lastCount]() {
        // O ponteiro cru sai do QPointer UMA vez e e' usado a seguir.
        //
        // Antes cada uso repetia `if (!guard)` e logo depois chamava
        // `guard->...`: com o QPointer a ser relido a cada acesso, o GCC nao
        // conseguia provar que a verificacao dominava a chamada e apontava
        // -Wnull-dereference em emitWindowsUpdatedCoalesced. Uma leitura, uma
        // verificacao, um ponteiro -- o aviso desaparece e fica mais claro.
        TaskBackend *self = guard.data();
        if (!self) {
            return;
        }
        QHash<QString, QVariantMap> apps = currentKnownApps;
        const QStringList handles = self->windowHandlesForCommand(command, apps);
        const int count = handles.size();

        QMetaObject::invokeMethod(self, [guard, command, count, lastCount]() {
            TaskBackend *alvo = guard.data();
            if (!alvo) {
                return;
            }
            {
                QMutexLocker locker(&s_windowCountCacheMutex);
                s_windowCountCache.insert(command, WindowCountCacheEntry{count, QDateTime::currentMSecsSinceEpoch()});
            }
            if (count != lastCount) {
                alvo->emitWindowsUpdatedCoalesced();
            }
        });
    });

    return lastCount;
}

void TaskBackend::cycleAppWindows(const QString &command, int direction)
{
    DockAppLauncher(this).cycleAppWindows(command, direction);
}

void TaskBackend::adjustVolume(int deltaSteps)
{
    if (deltaSteps == 0) {
        return;
    }
    const QString sign = deltaSteps > 0 ? QStringLiteral("+") : QStringLiteral("-");
    const QString step = QString::number(qAbs(deltaSteps) * 5) + sign + QStringLiteral("%");
    if (!QStandardPaths::findExecutable(QStringLiteral("wpctl")).isEmpty()) {
        QProcess::startDetached(QStringLiteral("wpctl"),
                                {QStringLiteral("set-volume"),
                                 QStringLiteral("@DEFAULT_AUDIO_SINK@"),
                                 step});
        emit dockVolumeAdjusted(deltaSteps);
        return;
    }
    if (!QStandardPaths::findExecutable(QStringLiteral("pactl")).isEmpty()) {
        QProcess::startDetached(QStringLiteral("pactl"),
                                {QStringLiteral("set-sink-volume"),
                                 QStringLiteral("@DEFAULT_SINK@"),
                                 step});
        emit dockVolumeAdjusted(deltaSteps);
    }
}

void TaskBackend::adjustBrightness(int deltaSteps)
{
    if (deltaSteps == 0) {
        return;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    // API moderna do KDE Plasma 6 (org.kde.ScreenBrightness) 100% assíncrona — suporta monitores HDMI/DP e laptops.
    QDBusMessage listMsg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.ScreenBrightness"),
        QStringLiteral("/org/kde/ScreenBrightness"),
        QStringLiteral("org.freedesktop.DBus.Properties"),
        QStringLiteral("Get"));
    listMsg << QStringLiteral("org.kde.ScreenBrightness") << QStringLiteral("DisplaysDBusNames");

    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(listMsg, 800), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w, deltaSteps]() {
        const QDBusPendingReply<QDBusVariant> rep = *w;
        w->deleteLater();
        if (rep.isError()) {
            return;
        }
        const QStringList displays = rep.value().variant().toStringList();
        if (displays.isEmpty()) {
            return;
        }
        const QString disp = displays.first();
        QDBusMessage propMsg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.ScreenBrightness"),
            QStringLiteral("/org/kde/ScreenBrightness/") + disp,
            QStringLiteral("org.freedesktop.DBus.Properties"),
            QStringLiteral("GetAll"));
        propMsg << QStringLiteral("org.kde.ScreenBrightness.Display");

        auto *dw = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(propMsg, 800), this);
        connect(dw, &QDBusPendingCallWatcher::finished, this, [dw, disp, deltaSteps]() {
            const QDBusPendingReply<QVariantMap> drep = *dw;
            dw->deleteLater();
            if (drep.isError()) {
                return;
            }
            const QVariantMap props = drep.value();
            const int maxVal = props.value(QStringLiteral("MaxBrightness")).toInt();
            const int curVal = props.value(QStringLiteral("Brightness")).toInt();
            if (maxVal <= 0) {
                return;
            }
            const int step = qMax(1, qRound(maxVal * 0.05));
            const int next = qBound(qMax(1, qRound(maxVal * 0.05)), curVal + deltaSteps * step, maxVal);
            QDBusMessage setMsg = QDBusMessage::createMethodCall(
                QStringLiteral("org.kde.ScreenBrightness"),
                QStringLiteral("/org/kde/ScreenBrightness/") + disp,
                QStringLiteral("org.kde.ScreenBrightness.Display"),
                QStringLiteral("SetBrightness"));
            setMsg << next << static_cast<uint>(0u);
            QDBusConnection::sessionBus().asyncCall(setMsg);
        });
    });
}

static bool recentMatchesCommand(const QString &command, const QString &href, const QString &title)
{
    const QString cmdLower = command.toLower();
    const QString hrefLower = href.toLower();
    const QString titleLower = title.toLower();

    if (cmdLower.contains(QStringLiteral("dolphin")) || cmdLower.contains(QStringLiteral("org.kde.dolphin"))) {
        return hrefLower.startsWith(QStringLiteral("file:"));
    }
    if (cmdLower.contains(QStringLiteral("firefox"))
        || cmdLower.contains(QStringLiteral("chrom"))
        || cmdLower.contains(QStringLiteral("zen"))
        || cmdLower.contains(QStringLiteral("brave"))) {
        return hrefLower.startsWith(QStringLiteral("http:")) || hrefLower.startsWith(QStringLiteral("https:"));
    }
    if (cmdLower.contains(QStringLiteral("kate")) || cmdLower.contains(QStringLiteral("kwrite"))) {
        return hrefLower.endsWith(QStringLiteral(".txt")) || hrefLower.endsWith(QStringLiteral(".md"))
               || titleLower.contains(QStringLiteral(".txt")) || titleLower.contains(QStringLiteral(".md"));
    }
    return false;
}

QVariantList TaskBackend::recentItemsForCommand(const QString &command, int maxItems)
{
    QVariantList out;
    if (command.isEmpty() || maxItems <= 0) {
        return out;
    }

    const QString xbelPath =
        QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/recently-used.xbel");
    QFile file(xbelPath);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return out;
    }

    QXmlStreamReader xml(&file);
    QString currentHref;
    QString currentTitle;
    QVariantList allMatches;
    while (!xml.atEnd()) {
        xml.readNext();
        if (xml.isStartElement() && xml.name() == QLatin1String("bookmark")) {
            currentHref = xml.attributes().value(QStringLiteral("href")).toString();
            currentTitle.clear();
        } else if (xml.isStartElement() && xml.name() == QLatin1String("title")) {
            currentTitle = xml.readElementText(QXmlStreamReader::SkipChildElements).trimmed();
        } else if (xml.isEndElement() && xml.name() == QLatin1String("bookmark")) {
            if (!currentHref.isEmpty() && recentMatchesCommand(command, currentHref, currentTitle)) {
                QVariantMap item;
                // Se não houver título, extraímos apenas o nome do arquivo da URL para ficar mais limpo
                item.insert(QStringLiteral("label"), currentTitle.isEmpty() ? QUrl(currentHref).fileName() : currentTitle);
                item.insert(QStringLiteral("url"), currentHref);
                allMatches << item;
            }
            currentHref.clear();
            currentTitle.clear();
        }
    }
    
    // Os mais recentes ficam no final do arquivo XBEL, então pegamos do fim para o começo
    for (int i = allMatches.size() - 1; i >= qMax(0, allMatches.size() - maxItems); --i) {
        out << allMatches[i];
    }
    return out;
}

void TaskBackend::setupNotificationBadgeWatcher()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (bus.isConnected()) {
        // Reage instantaneamente a entrada/saída de ícones SNI sem polling agressivo nem conexões extras.
        bus.connect(QStringLiteral("org.kde.StatusNotifierWatcher"),
                    QStringLiteral("/StatusNotifierWatcher"),
                    QStringLiteral("org.kde.StatusNotifierWatcher"),
                    QStringLiteral("StatusNotifierItemRegistered"),
                    this,
                    SLOT(onSniWatcherChanged(QString)));
        bus.connect(QStringLiteral("org.kde.StatusNotifierWatcher"),
                    QStringLiteral("/StatusNotifierWatcher"),
                    QStringLiteral("org.kde.StatusNotifierWatcher"),
                    QStringLiteral("StatusNotifierItemUnregistered"),
                    this,
                    SLOT(onSniWatcherChanged(QString)));
    }

    m_sniBadgeDebounceTimer = new QTimer(this);
    m_sniBadgeDebounceTimer->setSingleShot(true);
    m_sniBadgeDebounceTimer->setInterval(300);
    connect(m_sniBadgeDebounceTimer, &QTimer::timeout, this, &TaskBackend::refreshNotificationBadgesFromSni);

    m_sniBadgeTimer = new QTimer(this);
    m_sniBadgeTimer->setInterval(kSniBadgePollMs);
    connect(m_sniBadgeTimer, &QTimer::timeout, this, &TaskBackend::refreshNotificationBadgesFromSni);
    m_sniBadgeTimer->start();
    refreshNotificationBadgesFromSni();
}

void TaskBackend::onSniWatcherChanged(const QString &serviceAndPath)
{
    Q_UNUSED(serviceAndPath);
    scheduleSniBadgeRefresh();
}

void TaskBackend::scheduleSniBadgeRefresh()
{
    if (m_sniBadgeDebounceTimer) {
        m_sniBadgeDebounceTimer->start();
    }
}

void TaskBackend::refreshNotificationBadgesFromSni()
{
    if (m_sniBadgeRefreshRunning) {
        return;
    }
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    m_sniBadgeRefreshRunning = true;

    // 100% assíncrono na conexão D-Bus existente (sem abrir/fechar conexões nem acordar threads do pool).
    QDBusMessage listMsg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.DBus"),
        QStringLiteral("/org/freedesktop/DBus"),
        QStringLiteral("org.freedesktop.DBus"),
        QStringLiteral("ListNames"));

    auto *listWatcher = new QDBusPendingCallWatcher(bus.asyncCall(listMsg, 1000), this);
    connect(listWatcher, &QDBusPendingCallWatcher::finished, this, [this, listWatcher]() {
        const QDBusPendingReply<QStringList> rep = *listWatcher;
        listWatcher->deleteLater();
        if (rep.isError()) {
            m_sniBadgeRefreshRunning = false;
            return;
        }

        QStringList sniServices;
        for (const QString &svc : rep.value()) {
            if (svc.startsWith(QLatin1String("org.kde.StatusNotifierItem-"))) {
                sniServices.append(svc);
            }
        }

        if (sniServices.isEmpty()) {
            m_sniBadgeRefreshRunning = false;
            if (!m_sniBadges.isEmpty()) {
                m_sniBadges.clear();
                rebuildMergedNotificationBadges();
            }
            return;
        }

        struct SniScanState {
            int remaining = 0;
            QVariantMap badges;
        };
        auto state = QSharedPointer<SniScanState>::create();
        state->remaining = sniServices.size();

        QDBusConnection sbus = QDBusConnection::sessionBus();
        for (const QString &service : sniServices) {
            QDBusMessage propMsg = QDBusMessage::createMethodCall(
                service,
                QStringLiteral("/StatusNotifierItem"),
                QStringLiteral("org.freedesktop.DBus.Properties"),
                QStringLiteral("GetAll"));
            propMsg << QStringLiteral("org.kde.StatusNotifierItem");

            auto *pw = new QDBusPendingCallWatcher(sbus.asyncCall(propMsg, 800), this);
            connect(pw, &QDBusPendingCallWatcher::finished, this, [this, pw, state]() {
                const QDBusPendingReply<QVariantMap> propRep = *pw;
                pw->deleteLater();

                if (!propRep.isError()) {
                    const QVariantMap props = propRep.value();
                    const QString category = props.value(QStringLiteral("Category")).toString();
                    if (category != QLatin1String("SystemServices")) {
                        const QString desktopId = props.value(QStringLiteral("Id")).toString().toLower();
                        const QString status = props.value(QStringLiteral("Status")).toString();
                        int badge = 0;
                        if (props.value(QStringLiteral("NeedsAttention")).toBool()
                            || status.compare(QLatin1String("NeedsAttention"), Qt::CaseInsensitive) == 0) {
                            badge = 1;
                        }
                        const QString overlay = props.value(QStringLiteral("OverlayIconName")).toString();
                        if (!overlay.isEmpty() && overlay.contains(QLatin1String("attention"), Qt::CaseInsensitive)) {
                            badge = qMax(badge, 1);
                        }
                        const QString title = props.value(QStringLiteral("Title")).toString();
                        static const QRegularExpression countRe(QStringLiteral(R"((\d+))"));
                        const QRegularExpressionMatch m = countRe.match(title);
                        if (m.hasMatch()) {
                            badge = qMax(badge, m.captured(1).toInt());
                        }
                        if (badge > 0) {
                            for (auto it = knownApps.constBegin(); it != knownApps.constEnd(); ++it) {
                                const QString cmd = it.key();
                                const QVariantMap app = it.value();
                                const QString wm = app.value(QStringLiteral("wmclass")).toString().toLower();
                                const QString name = app.value(QStringLiteral("name")).toString().toLower();
                                if ((!desktopId.isEmpty() && (cmd.toLower().contains(desktopId) || wm.contains(desktopId)
                                                              || desktopId.contains(DockBrowserUtils::execBasenameFromCommand(cmd))))
                                    || (!name.isEmpty() && title.toLower().contains(name))) {
                                    state->badges.insert(cmd, badge);
                                    break;
                                }
                            }
                        }
                    }
                }

                if (--state->remaining == 0) {
                    m_sniBadgeRefreshRunning = false;
                    if (state->badges != m_sniBadges) {
                        m_sniBadges = state->badges;
                        rebuildMergedNotificationBadges();
                    }
                }
            });
        }
    });
}

void TaskBackend::rebuildMergedNotificationBadges()
{
    QVariantMap merged = m_sniBadges;
    for (auto it = m_desktopNotificationBadges.constBegin(); it != m_desktopNotificationBadges.constEnd(); ++it) {
        if (it.value() <= 0) {
            continue;
        }
        const int prev = merged.value(it.key(), 0).toInt();
        merged.insert(it.key(), qMax(prev, it.value()));
    }
    if (merged != m_notificationBadges) {
        m_notificationBadges = std::move(merged);
        emit notificationBadgesChanged();
    }
}

QString TaskBackend::matchNotificationAppToCommand(const QString &appName, const QString &desktopEntry) const
{
    const QString entryNorm = desktopEntry.trimmed().toLower();
    if (!entryNorm.isEmpty()) {
        QString entryNoExt = entryNorm;
        if (entryNoExt.endsWith(QLatin1String(".desktop"))) {
            entryNoExt.chop(8);
        }
        if (m_desktopEntryToCmd.contains(entryNoExt)) {
            return m_desktopEntryToCmd.value(entryNoExt);
        }
        if (m_desktopBasenameToCmd.contains(entryNoExt)) {
            return m_desktopBasenameToCmd.value(entryNoExt);
        }
        if (m_execBasenameToCmd.contains(entryNoExt)) {
            return m_execBasenameToCmd.value(entryNoExt);
        }
        const int dotIdx = entryNoExt.lastIndexOf(QLatin1Char('.'));
        if (dotIdx >= 0) {
            const QString tail = entryNoExt.mid(dotIdx + 1);
            if (m_execBasenameToCmd.contains(tail)) {
                return m_execBasenameToCmd.value(tail);
            }
            if (m_desktopBasenameToCmd.contains(tail)) {
                return m_desktopBasenameToCmd.value(tail);
            }
        }
    }

    const QString nameNorm = appName.trimmed().toLower();
    if (nameNorm.isEmpty()) {
        return {};
    }
    if (m_execBasenameToCmd.contains(nameNorm)) {
        return m_execBasenameToCmd.value(nameNorm);
    }
    if (m_desktopBasenameToCmd.contains(nameNorm)) {
        return m_desktopBasenameToCmd.value(nameNorm);
    }

    for (auto it = knownApps.constBegin(); it != knownApps.constEnd(); ++it) {
        const QVariantMap &app = it.value();
        const QString knownName = app.value(QStringLiteral("name")).toString().trimmed().toLower();
        const QString wm = app.value(QStringLiteral("wmclass")).toString().trimmed().toLower();
        const QString base = DockBrowserUtils::execBasenameFromCommand(it.key()).toLower();
        if ((!knownName.isEmpty() && (knownName == nameNorm || (nameNorm.size() >= 4 && knownName.contains(nameNorm))))
            || (!wm.isEmpty() && (wm == nameNorm || (!entryNorm.isEmpty() && wm == entryNorm)))
            || (!base.isEmpty() && (base == nameNorm || (!entryNorm.isEmpty() && entryNorm.contains(base))))) {
            return it.key();
        }
    }
    return {};
}

void TaskBackend::recordDesktopNotification(const QString &appName, const QString &desktopEntry)
{
    const QString cmd = matchNotificationAppToCommand(appName, desktopEntry);
    if (cmd.isEmpty() || isAppFocused(cmd)) {
        return;
    }
    const int next = qMin(99, m_desktopNotificationBadges.value(cmd, 0) + 1);
    m_desktopNotificationBadges.insert(cmd, next);
    rebuildMergedNotificationBadges();
}

void TaskBackend::clearAppNotificationBadge(const QString &command)
{
    if (command.isEmpty()) {
        return;
    }
    bool removed = m_desktopNotificationBadges.remove(command) > 0;
    if (!removed) {
        const QString targetBase = DockBrowserUtils::execBasenameFromCommand(command).toLower();
        if (!targetBase.isEmpty()) {
            QStringList keysToDrop;
            for (auto it = m_desktopNotificationBadges.constBegin(); it != m_desktopNotificationBadges.constEnd(); ++it) {
                if (DockBrowserUtils::execBasenameFromCommand(it.key()).toLower() == targetBase) {
                    keysToDrop.append(it.key());
                }
            }
            for (const QString &k : keysToDrop) {
                m_desktopNotificationBadges.remove(k);
                removed = true;
            }
        }
    }
    if (removed) {
        rebuildMergedNotificationBadges();
    }
}

void TaskBackend::clearAllDesktopNotificationBadges()
{
    if (m_desktopNotificationBadges.isEmpty()) {
        return;
    }
    m_desktopNotificationBadges.clear();
    rebuildMergedNotificationBadges();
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
    QProcess proc;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.remove(QStringLiteral("QT_WAYLAND_SHELL_INTEGRATION"));
    proc.setProcessEnvironment(env);
    if (!QStandardPaths::findExecutable(QStringLiteral("dolphin")).isEmpty()) {
        proc.setProgram(QStringLiteral("dolphin"));
        proc.setArguments({QStringLiteral("--select"), local});
        proc.startDetached();
        return;
    }
    const QString parentDir = QFileInfo(local).absolutePath();
    if (!parentDir.isEmpty()) {
        proc.setProgram(QStringLiteral("xdg-open"));
        proc.setArguments({parentDir});
        proc.startDetached();
    }
}
void TaskBackend::reportIconGeometry(const QString &command, int x, int y, int w, int h)
{
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    if (!m_waylandManager || !m_waylandManager->isAvailable() || command.isEmpty()) {
        return;
    }

    QQuickWindow *dockWindow = qobject_cast<QQuickWindow *>(m_mainWindow);
    if (!dockWindow) {
        const auto topLevelWindows = QGuiApplication::topLevelWindows();
        for (QWindow *win : topLevelWindows) {
            if (auto *qw = qobject_cast<QQuickWindow *>(win)) {
                dockWindow = qw;
                break;
            }
        }
    }
    if (!dockWindow) {
        return;
    }

    // Resolução instantânea em memória via protocolo nativo (sem fork nem thread extra).
    const QStringList uuids = m_waylandManager->windowUuidsForCommand(command, knownApps);
    for (const QString &appUuid : uuids) {
        m_waylandManager->reportIconGeometry(appUuid, x, y, w, h, dockWindow);
    }
#else
    Q_UNUSED(command);
    Q_UNUSED(x);
    Q_UNUSED(y);
    Q_UNUSED(w);
    Q_UNUSED(h);
#endif
}

void TaskBackend::reportWindowGeometryById(const QString &uuid, int x, int y, int w, int h)
{
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    if (!m_waylandManager || !m_waylandManager->isAvailable() || uuid.isEmpty()) {
        return;
    }
    QQuickWindow *dockWindow = qobject_cast<QQuickWindow *>(m_mainWindow);
    if (!dockWindow) {
        return;
    }
    m_waylandManager->reportIconGeometry(uuid, x, y, w, h, dockWindow);
#else
    Q_UNUSED(uuid);
    Q_UNUSED(x);
    Q_UNUSED(y);
    Q_UNUSED(w);
    Q_UNUSED(h);
#endif
}

void TaskBackend::reportMinimizedZoneFallbackGeometry(int x, int y, int w, int h)
{
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    if (!m_waylandManager || !m_waylandManager->isAvailable()) {
        return;
    }
    QQuickWindow *dockWindow = qobject_cast<QQuickWindow *>(m_mainWindow);
    if (!dockWindow) {
        return;
    }
    m_waylandManager->reportDefaultMinimizedGeometry(x, y, w, h, dockWindow);
#else
    Q_UNUSED(x);
    Q_UNUSED(y);
    Q_UNUSED(w);
    Q_UNUSED(h);
#endif
}

void TaskBackend::setupApplicationsWatcher()
{
    // O loadKnownApps() so' corria uma vez, no arranque. Instalar um programa
    // punha o .desktop em /usr/share/applications, mas o menu da doca continuava
    // a servir o cache antigo -- so' um reinicio do processo (e por isso um
    // reboot) o mostrava.
    m_appsWatcher = new QFileSystemWatcher(this);

    // As mesmas tres pastas que o loadKnownApps() percorre.
    const QStringList dirs = {
        QDir::homePath() + QStringLiteral("/.local/share/applications"),
        QStringLiteral("/usr/share/applications"),
        QStringLiteral("/usr/local/share/applications"),
    };
    for (const QString &d : dirs) {
        if (QDir(d).exists()) {
            m_appsWatcher->addPath(d);
        }
    }

    // Debounce. Instalar um pacote escreve varios ficheiros de seguida, e cada
    // um dispara o watcher; sem isto, a varredura das tres pastas correria uma
    // dezena de vezes por instalacao. 1500 ms chega para o pacman terminar.
    m_appsReloadTimer = new QTimer(this);
    m_appsReloadTimer->setSingleShot(true);
    m_appsReloadTimer->setInterval(1500);
    connect(m_appsReloadTimer, &QTimer::timeout, this, [this]() {
        loadKnownApps();

        // O QFileSystemWatcher larga um caminho quando o diretorio e'
        // substituido em vez de alterado -- coisa que gestores de pacotes
        // fazem. Sem voltar a adicionar, o watcher ia-se calando com o tempo.
        const QStringList watchDirs = {
            QDir::homePath() + QStringLiteral("/.local/share/applications"),
            QStringLiteral("/usr/share/applications"),
            QStringLiteral("/usr/local/share/applications"),
        };
        const QStringList watched = m_appsWatcher->directories();
        for (const QString &d : watchDirs) {
            if (!watched.contains(d) && QDir(d).exists()) {
                m_appsWatcher->addPath(d);
            }
        }

        Q_EMIT installedAppsChanged();
    });

    connect(m_appsWatcher, &QFileSystemWatcher::directoryChanged,
            this, [this]() { m_appsReloadTimer->start(); });
}

void TaskBackend::setupTrashWatcher()
{
    m_trashWatcher = new QFileSystemWatcher(this);
    const QString trashPath = QDir::homePath() + QStringLiteral("/.local/share/Trash/files");
    QDir trashDir(trashPath);
    if (!trashDir.exists()) {
        trashDir.mkpath(QStringLiteral("."));
    }

    if (trashDir.exists()) {
        m_trashWatcher->addPath(trashPath);
    }

    const QString infoPath = QDir::homePath() + QStringLiteral("/.local/share/Trash/info");
    QDir infoDir(infoPath);
    if (infoDir.exists()) {
        m_trashWatcher->addPath(infoPath);
    }

    connect(m_trashWatcher, &QFileSystemWatcher::directoryChanged, this, &TaskBackend::updateTrashStatus);
    connect(m_trashWatcher, &QFileSystemWatcher::fileChanged, this, &TaskBackend::updateTrashStatus);

    updateTrashStatus();
}

void TaskBackend::updateTrashStatus()
{
    const QString trashPath = QDir::homePath() + QStringLiteral("/.local/share/Trash/files");
    QDir trashDir(trashPath);
    int count = 0;
    if (trashDir.exists()) {
        count = trashDir.entryList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden).count();
    }
    const bool isEmpty = (count == 0);
    if (count != m_trashCount || isEmpty != m_trashIsEmpty) {
        m_trashCount = count;
        m_trashIsEmpty = isEmpty;
        emit trashStateChanged();
    }
}

void TaskBackend::emptyTrash()
{
    QPointer<TaskBackend> guard = this;
    (void)QtConcurrent::run([guard]() {
        // Tenta primeiro a ferramenta padrão do ambiente (KDE/GNOME)
        bool emptied = QProcess::execute(QStringLiteral("kioclient6"), {QStringLiteral("emptyTrash")}) == 0;
        if (!emptied) {
            emptied = QProcess::execute(QStringLiteral("gio"), {QStringLiteral("trash"), QStringLiteral("--empty")}) == 0;
        }
        if (!emptied) {
            emptied = QProcess::execute(QStringLiteral("trash-empty"), {}) == 0;
        }

        // Limpa resíduos diretamente no disco se necessário (tudo em background)
        const QString filesPath = QDir::homePath() + QStringLiteral("/.local/share/Trash/files");
        const QString infoPath = QDir::homePath() + QStringLiteral("/.local/share/Trash/info");

        auto clearDir = [](const QString &dirPath) {
            QDir dir(dirPath);
            if (!dir.exists()) return;
            const QFileInfoList entries = dir.entryInfoList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden);
            for (const QFileInfo &fi : entries) {
                if (fi.isDir()) {
                    QDir(fi.absoluteFilePath()).removeRecursively();
                } else {
                    QFile::remove(fi.absoluteFilePath());
                }
            }
        };

        clearDir(filesPath);
        clearDir(infoPath);

        if (guard) {
            QMetaObject::invokeMethod(guard, &TaskBackend::updateTrashStatus, Qt::QueuedConnection);
        }
    });
}

void TaskBackend::moveToTrash(const QVariantList &urlsOrPaths)
{
    if (urlsOrPaths.isEmpty()) {
        return;
    }
    QStringList paths;
    for (const QVariant &item : urlsOrPaths) {
        QString s = item.toString().trimmed();
        if (s.startsWith(QStringLiteral("file://"))) {
            const QUrl url(s);
            s = url.toLocalFile();
        }
        if (!s.isEmpty()) {
            paths << s;
        }
    }
    if (paths.isEmpty()) {
        return;
    }

    QStringList gioArgs;
    gioArgs << QStringLiteral("trash") << paths;
    bool started = QProcess::startDetached(QStringLiteral("gio"), gioArgs);
    if (!started) {
        QStringList kioArgs;
        kioArgs << QStringLiteral("move") << paths << QStringLiteral("trash:/");
        QProcess::startDetached(QStringLiteral("kioclient6"), kioArgs);
    }
    QTimer::singleShot(500, this, &TaskBackend::updateTrashStatus);
}
