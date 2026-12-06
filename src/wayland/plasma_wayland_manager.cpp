#include "plasma_wayland_manager_p.h"
#include "dock_browser_utils.h"
#include "dock_hyprland_helper.h"
#include "dock_process_scanner.h"
#include "dock_window_management.h"

#include <QDebug>
#include <QGuiApplication>
#include <QMutexLocker>
#include <QThread>

#include <algorithm>
#include <utility>

#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
#include <QQuickWindow>
#include <QtGui/qpa/qplatformwindow_p.h>
#endif

namespace
{

using PlasmaWaylandInternal::isManageableWindow;
using PlasmaWaylandInternal::isOwnDockWindow;
using PlasmaWaylandInternal::kStateActive;
using PlasmaWaylandInternal::kStateMinimized;

static bool isDesktopShellWindow(const PlasmaWindowInfo &w)
{
    const QString cls = w.combinedClassLower();
    return cls.contains(QLatin1String("plasmashell")) || cls.contains(QLatin1String("org.kde.plasmashell")) ||
           cls.contains(QLatin1String("kwin")) || cls.contains(QLatin1String("kdesktop")) ||
           cls.contains(QLatin1String("latte-dock"));
}

static bool titleLooksLikeDownloads(QStringView titleLower)
{
    const QString t = titleLower.toString();
    return t.contains(QStringLiteral("download")) || t.contains(QStringLiteral("transfer")) ||
           t.contains(QStringLiteral("télécharg")) || t.contains(QStringLiteral("descargas")) ||
           t.contains(QStringLiteral("scaricati")) || t.contains(QStringLiteral("scarica")) ||
           t.contains(QStringLiteral("herunterlad"));
}

static bool titleLooksLikeTrash(QStringView titleLower)
{
    const QString t = titleLower.toString();
    return t.contains(QStringLiteral("trash")) || t.contains(QStringLiteral("lixeira")) ||
           t.contains(QStringLiteral("reciclagem")) || t.contains(QStringLiteral("papierkorb")) ||
           t.contains(QStringLiteral("corbeille")) || t.contains(QStringLiteral("papelera")) ||
           t.contains(QStringLiteral("cestino"));
}

static bool isDolphinScoped(const QString &cmdLower)
{
    if (!cmdLower.startsWith(QLatin1String("dolphin"))) {
        return false;
    }
    return cmdLower.contains(QLatin1String("trash:/")) || cmdLower.contains(QLatin1String("~/downloads")) ||
           cmdLower.contains(QLatin1String("/downloads"));
}

static bool windowMatchesCommandByClass(const PlasmaWindowInfo &w, const QString &command,
                                        const QHash<QString, QVariantMap> &knownApps)
{
    const QString cmdLower = command.toLower();
    const QString clsLower = w.combinedClassLower();
    const QString titleLower = w.title.toLower();

    if (isDolphinScoped(cmdLower)) {
        if (!clsLower.contains(QLatin1String("dolphin"))) {
            return false;
        }
        return cmdLower.contains(QLatin1String("trash:/")) ? titleLooksLikeTrash(titleLower)
                                                           : titleLooksLikeDownloads(titleLower);
    }

    return DockWindowManagement::commandMatchesForegroundHints(command, clsLower, titleLower, knownApps);
}

static bool windowMatchesCommandByProcess(const PlasmaWindowInfo &w, const QString &command,
                                          const QHash<QString, QVariantMap> &knownApps)
{
    if (w.procCmdlineLower.isEmpty()) {
        return false;
    }
    const QString cmdLower = command.toLower();
    if (isDolphinScoped(cmdLower)) {
        return false;
    }
    const QString execLower = DockBrowserUtils::execBasenameFromCommand(command).toLower();
    if (execLower == QLatin1String("dolphin") || execLower.contains(QLatin1String("dolphin")) ||
        execLower == QLatin1String("lact")) {
        return false;
    }

    QVariantMap appMap = knownApps.value(command);
    if (appMap.isEmpty()) {
        appMap.insert(QStringLiteral("cmd"), command);
    }
    return DockProcessScanner::appMatchesRunningCmdLine(w.procCmdlineLower, appMap);
}

} // namespace

