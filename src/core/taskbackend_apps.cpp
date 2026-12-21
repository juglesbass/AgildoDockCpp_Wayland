#include "taskbackend.h"
#include "dock_app_launcher.h"
#include "dock_hyprland_helper.h"
#include "dock_icon_provider.h"
#include "dock_process_scanner.h"
#include "dock_window_management.h"
#include "plasma_wayland_manager.h"

#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QImageReader>
#include <QMimeDatabase>
#include <QMimeType>
#include <QPointer>
#include <QProcess>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTextStream>
#include <QTimer>
#include <QUrl>
#include <QXmlStreamReader>
#include <QtConcurrent/QtConcurrentRun>
#include <algorithm>
#include <utility>

namespace
{
static bool isLactCommand(const QString &cmd)
{
    return DockProcessScanner::commandExecBasename(cmd) == QLatin1String("lact");
}

/// Token canônico do comando (reconhece Flatpak, env KEY=VAL, PWAs --app-id e limpa field codes).
static QString canonicalToken(const QString &cmd)
{
    return DockProcessScanner::canonicalAppToken(cmd);
}

static QString cleanDesktopExecLine(const QString &rawExec)
{
    QString cleaned = rawExec.trimmed();
    if (cleaned.isEmpty()) {
        return cleaned;
    }
    // Remove marcadores de encaminhamento de arquivo do Flatpak (@@u / @@) e field codes XDG (%u, %U, %f, %F, ...).
    static const QRegularExpression kFieldCodesRe(QStringLiteral(R"((?:^|\s)(?:@@u?|%[fFuUdDnNickvm])(?=\s|$))"));
    cleaned.remove(kFieldCodesRe);
    return cleaned.simplified();
}

static bool pinnedContainsCommand(const QSet<QString> &pinnedCmds, const QString &matchCmd)
{
    if (pinnedCmds.contains(matchCmd)) {
        return true;
    }
    const QString matchToken = canonicalToken(matchCmd);
    if (matchToken.isEmpty()) {
        return false;
    }
    for (const QString &pinned : pinnedCmds) {
        if (canonicalToken(pinned) == matchToken) {
            return true;
        }
    }
    return false;
}

static bool isReadableLocalIconPath(const QString &rawIcon)
{
    const QString trimmed = rawIcon.trimmed();
    if (trimmed.isEmpty()) {
        return false;
    }
    QString localPath;
    if (trimmed.startsWith(QLatin1String("file://"))) {
        localPath = QUrl(trimmed).toLocalFile();
    } else if (trimmed.startsWith(QLatin1Char('/'))) {
        localPath = trimmed;
    } else {
        return true;
    }
    const QFileInfo fi(localPath);
    return fi.exists() && fi.isFile() && QImageReader(localPath).canRead();
}

static QString readSystemDesktopFallbackIcon(const QString &desktopPath)
{
    const QString fileName = QFileInfo(desktopPath).fileName();
    if (fileName.isEmpty()) {
        return {};
    }
    const QString canonicalSelf = QFileInfo(desktopPath).canonicalFilePath();
    static const QStringList systemDirs = {
        QStringLiteral("/usr/share/applications"),
        QStringLiteral("/usr/local/share/applications"),
        QStringLiteral("/var/lib/flatpak/exports/share/applications"),
    };
    for (const QString &dir : systemDirs) {
        const QString candidate = dir + QLatin1Char('/') + fileName;
        const QFileInfo candInfo(candidate);
        if (!candInfo.exists() || (!canonicalSelf.isEmpty() && candInfo.canonicalFilePath() == canonicalSelf)) {
            continue;
        }
        QFile f(candidate);
        if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            continue;
        }
        QTextStream in(&f);
        bool inMainSection = false;
        while (!in.atEnd()) {
            const QString line = in.readLine().trimmed();
            if (line.startsWith(QLatin1Char('[')) && line.endsWith(QLatin1Char(']'))) {
                if (inMainSection) {
                    break;
                }
                inMainSection = (line == QLatin1String("[Desktop Entry]"));
                continue;
            }
            if (inMainSection && line.startsWith(QStringLiteral("Icon="))) {
                const QString sysIcon = line.mid(5).trimmed();
                if (!sysIcon.isEmpty() && isReadableLocalIconPath(sysIcon)) {
                    return sysIcon;
                }
                break;
            }
        }
    }
    return {};
}
} // namespace

