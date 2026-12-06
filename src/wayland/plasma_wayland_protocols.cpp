#include "plasma_wayland_manager_p.h"
#include "dock_process_scanner.h"

#include <QDebug>
#include <QMetaObject>
#include <QMutexLocker>
#include <QPointer>

#include <algorithm>
#include <utility>

#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
#include <QQuickWindow>
#include <QtGui/qpa/qplatformwindow_p.h>
#endif

using PlasmaWaylandInternal::isManageableWindow;

void PlasmaWaylandManager::Private::applyDefaultMinGeomToWindow(TrackedWindow *tw) const
{
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    if (!tw || !tw->isInitialized() || !defaultMinGeomWindow || defaultMinGeomRect.isEmpty()) {
        return;
    }
    if (!isManageableWindow(tw->info) || tw->info.isMinimized()) {
        return;
    }
    auto *waylandWindow = defaultMinGeomWindow->nativeInterface<QNativeInterface::Private::QWaylandWindow>();
    if (!waylandWindow) {
        return;
    }
    wl_surface *surface = waylandWindow->surface();
    if (!surface) {
        return;
    }
    tw->set_minimized_geometry(surface, static_cast<uint32_t>(qMax(0, defaultMinGeomRect.x())),
                               static_cast<uint32_t>(qMax(0, defaultMinGeomRect.y())),
                               static_cast<uint32_t>(qMax(1, defaultMinGeomRect.width())),
                               static_cast<uint32_t>(qMax(1, defaultMinGeomRect.height())));
    flushDisplay();
#else
    Q_UNUSED(tw);
#endif
}

void PlasmaWaylandManager::Private::flushDisplay() const
{
    if (display) {
        wl_display_flush(display);
    }
}

void PlasmaWaylandManager::Private::rebuildSnapshot()
{
    QList<PlasmaWindowInfo> list;
    list.reserve(trackedWindows.size());
    for (auto it = trackedWindows.cbegin(), end = trackedWindows.cend(); it != end; ++it) {
        if (it.value()) {
            list.append(it.value()->info);
        }
    }
    struct DeskEntry {
        QString id;
        QString name;
        uint32_t pos = 0;
        bool active = false;
    };
    QList<DeskEntry> desks;
    desks.reserve(trackedDesktops.size());
    for (auto it = trackedDesktops.cbegin(), end = trackedDesktops.cend(); it != end; ++it) {
        if (it.value()) {
            DeskEntry e;
            e.id = it.value()->desktopId();
            e.name = it.value()->desktopName();
            e.pos = it.value()->desktopPosition();
            e.active = activeDesktopIds.contains(e.id);
            desks.append(e);
        }
    }
    std::sort(desks.begin(), desks.end(), [](const DeskEntry &a, const DeskEntry &b) {
        if (a.pos != b.pos) {
            return a.pos < b.pos;
        }
        return a.id < b.id;
    });
    QVariantList desksList;
    desksList.reserve(desks.size());
    for (int i = 0; i < desks.size(); ++i) {
        const DeskEntry &e = desks.at(i);
        QVariantMap m;
        m.insert(QStringLiteral("id"), e.id);
        m.insert(QStringLiteral("name"), e.name.isEmpty() ? QString::number(i + 1) : e.name);
        m.insert(QStringLiteral("position"), static_cast<int>(e.pos));
        m.insert(QStringLiteral("index"), i + 1);
        m.insert(QStringLiteral("active"), e.active);
        desksList.append(m);
    }

    QMutexLocker locker(&snapshotMutex);
    windowsSnapshot = std::move(list);
    stackingOrderSnapshot = stackingOrder;
    minimizedOrderSnapshot = minimizedOrder;
    windowCreationOrderSnapshot = windowCreationOrder;
    activeDesktopIdsSnapshot = activeDesktopIds;
    virtualDesktopsSnapshot = std::move(desksList);
    filterCurrentDesktopSnapshot = filterCurrentDesktop;
}