PlasmaWaylandManager *PlasmaWaylandManager::instance()
{
    static PlasmaWaylandManager *s_instance = nullptr;
    if (!s_instance && QGuiApplication::instance()) {
        s_instance = new PlasmaWaylandManager(QGuiApplication::instance());
    }
    return s_instance;
}

PlasmaWaylandManager::PlasmaWaylandManager(QObject *parent) : QObject(parent), d(new Private)
{
    d->q = this;
    d->notifyTimer = new QTimer(this);
    d->notifyTimer->setSingleShot(true);
    d->notifyTimer->setInterval(16);
    connect(d->notifyTimer, &QTimer::timeout, this, [this]() {
        const bool hadUnmap = d->pendingUnmapSignal;
        d->pendingUnmapSignal = false;
        Q_EMIT windowsChanged();
        if (hadUnmap) {
            Q_EMIT windowUnmapped();
        }
    });

#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    // O Hyprland não implementa org_kde_plasma_window_management. Sair aqui
    // poupa roundtrips síncronos no arranque.
    if (DockHyprlandHelper::isHyprlandActive()) {
        return;
    }

    if (auto *waylandApp = qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>()) {
        wl_display *disp = waylandApp->display();
        if (disp) {
            d->display = disp;
            d->registry = wl_display_get_registry(disp);
            wl_registry_add_listener(d->registry, &Private::registry_listener, d);
            // 1º roundtrip: recebe o global e faz bind no window_management.
            wl_display_roundtrip(disp);
            if (d->manager && d->manager->isInitialized()) {
                // 2º roundtrip: recebe lista inicial de janelas e abre proxies.
                wl_display_roundtrip(disp);
                // 3º roundtrip: recebe título/app_id/estado/geometria/initial_state iniciais.
                wl_display_roundtrip(disp);
                d->rebuildSnapshot();
            }
        }
    }
#endif
}

PlasmaWaylandManager::~PlasmaWaylandManager()
{
    if (d) {
        d->shuttingDown = true;
        if (d->notifyTimer) {
            d->notifyTimer->stop();
        }
        for (auto *s : std::as_const(d->activeStreams)) {
            if (s) {
                s->detachOwner();
                s->closeProtocolObject();
            }
        }
        for (auto *w : std::as_const(d->trackedWindows)) {
            if (w) {
                w->detachOwner();
                w->destroyProtocolObject();
            }
        }
        for (auto *desk : std::as_const(d->trackedDesktops)) {
            if (desk) {
                desk->detachOwner();
            }
        }
        for (auto &c : d->activeCollectors) {
            if (c) {
                c->detachOwner();
            }
        }
        if (d->manager) {
            d->manager->detachOwner();
        }
        if (d->virtualDesktopManager) {
            d->virtualDesktopManager->detachOwner();
        }
        d->flushDisplay();
        d->flushRetiredObjects();
        qDeleteAll(d->activeStreams);
        d->activeStreams.clear();
        d->screencast.reset();
        qDeleteAll(d->trackedDesktops);
        d->trackedDesktops.clear();
        d->virtualDesktopManager.reset();
        d->activeCollectors.clear();
        qDeleteAll(d->trackedWindows);
        d->trackedWindows.clear();
        d->manager.reset();
        if (d->registry) {
            wl_registry_destroy(d->registry);
            d->registry = nullptr;
        }
        d->flushDisplay();
        delete d;
        d = nullptr;
    }
}

bool PlasmaWaylandManager::isAvailable() const
{
    return d && d->manager && d->manager->isInitialized();
}

bool PlasmaWaylandManager::isScreencastAvailable() const
{
    return d && d->screencast && d->screencast->isInitialized();
}

bool PlasmaWaylandManager::filterByCurrentDesktop() const
{
    if (!d) {
        return false;
    }
    QMutexLocker locker(&d->snapshotMutex);
    return d->filterCurrentDesktopSnapshot;
}

void PlasmaWaylandManager::setFilterByCurrentDesktop(bool enabled)
{
    if (!d) {
        return;
    }
    if (d->filterCurrentDesktop == enabled) {
        return;
    }
    d->filterCurrentDesktop = enabled;
    d->scheduleNotify(false);
}

QVariantList PlasmaWaylandManager::virtualDesktops() const
{
    if (!d) {
        return {};
    }
    QMutexLocker locker(&d->snapshotMutex);
    return d->virtualDesktopsSnapshot;
}

