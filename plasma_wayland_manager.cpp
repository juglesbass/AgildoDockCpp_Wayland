#include "plasma_wayland_manager.h"
#include "dock_browser_utils.h"
#include "dock_hyprland_helper.h"
#include "dock_process_scanner.h"
#include "dock_window_management.h"

#include <QDebug>
#include <QGuiApplication>
#include <QMetaObject>
#include <QMutex>
#include <QMutexLocker>
#include <QPointer>
#include <QThread>
#include <QTimer>
#include <wayland-client.h>

#include <algorithm>
#include <memory>
#include <vector>

#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
#include <QtGui/QWindow>
#include <QtGui/qpa/qplatformwindow_p.h>
#endif

// Generated Wayland bindings
#include "qwayland-plasma-window-management.h"
#include "wayland-plasma-window-management-client-protocol.h"

namespace {

constexpr quint32 kStateActive = QtWayland::org_kde_plasma_window_management::state_active;
constexpr quint32 kStateMinimized = QtWayland::org_kde_plasma_window_management::state_minimized;

static bool isOwnDockWindow(const PlasmaWindowInfo &w)
{
    const QString cls = w.combinedClassLower();
    return cls.contains(QLatin1String("agildodock"));
}

static bool isManageableWindow(const PlasmaWindowInfo &w)
{
    if (!w.initialStateDone || w.skipTaskbar() || isOwnDockWindow(w)) {
        return false;
    }
    return true;
}

static bool titleLooksLikeDownloads(QStringView titleLower)
{
    const QString t = titleLower.toString();
    return t.contains(QStringLiteral("download"))
        || t.contains(QStringLiteral("transfer"))
        || t.contains(QStringLiteral("télécharg"))
        || t.contains(QStringLiteral("descargas"))
        || t.contains(QStringLiteral("scaricati"))
        || t.contains(QStringLiteral("scarica"))
        || t.contains(QStringLiteral("herunterlad"));
}

static bool titleLooksLikeTrash(QStringView titleLower)
{
    const QString t = titleLower.toString();
    return t.contains(QStringLiteral("trash"))
        || t.contains(QStringLiteral("lixeira"))
        || t.contains(QStringLiteral("reciclagem"))
        || t.contains(QStringLiteral("papierkorb"))
        || t.contains(QStringLiteral("corbeille"))
        || t.contains(QStringLiteral("papelera"))
        || t.contains(QStringLiteral("cestino"));
}

static bool isDolphinScoped(const QString &cmdLower)
{
    if (!cmdLower.startsWith(QLatin1String("dolphin"))) {
        return false;
    }
    return cmdLower.contains(QLatin1String("trash:/"))
        || cmdLower.contains(QLatin1String("~/downloads"))
        || cmdLower.contains(QLatin1String("/downloads"));
}

static bool windowMatchesCommandByClass(const PlasmaWindowInfo &w,
                                        const QString &command,
                                        const QHash<QString, QVariantMap> &knownApps)
{
    const QString cmdLower = command.toLower();
    const QString clsLower = w.combinedClassLower();
    const QString titleLower = w.title.toLower();

    if (isDolphinScoped(cmdLower)) {
        if (!clsLower.contains(QLatin1String("dolphin"))) {
            return false;
        }
        return cmdLower.contains(QLatin1String("trash:/"))
            ? titleLooksLikeTrash(titleLower)
            : titleLooksLikeDownloads(titleLower);
    }

    return DockWindowManagement::commandMatchesForegroundHints(command, clsLower, titleLower, knownApps);
}

static bool windowMatchesCommandByProcess(const PlasmaWindowInfo &w,
                                          const QString &command,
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
    if (execLower == QLatin1String("dolphin") || execLower.contains(QLatin1String("dolphin"))
        || execLower == QLatin1String("lact")) {
        return false;
    }

    QVariantMap appMap = knownApps.value(command);
    if (appMap.isEmpty()) {
        appMap.insert(QStringLiteral("cmd"), command);
    }
    return DockProcessScanner::appMatchesRunningCmdLine(w.procCmdlineLower, appMap);
}

} // namespace

struct PlasmaWaylandManager::Private {
    class TrackedWindow;
    class StackingOrderCollector;
    class WindowManagement;

    PlasmaWaylandManager *q = nullptr;
    wl_display *display = nullptr;
    wl_registry *registry = nullptr;
    std::unique_ptr<WindowManagement> manager;
    quint32 boundVersion = 0;