bool PlasmaWaylandManager::Private::windowOnCurrentDesktop(const PlasmaWindowInfo &w, bool filterEnabled,
                                                           const QSet<QString> &activeIds)
{
    if (!filterEnabled || activeIds.isEmpty() || w.virtualDesktops.isEmpty()) {
        return true;
    }
    for (const QString &dId : w.virtualDesktops) {
        if (activeIds.contains(dId)) {
            return true;
        }
    }
    return false;
}

void PlasmaWaylandManager::Private::updateMinimizedOrder(const QString &uuid, bool minimized)
{
    if (uuid.isEmpty()) {
        return;
    }
    if (minimized) {
        if (!minimizedOrder.contains(uuid)) {
            minimizedOrder.append(uuid);
        }
    } else {
        minimizedOrder.removeAll(uuid);
    }
}

void PlasmaWaylandManager::Private::scheduleNotify(bool unmapped)
{
    if (shuttingDown) {
        return;
    }
    rebuildSnapshot();
    if (unmapped) {
        pendingUnmapSignal = true;
    }
    if (notifyTimer && !notifyTimer->isActive()) {
        notifyTimer->start();
    }
}

void PlasmaWaylandManager::Private::closeStreamImmediate(const QString &uuid, bool emitClosed)
{
    auto it = activeStreams.find(uuid);
    if (it == activeStreams.end()) {
        return;
    }
    ScreencastStream *raw = it.value();
    activeStreams.erase(it);
    if (raw) {
        retireStream(raw);
        flushDisplay();
    }
    if (emitClosed && !shuttingDown && q) {
        Q_EMIT q->windowStreamClosed(uuid);
    }
}

void PlasmaWaylandManager::Private::removeTrackedWindow(const QString &uuid)
{
    closeStreamImmediate(uuid, true);
    minimizedOrder.removeAll(uuid);
    windowCreationOrder.removeAll(uuid);
    auto it = trackedWindows.find(uuid);
    if (it == trackedWindows.end()) {
        return;
    }
    TrackedWindow *raw = it.value();
    trackedWindows.erase(it);
    stackingOrder.removeAll(uuid);
    if (!shuttingDown && q) {
        scheduleNotify(true);
        Q_EMIT q->windowRemoved(uuid);
    }

    // Mantém posse em retiredWindows até sair do callback Wayland atual (zero vazamento no shutdown).
    retireWindow(raw);
}

void PlasmaWaylandManager::Private::setStackingOrder(const QStringList &order)
{
    if (shuttingDown || stackingOrder == order) {
        return;
    }
    stackingOrder = order;
    scheduleNotify(false);
}

void PlasmaWaylandManager::Private::removeCollector(StackingOrderCollector *collector)
{
    for (auto it = activeCollectors.begin(); it != activeCollectors.end(); ++it) {
        if (it->get() == collector) {
            StackingOrderCollector *raw = it->release();
            activeCollectors.erase(it);
            retireCollector(raw);
            return;
        }
    }
}

void PlasmaWaylandManager::Private::bindManager(struct ::org_kde_plasma_window_management *obj, quint32 ver)
{
    boundVersion = ver;
    manager = std::make_unique<WindowManagement>(this, obj, ver);
}

void PlasmaWaylandManager::Private::bindScreencast(struct ::zkde_screencast_unstable_v1 *obj, quint32 ver)
{
    screencastVersion = ver;
    screencast = std::make_unique<ScreencastManager>(obj);
}

void PlasmaWaylandManager::Private::bindVirtualDesktopManager(struct ::org_kde_plasma_virtual_desktop_management *obj)
{
    virtualDesktopManager = std::make_unique<VirtualDesktopManager>(this, obj);
}

