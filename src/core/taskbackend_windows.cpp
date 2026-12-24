#include "taskbackend.h"
#include "dock_app_launcher.h"
#include "dock_browser_utils.h"
#include "dock_hyprland_helper.h"
#include "dock_hyprland_ipc_p.h"
#include "dock_process_scanner.h"
#include "dock_window_management.h"
#include "plasma_wayland_manager.h"

#include <QDateTime>
#include <QGuiApplication>
#include <QMetaObject>
#include <QMutex>
#include <QMutexLocker>
#include <QPointer>
#include <QQuickWindow>
#include <QScreen>
#include <QTimer>
#include <QtConcurrent/QtConcurrentRun>
#include <dirent.h>
#include <utility>

namespace
{
constexpr int kWindowsUpdatedCoalesceMs = 45;
constexpr int kWindowCountCacheTtlMs = 2500;

struct WindowCountCacheEntry {
    int count = 0;
    qint64 timestampMs = 0;
};
static QHash<QString, WindowCountCacheEntry> s_windowCountCache;
static QMutex s_windowCountCacheMutex;

static bool isLactCommand(const QString &cmd)
{
    return DockProcessScanner::commandExecBasename(cmd) == QLatin1String("lact");
}

static bool titleLooksLikeDownloads(QStringView titleLower)
{
    const QString t = titleLower.toString();
    return t.contains(QStringLiteral("download"))        // EN / PT / DE
           || t.contains(QStringLiteral("transfer"))     // PT "Transferências"
           || t.contains(QStringLiteral("télécharg"))    // FR "Téléchargements"
           || t.contains(QStringLiteral("descargas"))    // ES
           || t.contains(QStringLiteral("scaricati"))    // IT
           || t.contains(QStringLiteral("scarica"))      // IT alternativo
           || t.contains(QStringLiteral("herunterlad")); // DE "Herunterladen"
}

static bool titleLooksLikeTrash(QStringView titleLower)
{
    const QString t = titleLower.toString();
    return t.contains(QStringLiteral("trash"))         // EN
           || t.contains(QStringLiteral("lixeira"))    // PT-BR
           || t.contains(QStringLiteral("reciclagem")) // PT-PT
           || t.contains(QStringLiteral("papierkorb")) // DE
           || t.contains(QStringLiteral("corbeille"))  // FR
           || t.contains(QStringLiteral("papelera"))   // ES
           || t.contains(QStringLiteral("cestino"));   // IT
}

static bool activeDolphinMatchesScopedTarget(const QString &commandLower, QStringView activeClassLower,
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

/*!
 * O compositor avisou que as janelas mudaram (ver DockHyprlandEventListener).
 *
 * A releitura de `hyprctl clients -j` e' bloqueante, por isso corre numa
 * thread secundaria: quando o QML perguntar se a app esta' aberta ou em foco,
 * encontra a cache ja' quente em vez de pagar o processo na thread da GUI.
 */
void TaskBackend::notifyExternalWindowsChanged()
{
    runExternalWindowsRefresh(false);
}

void TaskBackend::runExternalWindowsRefresh(bool isSettleRetry)
{
    // Rajadas sao normais (abrir uma app dispara openwindow + activewindow +
    // movewindow). Uma releitura de cada vez basta: as seguintes encontrariam
    // o mesmo estado.
    if (m_externalWindowRefreshRunning) {
        m_externalWindowRefreshQueued = true;
        return;
    }
    m_externalWindowRefreshQueued = false;
    m_externalWindowRefreshRunning = true;

    QPointer<TaskBackend> guard = this;
    (void)QtConcurrent::run([guard, isSettleRetry]() {
        DockHyprlandHelper::refreshClientsCache();
        TaskBackend *self = guard.data();
        if (!self) {
            return;
        }
        QMetaObject::invokeMethod(self, [guard, isSettleRetry]() {
            TaskBackend *alvo = guard.data();
            if (!alvo) {
                return;
            }
            alvo->m_externalWindowRefreshRunning = false;
            const bool rerun = alvo->m_externalWindowRefreshQueued;
            alvo->m_externalWindowRefreshQueued = false;
            alvo->pollActiveForegroundHints();
            alvo->emitWindowsUpdatedCoalesced();
            if (rerun) {
                alvo->runExternalWindowsRefresh(false);
            } else if (!isSettleRetry && !alvo->m_externalWindowSettlePending &&
                       DockHyprlandHelper::hasUnsettledActiveWorkspaceClient()) {
                alvo->m_externalWindowSettlePending = true;
                QTimer::singleShot(120, alvo, [guard]() {
                    if (TaskBackend *retry = guard.data()) {
                        retry->m_externalWindowSettlePending = false;
                        retry->runExternalWindowsRefresh(true);
                    }
                });
            }
        });
    });
}

void TaskBackend::emitWindowsUpdatedCoalesced()
{
    if (m_dockWaveAnimating) {
        m_windowsUpdatedDeferredForWave = true;
        return;
    }
    if (m_windowsUpdatedPending) {
        return;
    }
    m_windowsUpdatedPending = true;
    QTimer::singleShot(kWindowsUpdatedCoalesceMs, this, [this]() {
        m_windowsUpdatedPending = false;
        if (m_dockWaveAnimating) {
            m_windowsUpdatedDeferredForWave = true;
            return;
        }
        emit windowsUpdated();
    });
}

bool TaskBackend::isOwnDockSurfaceActive() const
{
    return (m_mainWindow && m_mainWindow->isActive()) || (QGuiApplication::focusWindow() != nullptr);
}

void TaskBackend::syncFromPlasmaWayland()
{
    if (!isPlasmaWaylandNativeActive()) {
        return;
    }
    QScreen *targetScreen =
        (m_mainWindow && m_mainWindow->screen()) ? m_mainWindow->screen() : QGuiApplication::primaryScreen();
    const QRect screenGeom = targetScreen ? targetScreen->geometry() : QRect();

    const PlasmaWindowInfo active = m_waylandManager->activeWindow();
    bool exitedOverview = false;
    if (active.uuid.isEmpty()) {
        if (DockWindowManagement::isKWinOverviewOrWindowViewActive()) {
            m_kwinOverviewWasActive = true;
            if (m_overviewExitTimer && !m_overviewExitTimer->isActive()) {
                m_overviewExitTimer->start();
            }
            return;
        }
        if (m_kwinOverviewWasActive) {
            m_kwinOverviewWasActive = false;
            if (m_overviewExitTimer && m_overviewExitTimer->isActive()) {
                m_overviewExitTimer->stop();
            }
            exitedOverview = true;
        }
    } else if (m_kwinOverviewWasActive) {
        m_kwinOverviewWasActive = false;
        if (m_overviewExitTimer && m_overviewExitTimer->isActive()) {
            m_overviewExitTimer->stop();
        }
        exitedOverview = true;
    }

    const bool fullscreen =
        m_waylandManager->hasFullscreenWindowOnScreen(screenGeom) || (!active.uuid.isEmpty() && active.isFullscreen());
    const bool maximized = fullscreen || m_waylandManager->hasMaximizedWindowOnScreen(screenGeom);

    if (fullscreen != m_activeWindowFullscreen) {
        m_activeWindowFullscreen = fullscreen;
        emit activeWindowFullscreenChanged();
        emit fullscreenOnMonitorChanged();
    }
    if (m_fullscreenBrowserOnMonitor) {
        m_fullscreenBrowserOnMonitor = false;
        emit fullscreenBrowserOnMonitorChanged();
    }
    if (maximized != m_activeWindowMaximized) {
        m_activeWindowMaximized = maximized;
        emit activeWindowMaximizedChanged();
    }

    if (!active.uuid.isEmpty()) {
        if (m_clearLastActiveTimer && m_clearLastActiveTimer->isActive()) {
            m_clearLastActiveTimer->stop();
        }
        const QString nextTitleLower = active.title.toLower();
        const bool titleOrFocusChanged =
            (active.uuid != m_lastActiveWindowUuid) || (nextTitleLower != m_activeAppTitle);
        m_lastActiveWindowUuid = active.uuid;
        m_activeAppClass = active.combinedClassLower();
        m_activeAppTitle = nextTitleLower;
        // Ao restaurar/focar ou mudar de aba/título na janela ativa, marca o snapshot antigo como obsoleto
        // (mantendo a imagem em cache para evitar piscar) para recapturar na próxima minimização.
        if (titleOrFocusChanged && !active.isMinimized()) {
            QMutexLocker locker(&m_thumbCacheMutex);
            m_windowThumbTimestampMs.remove(active.uuid);
        }

        bool covers = maximized || active.isFullscreen() || active.isMaximized();
        if (!covers && active.geometry.isValid() && screenGeom.isValid()) {
            covers =
                DockWindowManagement::activeWindowProbablyCoversWorkArea(active.geometry.size(), screenGeom.size());
        }
        if (covers != m_activeWindowCoversWorkArea) {
            m_activeWindowCoversWorkArea = covers;
            emit activeWindowCoversWorkAreaChanged();
        }
    } else {
        m_activeAppClass.clear();
        m_activeAppTitle.clear();
        if (!m_lastActiveWindowUuid.isEmpty() && !isOwnDockSurfaceActive() && m_clearLastActiveTimer) {
            m_clearLastActiveTimer->start();
        }
        const bool covers = maximized || (isOwnDockSurfaceActive() && !m_lastActiveWindowUuid.isEmpty() &&
                                          m_activeWindowCoversWorkArea);
        if (covers != m_activeWindowCoversWorkArea) {
            m_activeWindowCoversWorkArea = covers;
            emit activeWindowCoversWorkAreaChanged();
        }
    }
    m_windowsUpdatedPending = false;
    emit windowsUpdated();
    if (exitedOverview) {
        emit kwinOverviewExited();
    }
}

void TaskBackend::setFullscreenBrowserClasses(const QString &classesCsv)
{
    const QString trimmed = classesCsv.trimmed();
    if (m_fullscreenBrowserClasses == trimmed) {
        return;
    }
    m_fullscreenBrowserClasses = trimmed;
    m_fullscreenBrowserClassesSet = DockHyprlandHelper::parseBrowserClassList(m_fullscreenBrowserClasses);
    emit fullscreenBrowserClassesChanged();
    if (DockHyprlandHelper::isHyprlandActive()) {
        pollActiveForegroundHints();
    }
}

void TaskBackend::pollActiveForegroundHints()
{
    if (DockHyprlandHelper::isHyprlandActive()) {
        QScreen *targetScreen =
            (m_mainWindow && m_mainWindow->screen()) ? m_mainWindow->screen() : QGuiApplication::primaryScreen();
        const QRect screenGeom = targetScreen ? targetScreen->geometry() : QRect();
        const HyprClient active = DockHyprlandHelper::getActiveWindow();
        const bool activeOnTargetScreen =
            !screenGeom.isValid() || active.geometry.isEmpty() ||
            DockWindowManagement::windowBelongsToScreen(active.geometry, screenGeom);
        const bool fullscreen =
            (active.fullscreen && activeOnTargetScreen) || DockHyprlandHelper::hasFullscreenWindowOnScreen(screenGeom);
        const bool fullscreenBrowser =
            fullscreen &&
            DockHyprlandHelper::hasFullscreenBrowserOnlyOnScreen(screenGeom, m_fullscreenBrowserClassesSet, active);
        const bool maximized = fullscreen || DockHyprlandHelper::hasMaximizedWindowOnScreen(screenGeom);
        // Atualiza ambas as flags antes de emitir sinais para que o QML jamais observe estado intermediário
        // (evita piscar hide/show ao entrar ou sair de vídeo em tela cheia no navegador).
        const bool fullChanged = (fullscreen != m_activeWindowFullscreen);
        const bool browserChanged = (fullscreenBrowser != m_fullscreenBrowserOnMonitor);
        m_activeWindowFullscreen = fullscreen;
        m_fullscreenBrowserOnMonitor = fullscreenBrowser;
        if (fullChanged) {
            emit activeWindowFullscreenChanged();
            emit fullscreenOnMonitorChanged();
        }
        if (browserChanged) {
            emit fullscreenBrowserOnMonitorChanged();
        }
        if (maximized != m_activeWindowMaximized) {
            m_activeWindowMaximized = maximized;
            emit activeWindowMaximizedChanged();
        }
        bool covers = maximized;
        if (!covers) {
            const int bandPx = qMax(88, m_lastExclusiveZone + 28);
            covers = DockHyprlandHelper::hasWindowIntersectingDockEdge(screenGeom, m_dockEdge, bandPx);
        }
        if (covers != m_activeWindowCoversWorkArea) {
            m_activeWindowCoversWorkArea = covers;
            emit activeWindowCoversWorkAreaChanged();
        }
        // Notifica a barra superior no mesmo ciclo do loop de eventos da doca (cache já aquecida).
        emit foregroundWindowHintsChanged();
        if (!active.address.isEmpty()) {
            const QString clsLower = active.cls.toLower();
            const QString titleLower = active.title.toLower();
            if (m_activeAppClass != clsLower || m_activeAppTitle != titleLower) {
                m_activeAppClass = clsLower;
                m_activeAppTitle = titleLower;
                emitWindowsUpdatedCoalesced();
            }
        } else if (!isOwnDockSurfaceActive() && (!m_activeAppClass.isEmpty() || !m_activeAppTitle.isEmpty())) {
            m_activeAppClass.clear();
            m_activeAppTitle.clear();
            emitWindowsUpdatedCoalesced();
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
            const bool matched =
                (!classLower.isEmpty() &&
                 ((!base.isEmpty() && (classLower.contains(base) || base.contains(classLower))) ||
                  (!wm.isEmpty() && (classLower.contains(wm) || wm.contains(classLower))) ||
                  (!name.isEmpty() && classLower.contains(name)))) ||
                (!titleLower.isEmpty() && !name.isEmpty() && name.size() >= 3 && titleLower.contains(name));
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
        const bool covers =
            DockWindowManagement::activeWindowProbablyCoversWorkArea(windowSize, QSize(sg.width(), sg.height()));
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
                if (alvo->m_runningCmdLines != next) {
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
    return const_cast<TaskBackend *>(this)->appWindowCount(lactCmd) > 0;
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
        return !m_waylandManager->windowUuidsForCommand(command, knownApps).isEmpty();
    }

    // Downloads/Lixeira não devem acender com "qualquer Dolphin" aberto.
    if (isDolphinScopedCommand(cmdLower)) {
        return false;
    }

    // Fallback por /proc (sessões sem protocolo nativo de janelas).
    if (isLactCommand(command)) {
        bool procRunning = false;
        for (const QString &r : std::as_const(m_runningCmdLines)) {
            if (DockProcessScanner::commandMatchesRunningCmdLine(r, command)) {
                procRunning = true;
                break;
            }
        }
        if (!procRunning) {
            return false;
        }
        return lactHasVisibleWindow(command);
    }

    QVariantMap appMap = knownApps.value(command);
    if (appMap.isEmpty()) {
        appMap.insert(QStringLiteral("cmd"), command);
    }
    for (const QString &r : std::as_const(m_runningCmdLines)) {
        if (DockProcessScanner::appMatchesRunningCmdLine(r, appMap)) {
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
        if (!active.uuid.isEmpty()) {
            const QStringList uuids = m_waylandManager->windowUuidsForCommand(command, knownApps);
            return uuids.contains(active.uuid);
        }
        if (!m_lastActiveWindowUuid.isEmpty() &&
            (isOwnDockSurfaceActive() || (m_clearLastActiveTimer && m_clearLastActiveTimer->isActive()))) {
            const QList<PlasmaWindowInfo> wins = m_waylandManager->windowsForCommand(command, knownApps);
            for (const PlasmaWindowInfo &w : wins) {
                if (w.uuid == m_lastActiveWindowUuid && !w.isMinimized()) {
                    return true;
                }
            }
        }
        return false;
    }
    if (m_activeAppClass.trimmed().isEmpty() && m_activeAppTitle.trimmed().isEmpty()) {
        return false;
    }

    const QString cmdLower = command.toLower();
    if (isDolphinScopedCommand(cmdLower)) {
        return activeDolphinMatchesScopedTarget(cmdLower, m_activeAppClass, m_activeAppTitle);
    }

    return DockWindowManagement::commandMatchesForegroundHints(command, m_activeAppClass, m_activeAppTitle, knownApps);
}

bool TaskBackend::isAppDemandingAttention(const QString &command) const
{
    if (command.isEmpty()) {
        return false;
    }
    if (isPlasmaWaylandNativeActive()) {
        return m_waylandManager->commandDemandsAttention(command, knownApps);
    }
    if (DockHyprlandHelper::isHyprlandActive()) {
        return DockHyprlandHelper::isAppDemandingAttention(command, knownApps);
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
            entry.insert(QStringLiteral("workspaceName"), QString());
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
            const bool isMin = c.hidden || (c.workspaceId == DockHyprlandIpc::kMinimizedWorkspace);
            const QString wsName = (!isMin && c.workspaceId > 0) ? QString::number(c.workspaceId) : QString();
            QVariantMap entry;
            entry.insert(QStringLiteral("uuid"), c.address);
            entry.insert(QStringLiteral("title"), c.title.trimmed().isEmpty() ? c.cls : c.title.trimmed());
            entry.insert(QStringLiteral("isActive"), !activeAddr.isEmpty() && c.address == activeAddr);
            entry.insert(QStringLiteral("isMinimized"), isMin);
            entry.insert(QStringLiteral("workspaceName"), wsName);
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

QVariantMap TaskBackend::resolveAppMetadata(const QString &combinedClassLower, const QString &titleLower,
                                            const QString &procCmdLower, const QString &rawAppId) const
{
    QVariantMap out;
    const QString trimmedAppId = rawAppId.trimmed();
    const bool looksLikePwa = trimmedAppId.contains(QLatin1String("crx_"), Qt::CaseInsensitive) ||
                              trimmedAppId.contains(QLatin1String("chrome-"), Qt::CaseInsensitive) ||
                              procCmdLower.contains(QLatin1String("--app-id="), Qt::CaseInsensitive);
    if (!trimmedAppId.isEmpty() && !looksLikePwa) {
        QString key = trimmedAppId.toLower();
        if (key.endsWith(QLatin1String(".desktop"))) {
            key.chop(8);
        }
        QString cmd = m_desktopEntryToCmd.value(key);
        if (cmd.isEmpty()) {
            cmd = m_desktopBasenameToCmd.value(key + QStringLiteral(".desktop"));
        }
        if (cmd.isEmpty()) {
            cmd = m_execBasenameToCmd.value(key);
        }
        if (!cmd.isEmpty() && knownApps.contains(cmd)) {
            const QVariantMap app = knownApps.value(cmd);
            out.insert(QStringLiteral("cmd"), cmd);
            out.insert(QStringLiteral("name"), app.value(QStringLiteral("name")).toString());
            out.insert(QStringLiteral("icon"), app.value(QStringLiteral("icon")).toString());
            return out;
        }
    }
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
    const QString fallbackCmd =
        !trimmedAppId.isEmpty() ? trimmedAppId : combinedClassLower.trimmed().section(QLatin1Char(' '), 0, 0);
    QString fallbackName = fallbackCmd;
    if (fallbackName.contains(QLatin1Char('.'))) {
        fallbackName = fallbackName.section(QLatin1Char('.'), -1);
    }
    if (!fallbackName.isEmpty()) {
        fallbackName[0] = fallbackName[0].toUpper();
    }
    out.insert(QStringLiteral("cmd"), fallbackCmd);
    out.insert(QStringLiteral("name"), fallbackName.isEmpty() ? tr("Janela") : fallbackName);
    out.insert(QStringLiteral("icon"),
               fallbackCmd.isEmpty() ? QStringLiteral("preferences-system-windows") : fallbackCmd.toLower());
    return out;
}

QVariantList TaskBackend::minimizedWindows() const
{
    QVariantList result;

    auto resolveAppMeta = [this](const QString &combinedClsLower, const QString &titleLower,
                                 const QString &procCmdLower, const QString &rawAppId, QString &outCmd,
                                 QString &outName, QString &outIcon) {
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
        outName = rawAppId.isEmpty() ? tr("Janela") : rawAppId;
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
            const bool isMin = c.hidden || (c.workspaceId == DockHyprlandIpc::kMinimizedWorkspace);
            if (!isMin || !c.mapped || c.address.isEmpty()) {
                continue;
            }
            const QVariantMap meta = resolveAppMetadata((c.cls + QLatin1Char(' ') + c.initialClass).toLower(),
                                                        c.title.toLower(), QString(), c.cls);
            const QString cmd = meta.value(QStringLiteral("cmd")).toString();
            const QString name = meta.value(QStringLiteral("name")).toString();
            const QString icon = meta.value(QStringLiteral("icon")).toString();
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

void TaskBackend::clearMinimizedZoneFallbackGeometry()
{
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    if (m_waylandManager) {
        m_waylandManager->clearDefaultMinimizedGeometry();
    }
#endif
}