    QHash<QString, TrackedWindow *> trackedWindows;
    std::vector<std::unique_ptr<StackingOrderCollector>> activeCollectors;
    QStringList stackingOrder;

    mutable QMutex snapshotMutex;
    QList<PlasmaWindowInfo> windowsSnapshot;
    QStringList stackingOrderSnapshot;

    QTimer *notifyTimer = nullptr;
    bool pendingUnmapSignal = false;

    void flushDisplay() const
    {
        if (display) {
            wl_display_flush(display);
        }
    }

    void rebuildSnapshot()
    {
        QList<PlasmaWindowInfo> list;
        list.reserve(trackedWindows.size());
        for (auto it = trackedWindows.cbegin(), end = trackedWindows.cend(); it != end; ++it) {
            if (it.value()) {
                list.append(it.value()->info);
            }
        }
        QMutexLocker locker(&snapshotMutex);
        windowsSnapshot = std::move(list);
        stackingOrderSnapshot = stackingOrder;
    }

    void scheduleNotify(bool unmapped)
    {
        rebuildSnapshot();
        if (unmapped) {
            pendingUnmapSignal = true;
        }
        if (notifyTimer && !notifyTimer->isActive()) {
            notifyTimer->start();
        }
    }

    void removeTrackedWindow(const QString &uuid)
    {
        auto it = trackedWindows.find(uuid);
        if (it == trackedWindows.end()) {
            return;
        }
        TrackedWindow *raw = it.value();
        trackedWindows.erase(it);
        stackingOrder.removeAll(uuid);
        scheduleNotify(true);

        // Destrói após sair do callback Wayland atual para evitar use-after-free.
        QMetaObject::invokeMethod(q, [raw]() { delete raw; }, Qt::QueuedConnection);
    }

    void setStackingOrder(const QStringList &order)
    {
        if (stackingOrder == order) {
            return;
        }
        stackingOrder = order;
        scheduleNotify(false);
    }

    void removeCollector(StackingOrderCollector *collector)
    {
        for (auto it = activeCollectors.begin(); it != activeCollectors.end(); ++it) {
            if (it->get() == collector) {
                StackingOrderCollector *raw = it->release();
                activeCollectors.erase(it);
                QMetaObject::invokeMethod(q, [raw]() { delete raw; }, Qt::QueuedConnection);
                return;
            }
        }
    }

    class TrackedWindow final : public QtWayland::org_kde_plasma_window {
    public:
        TrackedWindow(Private *owner, const QString &uuid, struct ::org_kde_plasma_window *obj)
            : QtWayland::org_kde_plasma_window(obj)
            , m_owner(owner)
        {
            info.uuid = uuid;
        }

        ~TrackedWindow() override
        {
            destroyProtocolObject();
        }

        void destroyProtocolObject()
        {
            if (!m_destroyed && isInitialized()) {
                m_destroyed = true;
                destroy();
            }
        }

        PlasmaWindowInfo info;

    protected:
        void org_kde_plasma_window_title_changed(const QString &title) override
        {
            if (info.title == title) {
                return;
            }
            info.title = title;
            if (info.initialStateDone) {
                m_owner->scheduleNotify(false);
            }
        }

        void org_kde_plasma_window_app_id_changed(const QString &appId) override
        {
            if (info.appId == appId) {
                return;
            }
            info.appId = appId;
            if (info.initialStateDone) {
                m_owner->scheduleNotify(false);
            }
        }

        void org_kde_plasma_window_resource_name_changed(const QString &resName) override
        {
            if (info.resourceName == resName) {
                return;
            }
            info.resourceName = resName;
            if (info.initialStateDone) {
                m_owner->scheduleNotify(false);
            }
        }

        void org_kde_plasma_window_state_changed(uint32_t flags) override
        {
            if (info.state == flags) {
                return;
            }
            info.state = flags;
            if (info.initialStateDone) {
                m_owner->scheduleNotify(false);
            }
        }

        void org_kde_plasma_window_geometry(int32_t x, int32_t y, uint32_t width, uint32_t height) override
        {
            const QRect next(x, y, static_cast<int>(width), static_cast<int>(height));
            if (info.geometry == next) {
                return;
            }
            info.geometry = next;
            if (info.initialStateDone) {
                m_owner->scheduleNotify(false);
            }
        }