void PlasmaWaylandManager::activateVirtualDesktop(const QString &desktopId)
{
    if (!d || desktopId.isEmpty()) {
        return;
    }
    if (QThread::currentThread() != thread()) {
        QMetaObject::invokeMethod(
            this, [this, desktopId]() { activateVirtualDesktop(desktopId); }, Qt::QueuedConnection);
        return;
    }
    auto it = d->trackedDesktops.constFind(desktopId);
    if (it != d->trackedDesktops.cend() && it.value() && it.value()->isInitialized()) {
        it.value()->request_activate();
        d->flushDisplay();
    }
}

QList<PlasmaWindowInfo> PlasmaWaylandManager::windows() const
{
    if (!d) {
        return {};
    }
    QMutexLocker locker(&d->snapshotMutex);
    return d->windowsSnapshot;
}

QList<PlasmaWindowInfo> PlasmaWaylandManager::manageableWindows() const
{
    if (!d) {
        return {};
    }
    QList<PlasmaWindowInfo> snap;
    QStringList creationOrder;
    QSet<QString> activeDesk;
    bool filterDesk = false;
    {
        QMutexLocker locker(&d->snapshotMutex);
        snap = d->windowsSnapshot;
        creationOrder = d->windowCreationOrderSnapshot;
        activeDesk = d->activeDesktopIdsSnapshot;
        filterDesk = d->filterCurrentDesktopSnapshot;
    }

    QList<PlasmaWindowInfo> result;
    result.reserve(snap.size());
    for (const PlasmaWindowInfo &w : std::as_const(snap)) {
        if (isManageableWindow(w) && !isDesktopShellWindow(w) &&
            Private::windowOnCurrentDesktop(w, filterDesk, activeDesk)) {
            result.append(w);
        }
    }

    if (result.size() > 1) {
        QHash<QString, int> rank;
        rank.reserve(creationOrder.size());
        for (int i = 0; i < creationOrder.size(); ++i) {
            rank.insert(creationOrder.at(i), i);
        }
        std::sort(result.begin(), result.end(), [&rank](const PlasmaWindowInfo &a, const PlasmaWindowInfo &b) {
            const int ra = rank.value(a.uuid, 999999);
            const int rb = rank.value(b.uuid, 999999);
            if (ra != rb) {
                return ra < rb;
            }
            return a.uuid < b.uuid;
        });
    }
    return result;
}

bool PlasmaWaylandManager::windowMatchesCommand(const PlasmaWindowInfo &w, const QString &command,
                                                const QHash<QString, QVariantMap> &knownApps) const
{
    if (command.isEmpty()) {
        return false;
    }
    return windowMatchesCommandByClass(w, command, knownApps) || windowMatchesCommandByProcess(w, command, knownApps);
}

QList<PlasmaWindowInfo> PlasmaWaylandManager::minimizedWindows() const
{
    if (!d) {
        return {};
    }
    QList<PlasmaWindowInfo> snap;
    QStringList minOrder;
    QSet<QString> activeDesk;
    bool filterDesk = false;
    {
        QMutexLocker locker(&d->snapshotMutex);
        snap = d->windowsSnapshot;
        minOrder = d->minimizedOrderSnapshot;
        activeDesk = d->activeDesktopIdsSnapshot;
        filterDesk = d->filterCurrentDesktopSnapshot;
    }

    QList<PlasmaWindowInfo> result;
    for (const PlasmaWindowInfo &w : std::as_const(snap)) {
        if (isManageableWindow(w) && w.isMinimized() && Private::windowOnCurrentDesktop(w, filterDesk, activeDesk)) {
            result.append(w);
        }
    }

    if (result.size() > 1) {
        QHash<QString, int> rank;
        rank.reserve(minOrder.size());
        for (int i = 0; i < minOrder.size(); ++i) {
            rank.insert(minOrder.at(i), i);
        }
        std::sort(result.begin(), result.end(), [&rank](const PlasmaWindowInfo &a, const PlasmaWindowInfo &b) {
            const int ra = rank.value(a.uuid, 999999);
            const int rb = rank.value(b.uuid, 999999);
            if (ra != rb) {
                return ra < rb;
            }
            return a.uuid < b.uuid;
        });
    }
    return result;
}