void PlasmaWaylandManager::Private::registry_global(void *data, struct wl_registry *reg, uint32_t name,
                                                    const char *interface, uint32_t version)
{
    auto *self = static_cast<PlasmaWaylandManager::Private *>(data);
    if (qstrcmp(interface, org_kde_plasma_window_management_interface.name) == 0) {
        const uint32_t bindVer = qMin(version, 18u);
        auto *obj = static_cast<struct ::org_kde_plasma_window_management *>(
            wl_registry_bind(reg, name, &org_kde_plasma_window_management_interface, bindVer));
        if (obj) {
            self->bindManager(obj, bindVer);
        }
    } else if (qstrcmp(interface, zkde_screencast_unstable_v1_interface.name) == 0) {
        const uint32_t bindVer = qMin(version, 6u);
        auto *obj = static_cast<struct ::zkde_screencast_unstable_v1 *>(
            wl_registry_bind(reg, name, &zkde_screencast_unstable_v1_interface, bindVer));
        if (obj) {
            self->bindScreencast(obj, bindVer);
        }
    } else if (qstrcmp(interface, org_kde_plasma_virtual_desktop_management_interface.name) == 0) {
        const uint32_t bindVer = qMin(version, 4u);
        auto *obj = static_cast<struct ::org_kde_plasma_virtual_desktop_management *>(
            wl_registry_bind(reg, name, &org_kde_plasma_virtual_desktop_management_interface, bindVer));
        if (obj) {
            self->bindVirtualDesktopManager(obj);
        }
    }
}

void PlasmaWaylandManager::Private::registry_global_remove(void *data, struct wl_registry *reg, uint32_t name)
{
    Q_UNUSED(data);
    Q_UNUSED(reg);
    Q_UNUSED(name);
}

const struct wl_registry_listener PlasmaWaylandManager::Private::registry_listener = {
    PlasmaWaylandManager::Private::registry_global, PlasmaWaylandManager::Private::registry_global_remove};

void PlasmaWaylandManager::Private::scheduleRetireFlush()
{
    if (shuttingDown || retireFlushScheduled || !q) {
        return;
    }
    retireFlushScheduled = true;
    QPointer<PlasmaWaylandManager> guard(q);
    QMetaObject::invokeMethod(
        q,
        [guard]() {
            if (guard && guard->d) {
                guard->d->flushRetiredObjects();
            }
        },
        Qt::QueuedConnection);
}

void PlasmaWaylandManager::Private::flushRetiredObjects()
{
    retireFlushScheduled = false;
    auto streams = std::move(retiredStreams);
    auto windows = std::move(retiredWindows);
    auto desktops = std::move(retiredDesktops);
    auto collectors = std::move(retiredCollectors);
    streams.clear();
    windows.clear();
    desktops.clear();
    collectors.clear();
}

void PlasmaWaylandManager::Private::retireStream(ScreencastStream *raw)
{
    if (!raw) {
        return;
    }
    raw->detachOwner();
    raw->closeProtocolObject();
    retiredStreams.emplace_back(raw);
    scheduleRetireFlush();
}

void PlasmaWaylandManager::Private::retireWindow(TrackedWindow *raw)
{
    if (!raw) {
        return;
    }
    raw->detachOwner();
    raw->destroyProtocolObject();
    retiredWindows.emplace_back(raw);
    scheduleRetireFlush();
}

void PlasmaWaylandManager::Private::retireCollector(StackingOrderCollector *raw)
{
    if (!raw) {
        return;
    }
    raw->detachOwner();
    retiredCollectors.emplace_back(raw);
    scheduleRetireFlush();
}

void PlasmaWaylandManager::Private::retireDesktop(TrackedDesktop *raw)
{
    if (!raw) {
        return;
    }
    raw->detachOwner();
    retiredDesktops.emplace_back(raw);
    scheduleRetireFlush();
}

// ---------------------------------------------------------------------------
// TrackedWindow
// ---------------------------------------------------------------------------

PlasmaWaylandManager::Private::TrackedWindow::TrackedWindow(Private *owner, const QString &uuid,
                                                            struct ::org_kde_plasma_window *obj)
    : QtWayland::org_kde_plasma_window(obj), m_owner(owner)
{
    info.uuid = uuid;
}

PlasmaWaylandManager::Private::TrackedWindow::~TrackedWindow()
{
    destroyProtocolObject();
}