QVariantMap TaskBackend::defaultFileManagerApp() const
{
    const_cast<TaskBackend *>(this)->ensureKnownAppsLoaded();
    static const QStringList candidates = {
        QStringLiteral("org.kde.dolphin"), QStringLiteral("dolphin"), QStringLiteral("org.gnome.nautilus"),
        QStringLiteral("nautilus"),        QStringLiteral("thunar"),  QStringLiteral("pcmanfm-qt"),
        QStringLiteral("pcmanfm"),         QStringLiteral("nemo"),    QStringLiteral("caja"),
    };

    for (const QString &rawKey : candidates) {
        const QString key = rawKey.toLower();
        QString cmd = m_desktopEntryToCmd.value(key);
        if (cmd.isEmpty()) {
            cmd = m_desktopBasenameToCmd.value(key + QStringLiteral(".desktop"));
        }
        if (cmd.isEmpty()) {
            cmd = m_execBasenameToCmd.value(key);
        }
        if (!cmd.isEmpty() && knownApps.contains(cmd)) {
            const QVariantMap app = knownApps.value(cmd);
            if (!app.isEmpty()) {
                QVariantMap item;
                item.insert(QStringLiteral("name"), app.value(QStringLiteral("name")).toString());
                item.insert(QStringLiteral("icon"), app.value(QStringLiteral("icon")).toString());
                item.insert(QStringLiteral("cmd"), cmd);
                return item;
            }
        }
    }

    QVariantMap fallback;
    fallback.insert(QStringLiteral("name"), tr("Ficheiros"));
    fallback.insert(QStringLiteral("icon"), QStringLiteral("system-file-manager"));
    fallback.insert(QStringLiteral("cmd"), QStringLiteral("dolphin"));
    return fallback;
}