PlasmaWindowInfo PlasmaWaylandManager::activeWindow() const
{
    if (!d) {
        return {};
    }
    QMutexLocker locker(&d->snapshotMutex);
    for (const PlasmaWindowInfo &w : std::as_const(d->windowsSnapshot)) {
        if (isManageableWindow(w) && w.isActive()) {
            return w;
        }
    }
    return {};
}

QList<PlasmaWindowInfo> PlasmaWaylandManager::windowsForCommand(const QString &command,
                                                                const QHash<QString, QVariantMap> &knownApps) const
{
    if (!d || command.isEmpty()) {
        return {};
    }

    QList<PlasmaWindowInfo> snap;
    QStringList order;
    QSet<QString> activeDesk;
    bool filterDesk = false;
    {
        QMutexLocker locker(&d->snapshotMutex);
        snap = d->windowsSnapshot;
        order = d->stackingOrderSnapshot;
        activeDesk = d->activeDesktopIdsSnapshot;
        filterDesk = d->filterCurrentDesktopSnapshot;
    }

    QList<PlasmaWindowInfo> matched;
    for (const PlasmaWindowInfo &w : std::as_const(snap)) {
        if (!isManageableWindow(w) || !Private::windowOnCurrentDesktop(w, filterDesk, activeDesk)) {
            continue;
        }
        if (windowMatchesCommandByClass(w, command, knownApps)) {
            matched.append(w);
        }
    }

    // 2º passe (fallback por cmdline do PID): garante coerência quando o app_id
    // difere do comando .desktop (ex.: wrappers, apps Electron/Proton).
    if (matched.isEmpty()) {
        for (const PlasmaWindowInfo &w : std::as_const(snap)) {
            if (!isManageableWindow(w) || !Private::windowOnCurrentDesktop(w, filterDesk, activeDesk)) {
                continue;
            }
            if (windowMatchesCommandByProcess(w, command, knownApps)) {
                matched.append(w);
            }
        }
    }

    if (matched.isEmpty()) {
        return {};
    }

    // Ordena topo-primeiro (ativa primeiro, depois maior índice na pilha,
    // preferindo janelas principais sobre diálogos transientes).
    QHash<QString, int> rank;
    rank.reserve(order.size());
    for (int i = 0; i < order.size(); ++i) {
        rank.insert(order.at(i), i);
    }

    std::sort(matched.begin(), matched.end(), [&rank](const PlasmaWindowInfo &a, const PlasmaWindowInfo &b) {
        if (a.isActive() != b.isActive()) {
            return a.isActive();
        }
        if (a.hasParent != b.hasParent) {
            return !a.hasParent;
        }
        const int ra = rank.value(a.uuid, -1);
        const int rb = rank.value(b.uuid, -1);
        if (ra != rb) {
            return ra > rb;
        }
        return a.uuid < b.uuid;
    });

    return matched;
}

QStringList PlasmaWaylandManager::windowUuidsForCommand(const QString &command,
                                                        const QHash<QString, QVariantMap> &knownApps) const
{
    const QList<PlasmaWindowInfo> matched = windowsForCommand(command, knownApps);
    QStringList uuids;
    uuids.reserve(matched.size());
    for (const PlasmaWindowInfo &w : matched) {
        uuids.append(w.uuid);
    }
    return uuids;
}

bool PlasmaWaylandManager::commandDemandsAttention(const QString &command,
                                                   const QHash<QString, QVariantMap> &knownApps) const
{
    const QList<PlasmaWindowInfo> matched = windowsForCommand(command, knownApps);
    for (const PlasmaWindowInfo &w : matched) {
        if (w.demandsAttention() && !w.isActive()) {
            return true;
        }
    }
    return false;
}

bool PlasmaWaylandManager::areaCoveredByWindow(const QRect &areaLogical) const
{
    if (!d || areaLogical.isEmpty()) {
        return false;
    }
    QMutexLocker locker(&d->snapshotMutex);
    for (const PlasmaWindowInfo &w : std::as_const(d->windowsSnapshot)) {
        if (!isManageableWindow(w) || w.isMinimized() || w.isShaded() || w.geometry.isEmpty()) {
            continue;
        }
        if (w.geometry.intersects(areaLogical)) {
            return true;
        }
    }
    return false;
}