void PlasmaWaylandManager::Private::TrackedWindow::destroyProtocolObject()
{
    if (!m_destroyed && isInitialized()) {
        m_destroyed = true;
        destroy();
    }
}

void PlasmaWaylandManager::Private::TrackedWindow::org_kde_plasma_window_title_changed(const QString &title)
{
    if (!m_owner || m_owner->shuttingDown || info.title == title) {
        return;
    }
    info.title = title;
    if (info.initialStateDone) {
        m_owner->scheduleNotify(false);
    }
}

void PlasmaWaylandManager::Private::TrackedWindow::org_kde_plasma_window_app_id_changed(const QString &appId)
{
    if (!m_owner || m_owner->shuttingDown || info.appId == appId) {
        return;
    }
    info.appId = appId;
    if (info.initialStateDone) {
        m_owner->scheduleNotify(false);
    }
}

void PlasmaWaylandManager::Private::TrackedWindow::org_kde_plasma_window_resource_name_changed(const QString &resName)
{
    if (!m_owner || m_owner->shuttingDown || info.resourceName == resName) {
        return;
    }
    info.resourceName = resName;
    if (info.initialStateDone) {
        m_owner->scheduleNotify(false);
    }
}

void PlasmaWaylandManager::Private::TrackedWindow::org_kde_plasma_window_state_changed(uint32_t flags)
{
    if (!m_owner || m_owner->shuttingDown || info.state == flags) {
        return;
    }
    const bool wasMinimized = info.isMinimized();
    info.state = flags;
    const bool nowMinimized = info.isMinimized();
    if (wasMinimized != nowMinimized) {
        m_owner->updateMinimizedOrder(info.uuid, nowMinimized);
        if (nowMinimized && info.initialStateDone && isManageableWindow(info) && !m_owner->shuttingDown && m_owner->q) {
            Q_EMIT m_owner->q->windowMinimized(info.uuid);
        }
        if (!nowMinimized && info.initialStateDone) {
            m_owner->applyDefaultMinGeomToWindow(this);
        }
    }
    if (info.initialStateDone) {
        m_owner->scheduleNotify(false);
    }
}

void PlasmaWaylandManager::Private::TrackedWindow::org_kde_plasma_window_geometry(int32_t x, int32_t y, uint32_t width,
                                                                                  uint32_t height)
{
    if (!m_owner || m_owner->shuttingDown) {
        return;
    }
    const QRect next(x, y, static_cast<int>(width), static_cast<int>(height));
    if (info.geometry == next) {
        return;
    }
    info.geometry = next;
    if (info.initialStateDone) {
        m_owner->scheduleNotify(false);
    }
}

void PlasmaWaylandManager::Private::TrackedWindow::org_kde_plasma_window_pid_changed(uint32_t pid)
{
    if (!m_owner || m_owner->shuttingDown || info.pid == pid) {
        return;
    }
    info.pid = pid;
    if (pid > 0) {
        info.procCmdlineLower = DockProcessScanner::readProcCmdlineFile(QStringLiteral("/proc/%1/cmdline").arg(pid));
    } else {
        info.procCmdlineLower.clear();
    }
    if (info.initialStateDone) {
        m_owner->scheduleNotify(false);
    }
}

void PlasmaWaylandManager::Private::TrackedWindow::org_kde_plasma_window_parent_window(
    struct ::org_kde_plasma_window *parent)
{
    if (!m_owner || m_owner->shuttingDown) {
        return;
    }
    const bool hp = (parent != nullptr);
    if (info.hasParent == hp) {
        return;
    }
    info.hasParent = hp;
    if (info.initialStateDone) {
        m_owner->scheduleNotify(false);
    }
}

void PlasmaWaylandManager::Private::TrackedWindow::org_kde_plasma_window_virtual_desktop_entered(const QString &id)
{
    if (!m_owner || m_owner->shuttingDown || id.isEmpty() || info.virtualDesktops.contains(id)) {
        return;
    }
    info.virtualDesktops.append(id);
    if (info.initialStateDone) {
        m_owner->scheduleNotify(false);
    }
}