        void org_kde_plasma_window_pid_changed(uint32_t pid) override
        {
            if (info.pid == pid) {
                return;
            }
            info.pid = pid;
            if (pid > 0) {
                info.procCmdlineLower = DockProcessScanner::readProcCmdlineFile(
                    QStringLiteral("/proc/%1/cmdline").arg(pid));
            } else {
                info.procCmdlineLower.clear();
            }
            if (info.initialStateDone) {
                m_owner->scheduleNotify(false);
            }
        }

        void org_kde_plasma_window_parent_window(struct ::org_kde_plasma_window *parent) override
        {
            const bool hp = (parent != nullptr);
            if (info.hasParent == hp) {
                return;
            }
            info.hasParent = hp;
            if (info.initialStateDone) {
                m_owner->scheduleNotify(false);
            }
        }

        void org_kde_plasma_window_initial_state() override
        {
            info.initialStateDone = true;
            m_owner->scheduleNotify(false);
        }

        void org_kde_plasma_window_unmapped() override
        {
            destroyProtocolObject();
            m_owner->removeTrackedWindow(info.uuid);
        }

    private:
        Private *m_owner = nullptr;
        bool m_destroyed = false;
    };

    class StackingOrderCollector final : public QtWayland::org_kde_plasma_stacking_order {
    public:
        StackingOrderCollector(Private *owner, struct ::org_kde_plasma_stacking_order *obj)
            : QtWayland::org_kde_plasma_stacking_order(obj)
            , m_owner(owner)
        {
        }

        ~StackingOrderCollector() override
        {
            if (!m_destroyed && isInitialized()) {
                m_destroyed = true;
                org_kde_plasma_stacking_order_destroy(object());
            }
        }

    protected:
        void org_kde_plasma_stacking_order_window(const QString &uuid) override
        {
            if (!uuid.isEmpty()) {
                m_order.append(uuid);
            }
        }

        void org_kde_plasma_stacking_order_done() override
        {
            if (!m_destroyed && isInitialized()) {
                m_destroyed = true;
                org_kde_plasma_stacking_order_destroy(object());
            }
            m_owner->setStackingOrder(m_order);
            m_owner->removeCollector(this);
        }

    private:
        Private *m_owner = nullptr;
        QStringList m_order;
        bool m_destroyed = false;
    };

    class WindowManagement final : public QtWayland::org_kde_plasma_window_management {
    public:
        WindowManagement(Private *owner, struct ::org_kde_plasma_window_management *obj, quint32 ver)
            : QtWayland::org_kde_plasma_window_management(obj)
            , m_owner(owner)
            , m_version(ver)
        {
        }

    protected:
        void org_kde_plasma_window_management_window_with_uuid(uint32_t id, const QString &uuid) override
        {
            Q_UNUSED(id);
            if (uuid.isEmpty() || m_owner->trackedWindows.contains(uuid)) {
                return;
            }
            struct ::org_kde_plasma_window *wlWin = get_window_by_uuid(uuid);
            if (!wlWin) {
                return;
            }
            m_owner->trackedWindows.insert(uuid, new TrackedWindow(m_owner, uuid, wlWin));
        }

        void org_kde_plasma_window_management_window(uint32_t id) override
        {
            // Em versões >= 13 o KWin envia window_with_uuid para cada janela;
            // ignoramos window(id) para não duplicar proxies.
            if (m_version >= 13u) {
                return;
            }
            const QString key = QString::number(id);
            if (m_owner->trackedWindows.contains(key)) {
                return;
            }
            struct ::org_kde_plasma_window *wlWin = get_window(id);
            if (!wlWin) {
                return;
            }
            m_owner->trackedWindows.insert(key, new TrackedWindow(m_owner, key, wlWin));
        }

        void org_kde_plasma_window_management_stacking_order_uuid_changed(const QString &uuids) override
        {
            if (m_version >= 17u) {
                return;
            }
            m_owner->setStackingOrder(uuids.split(QLatin1Char(';'), Qt::SkipEmptyParts));
        }

        void org_kde_plasma_window_management_stacking_order_changed_2() override
        {
            if (m_version < 17u) {
                return;
            }
            struct ::org_kde_plasma_stacking_order *orderObj = get_stacking_order();
            if (!orderObj) {
                return;
            }
            m_owner->activeCollectors.push_back(std::make_unique<StackingOrderCollector>(m_owner, orderObj));
        }

    private:
        Private *m_owner = nullptr;
        quint32 m_version = 0;
    };