bool PlasmaWaylandManager::hasFullscreenWindowOnScreen(const QRect &screenGeom) const
{
    if (!d) {
        return false;
    }
    QMutexLocker locker(&d->snapshotMutex);
    for (const PlasmaWindowInfo &w : std::as_const(d->windowsSnapshot)) {
        if (!isManageableWindow(w) || w.isMinimized() || w.isShaded()) {
            continue;
        }
        if (!Private::windowOnCurrentDesktop(w, /*filterEnabled=*/true, d->activeDesktopIdsSnapshot)) {
            continue;
        }
        if (!DockWindowManagement::windowBelongsToScreen(w.geometry, screenGeom)) {
            continue;
        }
        if (w.isFullscreen()) {
            return true;
        }
        // Suporte a jogos / players em tela cheia sem borda (borderless fullscreen) que cobrem 100% do monitor
        // sem definir state_fullscreen — exclui janelas maximizadas normais e o papel de parede do Plasma.
        if (!w.isMaximized() && !isDesktopShellWindow(w) &&
            DockWindowManagement::windowGeometryCoversScreen(w.geometry, screenGeom, 2)) {
            return true;
        }
    }
    return false;
}

bool PlasmaWaylandManager::hasMaximizedWindowOnScreen(const QRect &screenGeom) const
{
    if (!d) {
        return false;
    }
    QMutexLocker locker(&d->snapshotMutex);

    // 1. Verifica primeiro a janela ativa (comportamento estilo macOS):
    //    - Se a janela em foco está maximizada ou em tela cheia neste monitor -> oculta barra/dock.
    //    - Se a janela em foco é um diálogo filho (hasParent) -> preserva estado caso haja janela maximizada no monitor.
    //    - Se a janela em foco é flutuante normal (não maximizada, sem pai) -> NÃO oculta (devolve barra/dock ao focar janela solta).
    bool foundActive = false;
    bool activeIsChildDialog = false;
    bool desktopShellActive = false;
    for (const PlasmaWindowInfo &w : std::as_const(d->windowsSnapshot)) {
        if (!w.initialStateDone || !w.isActive() || w.isMinimized() || w.isShaded()) {
            continue;
        }
        if (isDesktopShellWindow(w)) {
            desktopShellActive = true;
            continue;
        }
        if (!isManageableWindow(w)) {
            continue;
        }
        foundActive = true;
        if (w.hasParent) {
            activeIsChildDialog = true;
            break;
        }
        if (!Private::windowOnCurrentDesktop(w, /*filterEnabled=*/true, d->activeDesktopIdsSnapshot)) {
            return false;
        }
        if (!DockWindowManagement::windowBelongsToScreen(w.geometry, screenGeom)) {
            return false;
        }
        return w.isMaximized() || w.isFullscreen();
    }

    if (!foundActive && desktopShellActive) {
        return false;
    }

    // Diálogo filho ativo (ex.: "Renomear" / "Excluir" dentro do Dolphin maximizado) ou foco em superfície LayerShell
    // (Menu de Aplicativos, popups da doca/barra, KRunner): mantém oculto se existir janela maximizada visível
    // neste monitor e desktop.
    if (!foundActive || activeIsChildDialog) {
        for (const PlasmaWindowInfo &w : std::as_const(d->windowsSnapshot)) {
            if (!isManageableWindow(w) || w.isMinimized() || w.isShaded() || isDesktopShellWindow(w)) {
                continue;
            }
            if (!Private::windowOnCurrentDesktop(w, /*filterEnabled=*/true, d->activeDesktopIdsSnapshot)) {
                continue;
            }
            if (!DockWindowManagement::windowBelongsToScreen(w.geometry, screenGeom)) {
                continue;
            }
            if (w.isMaximized() || w.isFullscreen()) {
                return true;
            }
        }
    }
    return false;
}

bool PlasmaWaylandManager::isWindowActive(const QString &uuid) const
{
    if (!d || uuid.isEmpty()) {
        return false;
    }
    QMutexLocker locker(&d->snapshotMutex);
    for (const PlasmaWindowInfo &w : std::as_const(d->windowsSnapshot)) {
        if (w.uuid == uuid) {
            return w.isActive();
        }
    }
    return false;
}