void PlasmaWaylandManager::Private::TrackedWindow::org_kde_plasma_window_virtual_desktop_left(const QString &id)
{
    if (!m_owner || m_owner->shuttingDown) {
        return;
    }
    if (info.virtualDesktops.removeAll(id) > 0 && info.initialStateDone) {
        m_owner->scheduleNotify(false);
    }
}

void PlasmaWaylandManager::Private::TrackedWindow::org_kde_plasma_window_application_menu(const QString &service_name,
                                                                                          const QString &object_path)
{
    if (!m_owner || m_owner->shuttingDown) {
        return;
    }
    if (info.appMenuServiceName == service_name && info.appMenuObjectPath == object_path) {
        return;
    }
    info.appMenuServiceName = service_name;
    info.appMenuObjectPath = object_path;
    if (info.initialStateDone) {
        m_owner->scheduleNotify(false);
    }
}

void PlasmaWaylandManager::Private::TrackedWindow::org_kde_plasma_window_initial_state()
{
    if (!m_owner || m_owner->shuttingDown) {
        return;
    }
    info.initialStateDone = true;
    if (info.isMinimized()) {
        m_owner->updateMinimizedOrder(info.uuid, true);
    } else {
        m_owner->applyDefaultMinGeomToWindow(this);
    }
    m_owner->scheduleNotify(false);
}

void PlasmaWaylandManager::Private::TrackedWindow::org_kde_plasma_window_unmapped()
{
    destroyProtocolObject();
    if (m_owner && !m_owner->shuttingDown) {
        m_owner->removeTrackedWindow(info.uuid);
    }
}

// ---------------------------------------------------------------------------
// StackingOrderCollector & WindowManagement
// ---------------------------------------------------------------------------

PlasmaWaylandManager::Private::StackingOrderCollector::StackingOrderCollector(
    Private *owner, struct ::org_kde_plasma_stacking_order *obj)
    : QtWayland::org_kde_plasma_stacking_order(obj), m_owner(owner)
{
}

PlasmaWaylandManager::Private::StackingOrderCollector::~StackingOrderCollector()
{
    if (!m_destroyed && isInitialized()) {
        m_destroyed = true;
        org_kde_plasma_stacking_order_destroy(object());
    }
}

void PlasmaWaylandManager::Private::StackingOrderCollector::org_kde_plasma_stacking_order_window(const QString &uuid)
{
    if (!m_owner || m_owner->shuttingDown) {
        return;
    }
    if (!uuid.isEmpty()) {
        m_order.append(uuid);
    }
}

void PlasmaWaylandManager::Private::StackingOrderCollector::org_kde_plasma_stacking_order_done()
{
    if (!m_destroyed && isInitialized()) {
        m_destroyed = true;
        org_kde_plasma_stacking_order_destroy(object());
    }
    if (m_owner && !m_owner->shuttingDown) {
        m_owner->setStackingOrder(m_order);
        m_owner->removeCollector(this);
    }
}

PlasmaWaylandManager::Private::WindowManagement::WindowManagement(Private *owner,
                                                                  struct ::org_kde_plasma_window_management *obj,
                                                                  quint32 ver)
    : QtWayland::org_kde_plasma_window_management(obj), m_owner(owner), m_version(ver)
{
}

void PlasmaWaylandManager::Private::WindowManagement::org_kde_plasma_window_management_window_with_uuid(
    uint32_t id, const QString &uuid)
{
    Q_UNUSED(id);
    if (!m_owner || m_owner->shuttingDown || uuid.isEmpty() || m_owner->trackedWindows.contains(uuid)) {
        return;
    }
    struct ::org_kde_plasma_window *wlWin = get_window_by_uuid(uuid);
    if (!wlWin) {
        return;
    }
    if (!m_owner->windowCreationOrder.contains(uuid)) {
        m_owner->windowCreationOrder.append(uuid);
    }
    m_owner->trackedWindows.insert(uuid, new TrackedWindow(m_owner, uuid, wlWin));
}