QVariantList TaskBackend::defaultFirstRunApps() const
{
    const_cast<TaskBackend *>(this)->ensureKnownAppsLoaded();
    QVariantList result;
    QSet<QString> chosenCmds;

    const QVariantMap fileManager = defaultFileManagerApp();
    if (!fileManager.isEmpty()) {
        const QString fmCmd = fileManager.value(QStringLiteral("cmd")).toString();
        if (!fmCmd.isEmpty()) {
            chosenCmds.insert(fmCmd);
            result.append(fileManager);
        }
    }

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
        {QStringLiteral("cachy-browser"), QStringLiteral("zen-browser"), QStringLiteral("zen"),
         QStringLiteral("firefox"), QStringLiteral("org.mozilla.firefox"), QStringLiteral("chromium"),
         QStringLiteral("google-chrome"), QStringLiteral("brave-browser"), QStringLiteral("vivaldi-stable"),
         QStringLiteral("librewolf")},
        {QStringLiteral("org.kde.konsole"), QStringLiteral("konsole"), QStringLiteral("alacritty"),
         QStringLiteral("kitty"), QStringLiteral("com.mitchellh.ghostty"), QStringLiteral("ghostty"),
         QStringLiteral("wezterm"), QStringLiteral("foot")},
        {QStringLiteral("org.kde.discover"), QStringLiteral("plasma-discover"), QStringLiteral("octopi"),
         QStringLiteral("pamac-manager"), QStringLiteral("cachyos-packageinstaller")},
        {QStringLiteral("systemsettings"), QStringLiteral("kdesystemsettings")}};

    for (const QStringList &candidates : categories) {
        const QVariantMap found = findFirstMatch(candidates);
        if (!found.isEmpty()) {
            result.append(found);
        }
    }

    if (result.size() <= 1) {
        QVariantMap term;
        term.insert(QStringLiteral("name"), tr("Terminal"));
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
        label = tr("Pasta pessoal");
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

static QVariantMap parseDesktopDropUrlStatic(const QString &urlStr)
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
        const QString desktopName = path.mid(13); // remove applications:
        const QStringList searchPaths = {QDir::homePath() + QStringLiteral("/.local/share/applications/"),
                                         QStringLiteral("/usr/share/applications/"),
                                         QStringLiteral("/usr/local/share/applications/"),
                                         QStringLiteral("/var/lib/flatpak/exports/share/applications/"),
                                         QStringLiteral("/var/lib/snapd/desktop/applications/")};
        for (const QString &dir : searchPaths) {
            const QString fullPath = dir + desktopName;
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
            bool inDesktopEntry = false;
            bool foundName = false;
            bool foundIcon = false;
            bool foundCmd = false;
            bool foundWmClass = false;
            while (!in.atEnd()) {
                const QString line = in.readLine().trimmed();
                if (line.startsWith(QLatin1Char('[')) && line.endsWith(QLatin1Char(']'))) {
                    if (inDesktopEntry) {
                        break;
                    }
                    inDesktopEntry = (line == QLatin1String("[Desktop Entry]"));
                    continue;
                }
                if (!inDesktopEntry) {
                    continue;
                }
                if (line == QStringLiteral("NoDisplay=true") || line == QStringLiteral("Hidden=true")) {
                    map[QStringLiteral("nodisplay")] = true;
                } else if (!foundName && line.startsWith(QStringLiteral("Name="))) {
                    map[QStringLiteral("name")] = line.mid(5);
                    foundName = true;
                } else if (!foundIcon && line.startsWith(QStringLiteral("Icon="))) {
                    map[QStringLiteral("icon")] = line.mid(5);
                    foundIcon = true;
                } else if (!foundCmd && line.startsWith(QStringLiteral("Exec="))) {
                    map[QStringLiteral("cmd")] = cleanDesktopExecLine(line.mid(5));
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
            if (foundIcon && !isReadableLocalIconPath(map.value(QStringLiteral("icon")).toString())) {
                QString fallback = readSystemDesktopFallbackIcon(path);
                if (fallback.isEmpty()) {
                    const QString base = QFileInfo(path).completeBaseName();
                    fallback = !base.isEmpty() ? base : QStringLiteral("application-x-executable");
                }
                map[QStringLiteral("icon")] = fallback;
            }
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

static QStringList applicationDesktopDirs()
{
    QStringList dirs;
    const QString xdgDataHome = qEnvironmentVariable("XDG_DATA_HOME").trimmed();
    if (!xdgDataHome.isEmpty()) {
        dirs.append(QDir(xdgDataHome).filePath(QStringLiteral("applications")));
        dirs.append(QDir(xdgDataHome).filePath(QStringLiteral("flatpak/exports/share/applications")));
    }
    const QString home = QDir::homePath();
    const QStringList defaults = {
        home + QStringLiteral("/.local/share/applications"),
        home + QStringLiteral("/.local/share/flatpak/exports/share/applications"),
        QStringLiteral("/usr/share/applications"),
        QStringLiteral("/usr/local/share/applications"),
        QStringLiteral("/var/lib/flatpak/exports/share/applications"),
    };
    for (const QString &d : defaults) {
        if (!dirs.contains(d)) {
            dirs.append(d);
        }
    }
    return dirs;
}

static QHash<QString, QVariantMap> scanKnownAppsFromDisk()
{
    QHash<QString, QVariantMap> scanned;
    const QStringList sysPaths = applicationDesktopDirs();

    // Apenas daemons internos de sessão/sistema e a própria doca (por token exato de executável ou desktopId).
    static const QSet<QString> kSystemDaemonTokens = {
        QStringLiteral("kded5"),
        QStringLiteral("kded6"),
        QStringLiteral("polkit-kde-authentication-agent-1"),
        QStringLiteral("polkit-gnome-authentication-agent-1"),
        QStringLiteral("hyprpolkitagent"),
        QStringLiteral("kwalletd5"),
        QStringLiteral("kwalletd6"),
        QStringLiteral("org_kde_powerdevil"),
        QStringLiteral("powerdevil"),
        QStringLiteral("ksmserver"),
        QStringLiteral("plasmashell"),
        QStringLiteral("kwin_wayland"),
        QStringLiteral("agildothermo"),
        QStringLiteral("agildodock"),
        QStringLiteral("agildocontrol"),
        QStringLiteral("noctalia"),
    };

    for (const QString &path : std::as_const(sysPaths)) {
        QDirIterator it(path, QStringList() << QStringLiteral("*.desktop"), QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            const QString filePath = it.next();
            const QVariantMap app = parseDesktopDropUrlStatic(QStringLiteral("file://") + filePath);

            if (app.contains(QStringLiteral("cmd")) && !app.contains(QStringLiteral("error")) &&
                !app.contains(QStringLiteral("nodisplay"))) {
                const QString cmdKey = app[QStringLiteral("cmd")].toString().trimmed();
                const QString token = canonicalToken(cmdKey);
                const QString desktopId = QFileInfo(filePath).completeBaseName().toLower();
                const QString appName = app[QStringLiteral("name")].toString().trimmed().toLower();

                if (kSystemDaemonTokens.contains(token) || kSystemDaemonTokens.contains(desktopId) ||
                    appName == QLatin1String("agildo thermo") || appName == QLatin1String("agildodock")) {
                    continue;
                }

                if (!cmdKey.isEmpty() && !scanned.contains(cmdKey)) {
                    scanned[cmdKey] = app;
                }
            }
        }
    }
    return scanned;
}

QString TaskBackend::canonicalAppToken(const QString &command)
{
    return DockProcessScanner::canonicalAppToken(command);
}

void TaskBackend::loadKnownApps()
{
    knownApps = scanKnownAppsFromDisk();
    m_knownAppsLoaded = true;
    m_knownAppsLoading = false;
    rebuildExecIndex();
}

void TaskBackend::ensureKnownAppsLoaded()
{
    if (m_knownAppsLoaded) {
        return;
    }
    if (m_knownAppsLoading && m_knownAppsFuture.isValid()) {
        m_knownAppsFuture.waitForFinished();
        if (!m_knownAppsLoaded) {
            knownApps = m_knownAppsFuture.result();
            m_knownAppsLoaded = true;
            m_knownAppsLoading = false;
            rebuildExecIndex();
            reapplyActiveDownloadMetadata();
            emitWindowsUpdatedCoalesced();
            Q_EMIT installedAppsChanged();
        }
        return;
    }
    loadKnownApps();
}

void TaskBackend::loadKnownAppsAsync(bool forceReload)
{
    if (!forceReload && (m_knownAppsLoading || m_knownAppsLoaded)) {
        return;
    }
    if (m_knownAppsLoading) {
        m_knownAppsReloadPending = true;
        return;
    }
    m_knownAppsLoading = true;
    m_knownAppsReloadPending = false;
    m_knownAppsFuture = QtConcurrent::run([]() -> QHash<QString, QVariantMap> { return scanKnownAppsFromDisk(); });
    m_knownAppsFuture.then(this, [this, forceReload](const QHash<QString, QVariantMap> &scanned) {
        if (!forceReload && m_knownAppsLoaded) {
            m_knownAppsLoading = false;
            return;
        }
        knownApps = scanned;
        m_knownAppsLoaded = true;
        m_knownAppsLoading = false;
        rebuildExecIndex();
        reapplyActiveDownloadMetadata();
        if (forceReload) {
            DockIconProvider::clearCache();
            ++m_iconThemeRevision;
            Q_EMIT iconThemeRevisionChanged();
        }
        emitWindowsUpdatedCoalesced();
        Q_EMIT installedAppsChanged();
        if (m_knownAppsReloadPending) {
            m_knownAppsReloadPending = false;
            loadKnownAppsAsync(true);
        }
    });
}

void TaskBackend::rebuildExecIndex()
{
    m_appsByExec.clear();
    m_pwaApps.clear();
    m_desktopBasenameToCmd.clear();
    m_desktopEntryToCmd.clear();
    m_execBasenameToCmd.clear();
    for (auto it = knownApps.constBegin(); it != knownApps.constEnd(); ++it) {
        const QString cmd = it.key();
        const QVariantMap &app = it.value();
        if (cmd.contains(QLatin1String("--app-id="), Qt::CaseInsensitive)) {
            m_pwaApps.append(app);
        }
        const QString appExec = DockProcessScanner::canonicalAppToken(cmd);
        if (!appExec.isEmpty() && appExec != QLatin1String("flatpak") && appExec != QLatin1String("env")) {
            const QStringList aliases = DockProcessScanner::execAliases(appExec);
            for (const QString &alias : aliases) {
                m_appsByExec.insert(alias, app);
                if (!m_execBasenameToCmd.contains(alias)) {
                    m_execBasenameToCmd.insert(alias, cmd);
                }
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
    if (cmdLineLower.isEmpty() || DockProcessScanner::isIgnoredBackgroundProcess(cmdLineLower)) {
        return {};
    }

    const QString tok = DockProcessScanner::primaryExecToken(cmdLineLower);
    if (!tok.isEmpty()) {
        const QList<QVariantMap> candidates = m_appsByExec.values(tok);
        for (const QVariantMap &app : candidates) {
            if (appMatchesRunningCmdLine(cmdLineLower, app)) {
                return app;
            }
        }
    }

    // Fallback restrito ao índice de PWAs (--app-id=), evitando varrer todos os knownApps.
    if (cmdLineLower.contains(QLatin1String("--app-id="), Qt::CaseInsensitive)) {
        for (const QVariantMap &app : m_pwaApps) {
            if (appMatchesRunningCmdLine(cmdLineLower, app)) {
                return app;
            }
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

    if (isPlasmaWaylandNativeActive()) {
        const QList<PlasmaWindowInfo> wins = m_waylandManager->manageableWindows();
        for (const PlasmaWindowInfo &w : wins) {
            bool alreadyPinned = false;
            for (const QString &pinned : std::as_const(pinnedCmds)) {
                if (m_waylandManager->windowMatchesCommand(w, pinned, knownApps)) {
                    alreadyPinned = true;
                    break;
                }
            }
            if (alreadyPinned) {
                continue;
            }

            const QString rawAppId = !w.appId.isEmpty() ? w.appId : w.resourceName;
            const QVariantMap meta =
                resolveAppMetadata(w.combinedClassLower(), w.title.toLower(), w.procCmdlineLower, rawAppId);
            const QString matchCmd = meta.value(QStringLiteral("cmd")).toString().trimmed();
            if (matchCmd.isEmpty() || pinnedContainsCommand(pinnedCmds, matchCmd) || addedCmds.contains(matchCmd)) {
                continue;
            }
            unpinned.append(meta);
            addedCmds.insert(matchCmd);
        }
        return unpinned;
    }

    if (DockHyprlandHelper::isHyprlandActive()) {
        const QList<HyprClient> clients = DockHyprlandHelper::getClients();
        for (const HyprClient &c : clients) {
            if (!c.mapped || c.cls.trimmed().isEmpty() || c.cls.toLower().contains(QLatin1String("agildodock"))) {
                continue;
            }
            bool alreadyPinned = false;
            for (const QString &pinned : std::as_const(pinnedCmds)) {
                if (DockHyprlandHelper::clientMatchesCommand(c, pinned, knownApps)) {
                    alreadyPinned = true;
                    break;
                }
            }
            if (alreadyPinned) {
                continue;
            }

            const QVariantMap meta = resolveAppMetadata(c.cls.toLower(), c.title.toLower(), QString(), c.cls);
            const QString matchCmd = meta.value(QStringLiteral("cmd")).toString().trimmed();
            if (matchCmd.isEmpty() || pinnedContainsCommand(pinnedCmds, matchCmd) || addedCmds.contains(matchCmd)) {
                continue;
            }
            unpinned.append(meta);
            addedCmds.insert(matchCmd);
        }
        return unpinned;
    }

    for (const QString &cmdLine : std::as_const(m_runningCmdLines)) {
        // Ignora serviços/daemons conhecidos em segundo plano
        if (DockProcessScanner::isIgnoredBackgroundProcess(cmdLine)) {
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
    const_cast<TaskBackend *>(this)->ensureKnownAppsLoaded();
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
        const QString key = name.toLower() + QLatin1Char('|') + canonicalToken(cmd);
        if (seenKeys.contains(key)) {
            continue;
        }
        seenKeys.insert(key);
        list.append(app);
    }

    return list;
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
    if (command.trimmed().isEmpty()) {
        return;
    }

    const QString homePath = QDir::homePath();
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
        } else if (raw == QLatin1String("~") && !homePath.isEmpty()) {
            targets.append(homePath);
        } else if (raw.startsWith(QLatin1String("~/")) && !homePath.isEmpty()) {
            targets.append(homePath + raw.mid(1));
        } else {
            targets.append(raw);
        }
    }

    if (targets.isEmpty()) {
        launchApp(command);
        return;
    }

    // Reaproveita parseExecCommand() (remove todos os field codes .desktop e expande ~ / ~/).
    const DockAppLauncher::LaunchPlan plan = DockAppLauncher::parseExecCommand(command);
    if (!plan.isValid()) {
        qWarning() << "AgildoDock: launchAppWithUrls ignorou comando inválido:" << command;
        return;
    }
    QStringList args = plan.arguments;
    args.append(targets);

    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.remove(QStringLiteral("QT_WAYLAND_SHELL_INTEGRATION"));
    if (!DockAppLauncher::startDetachedInAppScope(plan.program, args, QString(), env, command)) {
        qWarning() << "AgildoDock: falha ao iniciar" << plan.program << "com alvos:" << targets;
    }
}

bool TaskBackend::launchCustomCommand(const QString &command)
{
    QString reason;
    if (!DockAppLauncher::isValidCustomCommand(command, &reason)) {
        qWarning() << "AgildoDock: comando personalizado rejeitado:" << command << "—" << reason;
        return false;
    }
    const DockAppLauncher::LaunchPlan plan = DockAppLauncher::parseExecCommand(command);
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.remove(QStringLiteral("QT_WAYLAND_SHELL_INTEGRATION"));
    if (!DockAppLauncher::startDetachedInAppScope(plan.program, plan.arguments, QString(), env, command)) {
        qWarning() << "AgildoDock: falha ao executar comando personalizado:" << plan.program << plan.arguments;
        return false;
    }
    return true;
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
        const bool requestedDownloads =
            dirPath.isEmpty() || folderPathOrCmd.trimmed().endsWith(QLatin1String("downloads"), Qt::CaseInsensitive) ||
            folderPathOrCmd.trimmed().endsWith(QLatin1String("downloads\""), Qt::CaseInsensitive);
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
    const QFileInfoList entries = dir.entryInfoList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot, QDir::Time);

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
            return TaskBackend::tr("agora");
        }
        if (secs < 3600) {
            return QString::number(secs / 60) + QStringLiteral(" min");
        }
        if (secs < 86400) {
            return QString::number(secs / 3600) + QStringLiteral(" h");
        }
        if (secs < 172800) {
            return TaskBackend::tr("ontem");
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
        const QMimeType mime =
            isDir ? QMimeType() : mimeDb.mimeTypeForFile(fi.absoluteFilePath(), QMimeDatabase::MatchExtension);
        const QString iconName =
            isDir ? QStringLiteral("folder")
                  : (mime.iconName().isEmpty() ? QStringLiteral("application-octet-stream") : mime.iconName());
        const bool isImage = !isDir && mime.name().startsWith(QLatin1String("image/")) && fi.size() > 0 &&
                             fi.size() <= (15LL * 1024 * 1024);

        QVariantMap item;
        item.insert(QStringLiteral("name"), fi.fileName());
        item.insert(QStringLiteral("path"), fi.absoluteFilePath());
        item.insert(QStringLiteral("url"), QUrl::fromLocalFile(fi.absoluteFilePath()).toString());
        item.insert(QStringLiteral("iconName"), iconName);
        item.insert(QStringLiteral("isDir"), isDir);
        item.insert(QStringLiteral("isImage"), isImage);
        item.insert(QStringLiteral("sizeText"), isDir ? tr("Pasta") : formatBytes(fi.size()));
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

void TaskBackend::minimizeApp(const QString &command)
{
    DockAppLauncher(this).minimizeApp(command);
}

QVariantMap TaskBackend::parseDropInfo(const QString &urlStr)
{
    return parseDesktopDropUrlStatic(urlStr);
}

static bool recentMatchesCommand(const QString &command, const QString &href, const QString &title)
{
    const QString cmdLower = command.toLower();
    const QString hrefLower = href.toLower();
    const QString titleLower = title.toLower();

    if (cmdLower.contains(QStringLiteral("dolphin")) || cmdLower.contains(QStringLiteral("org.kde.dolphin"))) {
        return hrefLower.startsWith(QStringLiteral("file:"));
    }
    if (cmdLower.contains(QStringLiteral("firefox")) || cmdLower.contains(QStringLiteral("chrom")) ||
        cmdLower.contains(QStringLiteral("zen")) || cmdLower.contains(QStringLiteral("brave"))) {
        return hrefLower.startsWith(QStringLiteral("http:")) || hrefLower.startsWith(QStringLiteral("https:"));
    }
    if (cmdLower.contains(QStringLiteral("kate")) || cmdLower.contains(QStringLiteral("kwrite"))) {
        return hrefLower.endsWith(QStringLiteral(".txt")) || hrefLower.endsWith(QStringLiteral(".md")) ||
               titleLower.contains(QStringLiteral(".txt")) || titleLower.contains(QStringLiteral(".md"));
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
                item.insert(QStringLiteral("label"),
                            currentTitle.isEmpty() ? QUrl(currentHref).fileName() : currentTitle);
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

void TaskBackend::setupApplicationsWatcher()
{
    // O loadKnownApps() so' corria uma vez, no arranque. Instalar um programa
    // punha o .desktop em /usr/share/applications, mas o menu da doca continuava
    // a servir o cache antigo -- so' um reinicio do processo (e por isso um
    // reboot) o mostrava.
    m_appsWatcher = new QFileSystemWatcher(this);

    // As mesmas pastas que o loadKnownApps() percorre (inclui Flatpak).
    const QStringList dirs = applicationDesktopDirs();
    for (const QString &d : dirs) {
        if (QDir(d).exists()) {
            m_appsWatcher->addPath(d);
        }
    }

    // Debounce. Instalar um pacote escreve varios ficheiros de seguida, e cada
    // um dispara o watcher; sem isto, a varredura das pastas correria uma
    // dezena de vezes por instalacao. 1500 ms chega para o pacman terminar.
    m_appsReloadTimer = new QTimer(this);
    m_appsReloadTimer->setSingleShot(true);
    m_appsReloadTimer->setInterval(1500);
    connect(m_appsReloadTimer, &QTimer::timeout, this, [this]() {
        loadKnownAppsAsync(true);

        // O QFileSystemWatcher larga um caminho quando o diretorio e'
        // substituido em vez de alterado -- coisa que gestores de pacotes
        // fazem. Sem voltar a adicionar, o watcher ia-se calando com o tempo.
        const QStringList watchDirs = applicationDesktopDirs();
        const QStringList watched = m_appsWatcher->directories();
        for (const QString &d : watchDirs) {
            if (!watched.contains(d) && QDir(d).exists()) {
                m_appsWatcher->addPath(d);
            }
        }
    });

    connect(m_appsWatcher, &QFileSystemWatcher::directoryChanged, this, [this]() { m_appsReloadTimer->start(); });
}