bool PlasmaWaylandManager::activateWindow(const QString &uuid)
{
    if (!isAvailable() || uuid.isEmpty()) {
        return false;
    }
    if (QThread::currentThread() != thread()) {
        QMetaObject::invokeMethod(this, [this, uuid]() { activateWindow(uuid); }, Qt::QueuedConnection);
        return true;
    }

    auto it = d->trackedWindows.find(uuid);
    if (it == d->trackedWindows.end() || !it.value() || !it.value()->isInitialized()) {
        return false;
    }
    // Limpa minimizado e ativa em uma única requisição Wayland.
    it.value()->set_state(kStateMinimized | kStateActive, kStateActive);
    d->flushDisplay();
    return true;
}

bool PlasmaWaylandManager::minimizeWindow(const QString &uuid)
{
    if (!isAvailable() || uuid.isEmpty()) {
        return false;
    }
    if (QThread::currentThread() != thread()) {
        QMetaObject::invokeMethod(this, [this, uuid]() { minimizeWindow(uuid); }, Qt::QueuedConnection);
        return true;
    }

    auto it = d->trackedWindows.find(uuid);
    if (it == d->trackedWindows.end() || !it.value() || !it.value()->isInitialized()) {
        return false;
    }
    it.value()->set_state(kStateMinimized, kStateMinimized);
    d->flushDisplay();
    return true;
}

bool PlasmaWaylandManager::closeWindow(const QString &uuid)
{
    if (!isAvailable() || uuid.isEmpty()) {
        return false;
    }
    if (QThread::currentThread() != thread()) {
        QMetaObject::invokeMethod(this, [this, uuid]() { closeWindow(uuid); }, Qt::QueuedConnection);
        return true;
    }

    auto it = d->trackedWindows.find(uuid);
    if (it == d->trackedWindows.end() || !it.value() || !it.value()->isInitialized()) {
        return false;
    }
    it.value()->close();
    d->flushDisplay();
    return true;
}

void PlasmaWaylandManager::reportIconGeometry(const QString &uuid, int x, int y, int width, int height,
                                              QQuickWindow *dockWindow)
{
    if (!isAvailable() || uuid.isEmpty() || !dockWindow) {
        return;
    }
    if (QThread::currentThread() != thread()) {
        QPointer<QQuickWindow> winGuard = dockWindow;
        QMetaObject::invokeMethod(
            this,
            [this, uuid, x, y, width, height, winGuard]() {
                if (winGuard) {
                    reportIconGeometry(uuid, x, y, width, height, winGuard.data());
                }
            },
            Qt::QueuedConnection);
        return;
    }

#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    auto *waylandWindow = dockWindow->nativeInterface<QNativeInterface::Private::QWaylandWindow>();
    if (!waylandWindow) {
        return;
    }

    wl_surface *surface = waylandWindow->surface();
    if (!surface) {
        return;
    }

    // Reutiliza o proxy já rastreado — evita criar/destruir proxy Wayland a cada clique.
    auto it = d->trackedWindows.find(uuid);
    if (it != d->trackedWindows.end() && it.value() && it.value()->isInitialized()) {
        it.value()->set_minimized_geometry(surface, static_cast<uint32_t>(qMax(0, x)),
                                           static_cast<uint32_t>(qMax(0, y)), static_cast<uint32_t>(qMax(1, width)),
                                           static_cast<uint32_t>(qMax(1, height)));
        d->flushDisplay();
        return;
    }

    // Fallback caso a janela ainda não esteja no mapa local.
    struct ::org_kde_plasma_window *wlWin = d->manager->get_window_by_uuid(uuid);
    if (!wlWin) {
        return;
    }
    org_kde_plasma_window_set_minimized_geometry(
        wlWin, surface, static_cast<uint32_t>(qMax(0, x)), static_cast<uint32_t>(qMax(0, y)),
        static_cast<uint32_t>(qMax(1, width)), static_cast<uint32_t>(qMax(1, height)));
    org_kde_plasma_window_destroy(wlWin);
    d->flushDisplay();
#endif
}