    void bindManager(struct ::org_kde_plasma_window_management *obj, quint32 ver)
    {
        boundVersion = ver;
        manager = std::make_unique<WindowManagement>(this, obj, ver);
    }

    static void registry_global(void *data,
                                struct wl_registry *reg,
                                uint32_t name,
                                const char *interface,
                                uint32_t version)
    {
        auto *self = static_cast<PlasmaWaylandManager::Private *>(data);
        if (qstrcmp(interface, org_kde_plasma_window_management_interface.name) == 0) {
            const uint32_t bindVer = qMin(version, 18u);
            auto *obj = static_cast<struct ::org_kde_plasma_window_management *>(
                wl_registry_bind(reg, name, &org_kde_plasma_window_management_interface, bindVer));
            if (obj) {
                self->bindManager(obj, bindVer);
            }
        }
    }

    static void registry_global_remove(void *data, struct wl_registry *reg, uint32_t name)
    {
        Q_UNUSED(data);
        Q_UNUSED(reg);
        Q_UNUSED(name);
    }

    static const struct wl_registry_listener registry_listener;
};

const struct wl_registry_listener PlasmaWaylandManager::Private::registry_listener = {
    PlasmaWaylandManager::Private::registry_global,
    PlasmaWaylandManager::Private::registry_global_remove
};

PlasmaWaylandManager *PlasmaWaylandManager::instance()
{
    static PlasmaWaylandManager *s_instance = nullptr;
    if (!s_instance && QGuiApplication::instance()) {
        s_instance = new PlasmaWaylandManager(QGuiApplication::instance());
    }
    return s_instance;
}

PlasmaWaylandManager::PlasmaWaylandManager(QObject *parent)
    : QObject(parent)
    , d(new Private)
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
        d->activeCollectors.clear();
        qDeleteAll(d->trackedWindows);
        d->trackedWindows.clear();
        d->manager.reset();
        if (d->registry) {
            wl_registry_destroy(d->registry);
            d->registry = nullptr;
        }
        delete d;
        d = nullptr;
    }
}

bool PlasmaWaylandManager::isAvailable() const
{
    return d && d->manager && d->manager->isInitialized();
}

QList<PlasmaWindowInfo> PlasmaWaylandManager::windows() const
{
    if (!d) {
        return {};
    }
    QMutexLocker locker(&d->snapshotMutex);
    return d->windowsSnapshot;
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
    {
        QMutexLocker locker(&d->snapshotMutex);
        snap = d->windowsSnapshot;
        order = d->stackingOrderSnapshot;
    }

    QList<PlasmaWindowInfo> matched;
    for (const PlasmaWindowInfo &w : std::as_const(snap)) {
        if (!isManageableWindow(w)) {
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
            if (!isManageableWindow(w)) {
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

void PlasmaWaylandManager::reportIconGeometry(const QString &uuid, int x, int y, int width, int height, QQuickWindow *dockWindow)
{
    if (!isAvailable() || uuid.isEmpty() || !dockWindow) {
        return;
    }
    if (QThread::currentThread() != thread()) {
        QPointer<QQuickWindow> winGuard = dockWindow;
        QMetaObject::invokeMethod(this, [this, uuid, x, y, width, height, winGuard]() {
            if (winGuard) {
                reportIconGeometry(uuid, x, y, width, height, winGuard.data());
            }
        }, Qt::QueuedConnection);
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
        it.value()->set_minimized_geometry(surface,
                                           static_cast<uint32_t>(qMax(0, x)),
                                           static_cast<uint32_t>(qMax(0, y)),
                                           static_cast<uint32_t>(qMax(1, width)),
                                           static_cast<uint32_t>(qMax(1, height)));
        d->flushDisplay();
        return;
    }

    // Fallback caso a janela ainda não esteja no mapa local.
    struct ::org_kde_plasma_window *wlWin = d->manager->get_window_by_uuid(uuid);
    if (!wlWin) {
        return;
    }
    org_kde_plasma_window_set_minimized_geometry(wlWin,
                                                 surface,
                                                 static_cast<uint32_t>(qMax(0, x)),
                                                 static_cast<uint32_t>(qMax(0, y)),
                                                 static_cast<uint32_t>(qMax(1, width)),
                                                 static_cast<uint32_t>(qMax(1, height)));
    org_kde_plasma_window_destroy(wlWin);
    d->flushDisplay();
#endif
}