void PlasmaWaylandManager::Private::WindowManagement::org_kde_plasma_window_management_window(uint32_t id)
{
    if (!m_owner || m_owner->shuttingDown || m_version >= 13u) {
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
    if (!m_owner->windowCreationOrder.contains(key)) {
        m_owner->windowCreationOrder.append(key);
    }
    m_owner->trackedWindows.insert(key, new TrackedWindow(m_owner, key, wlWin));
}

void PlasmaWaylandManager::Private::WindowManagement::org_kde_plasma_window_management_stacking_order_uuid_changed(
    const QString &uuids)
{
    if (!m_owner || m_owner->shuttingDown || m_version >= 17u) {
        return;
    }
    m_owner->setStackingOrder(uuids.split(QLatin1Char(';'), Qt::SkipEmptyParts));
}

void PlasmaWaylandManager::Private::WindowManagement::org_kde_plasma_window_management_stacking_order_changed_2()
{
    if (!m_owner || m_owner->shuttingDown || m_version < 17u) {
        return;
    }
    struct ::org_kde_plasma_stacking_order *orderObj = get_stacking_order();
    if (!orderObj) {
        return;
    }
    m_owner->activeCollectors.push_back(std::make_unique<StackingOrderCollector>(m_owner, orderObj));
}

// ---------------------------------------------------------------------------
// ScreencastStream & ScreencastManager
// ---------------------------------------------------------------------------

PlasmaWaylandManager::Private::ScreencastStream::ScreencastStream(Private *owner, const QString &uuid,
                                                                  struct ::zkde_screencast_stream_unstable_v1 *obj)
    : QtWayland::zkde_screencast_stream_unstable_v1(obj), m_owner(owner), m_uuid(uuid)
{
}

PlasmaWaylandManager::Private::ScreencastStream::~ScreencastStream()
{
    closeProtocolObject();
}

void PlasmaWaylandManager::Private::ScreencastStream::closeProtocolObject()
{
    if (!m_closed && isInitialized()) {
        m_closed = true;
        close();
    }
}

void PlasmaWaylandManager::Private::ScreencastStream::zkde_screencast_stream_unstable_v1_serial(uint32_t hi,
                                                                                                uint32_t lo)
{
    objectSerial = (static_cast<quint64>(hi) << 32) | static_cast<quint64>(lo);
}

void PlasmaWaylandManager::Private::ScreencastStream::zkde_screencast_stream_unstable_v1_created(uint32_t node)
{
    nodeId = node;
    ready = (nodeId > 0 || objectSerial > 0);
    if (ready && m_owner && !m_owner->shuttingDown && m_owner->q) {
        Q_EMIT m_owner->q->windowStreamReady(m_uuid, nodeId, objectSerial);
    }
}

void PlasmaWaylandManager::Private::ScreencastStream::zkde_screencast_stream_unstable_v1_closed()
{
    if (m_owner && !m_owner->shuttingDown) {
        m_owner->closeStreamImmediate(m_uuid, true);
    }
}

void PlasmaWaylandManager::Private::ScreencastStream::zkde_screencast_stream_unstable_v1_failed(const QString &error)
{
    qWarning() << "AgildoDock: PipeWire screencast stream failed for window" << m_uuid << ":"
               << (error.isEmpty() ? QStringLiteral("(no details)") : error);
    if (m_owner && !m_owner->shuttingDown) {
        m_owner->closeStreamImmediate(m_uuid, true);
    }
}

PlasmaWaylandManager::Private::ScreencastManager::ScreencastManager(struct ::zkde_screencast_unstable_v1 *obj)
    : QtWayland::zkde_screencast_unstable_v1(obj)
{
}

PlasmaWaylandManager::Private::ScreencastManager::~ScreencastManager()
{
    if (isInitialized()) {
        destroy();
    }
}

// ---------------------------------------------------------------------------
// TrackedDesktop & VirtualDesktopManager
// ---------------------------------------------------------------------------

PlasmaWaylandManager::Private::TrackedDesktop::TrackedDesktop(Private *owner, const QString &id,
                                                              uint32_t initialPosition,
                                                              struct ::org_kde_plasma_virtual_desktop *obj)
    : QtWayland::org_kde_plasma_virtual_desktop(obj), m_owner(owner), m_id(id), m_position(initialPosition)
{
}

PlasmaWaylandManager::Private::TrackedDesktop::~TrackedDesktop()
{
    if (isInitialized()) {
        org_kde_plasma_virtual_desktop_destroy(object());
    }
}

void PlasmaWaylandManager::Private::TrackedDesktop::org_kde_plasma_virtual_desktop_name(const QString &name)
{
    if (!m_owner || m_owner->shuttingDown || m_name == name) {
        return;
    }
    m_name = name;
    m_owner->scheduleNotify(false);
}

void PlasmaWaylandManager::Private::TrackedDesktop::org_kde_plasma_virtual_desktop_position(uint32_t index)
{
    if (!m_owner || m_owner->shuttingDown || m_position == index) {
        return;
    }
    m_position = index;
    m_owner->scheduleNotify(false);
}

void PlasmaWaylandManager::Private::TrackedDesktop::org_kde_plasma_virtual_desktop_activated()
{
    if (m_owner && !m_owner->shuttingDown && !m_owner->activeDesktopIds.contains(m_id)) {
        m_owner->activeDesktopIds.insert(m_id);
        m_owner->scheduleNotify(false);
    }
}

void PlasmaWaylandManager::Private::TrackedDesktop::org_kde_plasma_virtual_desktop_deactivated()
{
    if (m_owner && !m_owner->shuttingDown && m_owner->activeDesktopIds.remove(m_id)) {
        m_owner->scheduleNotify(false);
    }
}

void PlasmaWaylandManager::Private::TrackedDesktop::org_kde_plasma_virtual_desktop_removed()
{
    if (!m_owner || m_owner->shuttingDown) {
        return;
    }
    m_owner->activeDesktopIds.remove(m_id);
    auto it = m_owner->trackedDesktops.find(m_id);
    if (it != m_owner->trackedDesktops.end()) {
        TrackedDesktop *raw = it.value();
        m_owner->trackedDesktops.erase(it);
        m_owner->scheduleNotify(false);
        m_owner->retireDesktop(raw);
    }
}

PlasmaWaylandManager::Private::VirtualDesktopManager::VirtualDesktopManager(
    Private *owner, struct ::org_kde_plasma_virtual_desktop_management *obj)
    : QtWayland::org_kde_plasma_virtual_desktop_management(obj), m_owner(owner)
{
}

PlasmaWaylandManager::Private::VirtualDesktopManager::~VirtualDesktopManager()
{
    if (isInitialized()) {
        org_kde_plasma_virtual_desktop_management_destroy(object());
    }
}

void PlasmaWaylandManager::Private::VirtualDesktopManager::org_kde_plasma_virtual_desktop_management_desktop_created(
    const QString &desktop_id, uint32_t position)
{
    if (!m_owner || m_owner->shuttingDown || desktop_id.isEmpty() || m_owner->trackedDesktops.contains(desktop_id)) {
        return;
    }
    struct ::org_kde_plasma_virtual_desktop *rawDesk = get_virtual_desktop(desktop_id);
    if (!rawDesk) {
        return;
    }
    m_owner->trackedDesktops.insert(desktop_id, new TrackedDesktop(m_owner, desktop_id, position, rawDesk));
    m_owner->scheduleNotify(false);
}

void PlasmaWaylandManager::Private::VirtualDesktopManager::org_kde_plasma_virtual_desktop_management_desktop_removed(
    const QString &desktop_id)
{
    if (!m_owner || m_owner->shuttingDown) {
        return;
    }
    m_owner->activeDesktopIds.remove(desktop_id);
    auto it = m_owner->trackedDesktops.find(desktop_id);
    if (it != m_owner->trackedDesktops.end()) {
        TrackedDesktop *raw = it.value();
        m_owner->trackedDesktops.erase(it);
        m_owner->scheduleNotify(false);
        m_owner->retireDesktop(raw);
    }
}