void PlasmaWaylandManager::reportDefaultMinimizedGeometry(int x, int y, int width, int height, QQuickWindow *dockWindow)
{
    if (!isAvailable() || !dockWindow) {
        return;
    }
    if (QThread::currentThread() != thread()) {
        QPointer<QQuickWindow> winGuard = dockWindow;
        QMetaObject::invokeMethod(
            this,
            [this, x, y, width, height, winGuard]() {
                if (winGuard) {
                    reportDefaultMinimizedGeometry(x, y, width, height, winGuard.data());
                }
            },
            Qt::QueuedConnection);
        return;
    }

    d->defaultMinGeomRect = QRect(qMax(0, x), qMax(0, y), qMax(1, width), qMax(1, height));
    d->defaultMinGeomWindow = dockWindow;

#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    auto *waylandWindow = dockWindow->nativeInterface<QNativeInterface::Private::QWaylandWindow>();
    if (!waylandWindow) {
        return;
    }
    wl_surface *surface = waylandWindow->surface();
    if (!surface) {
        return;
    }

    bool anySent = false;
    for (auto it = d->trackedWindows.cbegin(), end = d->trackedWindows.cend(); it != end; ++it) {
        Private::TrackedWindow *tw = it.value();
        if (!tw || !tw->isInitialized() || !isManageableWindow(tw->info) || tw->info.isMinimized()) {
            continue;
        }
        tw->set_minimized_geometry(surface, static_cast<uint32_t>(qMax(0, x)), static_cast<uint32_t>(qMax(0, y)),
                                   static_cast<uint32_t>(qMax(1, width)), static_cast<uint32_t>(qMax(1, height)));
        anySent = true;
    }
    if (anySent) {
        d->flushDisplay();
    }
#endif
}

void PlasmaWaylandManager::clearDefaultMinimizedGeometry()
{
    if (QThread::currentThread() != thread()) {
        QMetaObject::invokeMethod(this, [this]() { clearDefaultMinimizedGeometry(); }, Qt::QueuedConnection);
        return;
    }
    d->defaultMinGeomRect = QRect();
    d->defaultMinGeomWindow.clear();
}

void PlasmaWaylandManager::acquireWindowStream(const QString &uuid)
{
    if (!isScreencastAvailable() || uuid.isEmpty()) {
        return;
    }
    if (QThread::currentThread() != thread()) {
        QMetaObject::invokeMethod(this, [this, uuid]() { acquireWindowStream(uuid); }, Qt::QueuedConnection);
        return;
    }

    auto it = d->activeStreams.find(uuid);
    if (it != d->activeStreams.end() && it.value()) {
        it.value()->refCount++;
        if (it.value()->ready) {
            Q_EMIT windowStreamReady(uuid, it.value()->nodeId, it.value()->objectSerial);
        }
        return;
    }

    struct ::zkde_screencast_stream_unstable_v1 *rawObj =
        d->screencast->stream_window(uuid, QtWayland::zkde_screencast_unstable_v1::pointer_hidden);
    if (!rawObj) {
        return;
    }
    d->activeStreams.insert(uuid, new Private::ScreencastStream(d, uuid, rawObj));
    d->flushDisplay();
}

void PlasmaWaylandManager::releaseWindowStream(const QString &uuid)
{
    if (!d || uuid.isEmpty()) {
        return;
    }
    if (QThread::currentThread() != thread()) {
        QMetaObject::invokeMethod(this, [this, uuid]() { releaseWindowStream(uuid); }, Qt::QueuedConnection);
        return;
    }

    auto it = d->activeStreams.find(uuid);
    if (it == d->activeStreams.end() || !it.value()) {
        return;
    }
    it.value()->refCount--;
    if (it.value()->refCount <= 0) {
        d->closeStreamImmediate(uuid, false);
    }
}

void PlasmaWaylandManager::releaseAllWindowStreams()
{
    if (!d) {
        return;
    }
    if (QThread::currentThread() != thread()) {
        QMetaObject::invokeMethod(this, [this]() { releaseAllWindowStreams(); }, Qt::QueuedConnection);
        return;
    }

    const QStringList keys = d->activeStreams.keys();
    for (const QString &uuid : keys) {
        d->closeStreamImmediate(uuid, false);
    }
}

QVariantMap PlasmaWaylandManager::windowStreamInfo(const QString &uuid) const
{
    QVariantMap out;
    if (!d || uuid.isEmpty()) {
        return out;
    }
    auto it = d->activeStreams.constFind(uuid);
    if (it == d->activeStreams.cend() || !it.value()) {
        return out;
    }
    out.insert(QStringLiteral("nodeId"), it.value()->nodeId);
    out.insert(QStringLiteral("objectSerial"), it.value()->objectSerial);
    out.insert(QStringLiteral("ready"), it.value()->ready);
    return out;
}
