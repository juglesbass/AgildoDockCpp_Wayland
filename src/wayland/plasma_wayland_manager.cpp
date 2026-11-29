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
#include "qwayland-zkde-screencast-unstable-v1.h"
#include "wayland-zkde-screencast-unstable-v1-client-protocol.h"
#include "qwayland-org-kde-plasma-virtual-desktop.h"
#include "wayland-org-kde-plasma-virtual-desktop-client-protocol.h"

namespace
{

constexpr quint32 kStateActive = QtWayland::org_kde_plasma_window_management::state_active;
constexpr quint32 kStateMinimized = QtWayland::org_kde_plasma_window_management::state_minimized;

static bool isOwnDockWindow(const PlasmaWindowInfo &w)
{
    const QString cls = w.combinedClassLower();
    return cls.contains(QLatin1String("agildodock"));
}

static bool isDesktopShellWindow(const PlasmaWindowInfo &w)
{
    const QString cls = w.combinedClassLower();
    return cls.contains(QLatin1String("plasmashell")) || cls.contains(QLatin1String("org.kde.plasmashell")) ||
           cls.contains(QLatin1String("kwin")) || cls.contains(QLatin1String("kdesktop")) ||
           cls.contains(QLatin1String("latte-dock"));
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

struct PlasmaWaylandManager::Private {
    class TrackedWindow;
    class StackingOrderCollector;
    class WindowManagement;
    class ScreencastManager;
    class ScreencastStream;
    class VirtualDesktopManager;
    class TrackedDesktop;

    PlasmaWaylandManager *q = nullptr;
    wl_display *display = nullptr;
    wl_registry *registry = nullptr;
    std::unique_ptr<WindowManagement> manager;
    std::unique_ptr<ScreencastManager> screencast;
    std::unique_ptr<VirtualDesktopManager> virtualDesktopManager;
    quint32 boundVersion = 0;
    quint32 screencastVersion = 0;

    QHash<QString, TrackedWindow *> trackedWindows;
    QHash<QString, ScreencastStream *> activeStreams;
    QHash<QString, TrackedDesktop *> trackedDesktops;
    QSet<QString> activeDesktopIds;
    bool filterCurrentDesktop = false;
    QStringList minimizedOrder;
    std::vector<std::unique_ptr<StackingOrderCollector>> activeCollectors;
    QStringList stackingOrder;

    mutable QMutex snapshotMutex;
    QList<PlasmaWindowInfo> windowsSnapshot;
    QStringList stackingOrderSnapshot;
    QStringList minimizedOrderSnapshot;
    QSet<QString> activeDesktopIdsSnapshot;
    QVariantList virtualDesktopsSnapshot;
    bool filterCurrentDesktopSnapshot = false;

    QTimer *notifyTimer = nullptr;
    bool pendingUnmapSignal = false;
    bool shuttingDown = false;
    bool retireFlushScheduled = false;

    QRect defaultMinGeomRect;
    QPointer<QQuickWindow> defaultMinGeomWindow;

    void applyDefaultMinGeomToWindow(TrackedWindow *tw) const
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
        activeDesktopIdsSnapshot = activeDesktopIds;
        virtualDesktopsSnapshot = std::move(desksList);
        filterCurrentDesktopSnapshot = filterCurrentDesktop;
    }

    static bool windowOnCurrentDesktop(const PlasmaWindowInfo &w, bool filterEnabled, const QSet<QString> &activeIds)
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

    void updateMinimizedOrder(const QString &uuid, bool minimized)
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

    void retireStream(ScreencastStream *raw);
    void retireWindow(TrackedWindow *raw);
    void retireCollector(StackingOrderCollector *raw);
    void retireDesktop(TrackedDesktop *raw);
    void scheduleRetireFlush();
    void flushRetiredObjects();

    void scheduleNotify(bool unmapped)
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

    void closeStreamImmediate(const QString &uuid, bool emitClosed)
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

    void removeTrackedWindow(const QString &uuid)
    {
        closeStreamImmediate(uuid, true);
        minimizedOrder.removeAll(uuid);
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

    void setStackingOrder(const QStringList &order)
    {
        if (shuttingDown || stackingOrder == order) {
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
                retireCollector(raw);
                return;
            }
        }
    }

    class TrackedWindow final : public QtWayland::org_kde_plasma_window
    {
      public:
        TrackedWindow(Private *owner, const QString &uuid, struct ::org_kde_plasma_window *obj)
            : QtWayland::org_kde_plasma_window(obj), m_owner(owner)
        {
            info.uuid = uuid;
        }

        ~TrackedWindow() override { destroyProtocolObject(); }

        void detachOwner() { m_owner = nullptr; }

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
            if (!m_owner || m_owner->shuttingDown || info.title == title) {
                return;
            }
            info.title = title;
            if (info.initialStateDone) {
                m_owner->scheduleNotify(false);
            }
        }

        void org_kde_plasma_window_app_id_changed(const QString &appId) override
        {
            if (!m_owner || m_owner->shuttingDown || info.appId == appId) {
                return;
            }
            info.appId = appId;
            if (info.initialStateDone) {
                m_owner->scheduleNotify(false);
            }
        }

        void org_kde_plasma_window_resource_name_changed(const QString &resName) override
        {
            if (!m_owner || m_owner->shuttingDown || info.resourceName == resName) {
                return;
            }
            info.resourceName = resName;
            if (info.initialStateDone) {
                m_owner->scheduleNotify(false);
            }
        }

        void org_kde_plasma_window_state_changed(uint32_t flags) override
        {
            if (!m_owner || m_owner->shuttingDown || info.state == flags) {
                return;
            }
            const bool wasMinimized = info.isMinimized();
            info.state = flags;
            const bool nowMinimized = info.isMinimized();
            if (wasMinimized != nowMinimized) {
                m_owner->updateMinimizedOrder(info.uuid, nowMinimized);
                if (!nowMinimized && info.initialStateDone) {
                    m_owner->applyDefaultMinGeomToWindow(this);
                }
            }
            if (info.initialStateDone) {
                m_owner->scheduleNotify(false);
            }
        }

        void org_kde_plasma_window_geometry(int32_t x, int32_t y, uint32_t width, uint32_t height) override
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

        void org_kde_plasma_window_pid_changed(uint32_t pid) override
        {
            if (!m_owner || m_owner->shuttingDown || info.pid == pid) {
                return;
            }
            info.pid = pid;
            if (pid > 0) {
                info.procCmdlineLower =
                    DockProcessScanner::readProcCmdlineFile(QStringLiteral("/proc/%1/cmdline").arg(pid));
            } else {
                info.procCmdlineLower.clear();
            }
            if (info.initialStateDone) {
                m_owner->scheduleNotify(false);
            }
        }

        void org_kde_plasma_window_parent_window(struct ::org_kde_plasma_window *parent) override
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

        void org_kde_plasma_window_virtual_desktop_entered(const QString &id) override
        {
            if (!m_owner || m_owner->shuttingDown || id.isEmpty() || info.virtualDesktops.contains(id)) {
                return;
            }
            info.virtualDesktops.append(id);
            if (info.initialStateDone) {
                m_owner->scheduleNotify(false);
            }
        }

        void org_kde_plasma_window_virtual_desktop_left(const QString &id) override
        {
            if (!m_owner || m_owner->shuttingDown) {
                return;
            }
            if (info.virtualDesktops.removeAll(id) > 0 && info.initialStateDone) {
                m_owner->scheduleNotify(false);
            }
        }

        void org_kde_plasma_window_application_menu(const QString &service_name, const QString &object_path) override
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

        void org_kde_plasma_window_initial_state() override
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

        void org_kde_plasma_window_unmapped() override
        {
            destroyProtocolObject();
            if (m_owner && !m_owner->shuttingDown) {
                m_owner->removeTrackedWindow(info.uuid);
            }
        }

      private:
        Private *m_owner = nullptr;
        bool m_destroyed = false;
    };

    class StackingOrderCollector final : public QtWayland::org_kde_plasma_stacking_order
    {
      public:
        StackingOrderCollector(Private *owner, struct ::org_kde_plasma_stacking_order *obj)
            : QtWayland::org_kde_plasma_stacking_order(obj), m_owner(owner)
        {
        }

        ~StackingOrderCollector() override
        {
            if (!m_destroyed && isInitialized()) {
                m_destroyed = true;
                org_kde_plasma_stacking_order_destroy(object());
            }
        }

        void detachOwner() { m_owner = nullptr; }

      protected:
        void org_kde_plasma_stacking_order_window(const QString &uuid) override
        {
            if (!m_owner || m_owner->shuttingDown) {
                return;
            }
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
            if (m_owner && !m_owner->shuttingDown) {
                m_owner->setStackingOrder(m_order);
                m_owner->removeCollector(this);
            }
        }

      private:
        Private *m_owner = nullptr;
        QStringList m_order;
        bool m_destroyed = false;
    };

    class WindowManagement final : public QtWayland::org_kde_plasma_window_management
    {
      public:
        WindowManagement(Private *owner, struct ::org_kde_plasma_window_management *obj, quint32 ver)
            : QtWayland::org_kde_plasma_window_management(obj), m_owner(owner), m_version(ver)
        {
        }

        void detachOwner() { m_owner = nullptr; }

      protected:
        void org_kde_plasma_window_management_window_with_uuid(uint32_t id, const QString &uuid) override
        {
            Q_UNUSED(id);
            if (!m_owner || m_owner->shuttingDown || uuid.isEmpty() || m_owner->trackedWindows.contains(uuid)) {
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
            m_owner->trackedWindows.insert(key, new TrackedWindow(m_owner, key, wlWin));
        }

        void org_kde_plasma_window_management_stacking_order_uuid_changed(const QString &uuids) override
        {
            if (!m_owner || m_owner->shuttingDown || m_version >= 17u) {
                return;
            }
            m_owner->setStackingOrder(uuids.split(QLatin1Char(';'), Qt::SkipEmptyParts));
        }

        void org_kde_plasma_window_management_stacking_order_changed_2() override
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

      private:
        Private *m_owner = nullptr;
        quint32 m_version = 0;
    };

    class ScreencastStream final : public QtWayland::zkde_screencast_stream_unstable_v1
    {
      public:
        ScreencastStream(Private *owner, const QString &uuid, struct ::zkde_screencast_stream_unstable_v1 *obj)
            : QtWayland::zkde_screencast_stream_unstable_v1(obj), m_owner(owner), m_uuid(uuid)
        {
        }

        ~ScreencastStream() override { closeProtocolObject(); }

        void detachOwner() { m_owner = nullptr; }

        void closeProtocolObject()
        {
            if (!m_closed && isInitialized()) {
                m_closed = true;
                close();
            }
        }

        int refCount = 1;
        quint32 nodeId = 0;
        quint64 objectSerial = 0;
        bool ready = false;

      protected:
        void zkde_screencast_stream_unstable_v1_serial(uint32_t hi, uint32_t lo) override
        {
            objectSerial = (static_cast<quint64>(hi) << 32) | static_cast<quint64>(lo);
        }

        void zkde_screencast_stream_unstable_v1_created(uint32_t node) override
        {
            nodeId = node;
            ready = (nodeId > 0 || objectSerial > 0);
            if (ready && m_owner && !m_owner->shuttingDown && m_owner->q) {
                Q_EMIT m_owner->q->windowStreamReady(m_uuid, nodeId, objectSerial);
            }
        }

        void zkde_screencast_stream_unstable_v1_closed() override
        {
            if (m_owner && !m_owner->shuttingDown) {
                m_owner->closeStreamImmediate(m_uuid, true);
            }
        }

        void zkde_screencast_stream_unstable_v1_failed(const QString &error) override
        {
            qWarning() << "AgildoDock: PipeWire screencast stream failed for window" << m_uuid << ":"
                       << (error.isEmpty() ? QStringLiteral("(no details)") : error);
            if (m_owner && !m_owner->shuttingDown) {
                m_owner->closeStreamImmediate(m_uuid, true);
            }
        }

      private:
        Private *m_owner = nullptr;
        QString m_uuid;
        bool m_closed = false;
    };

    class ScreencastManager final : public QtWayland::zkde_screencast_unstable_v1
    {
      public:
        explicit ScreencastManager(struct ::zkde_screencast_unstable_v1 *obj)
            : QtWayland::zkde_screencast_unstable_v1(obj)
        {
        }

        ~ScreencastManager() override
        {
            if (isInitialized()) {
                destroy();
            }
        }
    };

    class TrackedDesktop final : public QtWayland::org_kde_plasma_virtual_desktop
    {
      public:
        TrackedDesktop(Private *owner, const QString &id, uint32_t initialPosition,
                       struct ::org_kde_plasma_virtual_desktop *obj)
            : QtWayland::org_kde_plasma_virtual_desktop(obj), m_owner(owner), m_id(id), m_position(initialPosition)
        {
        }

        ~TrackedDesktop() override
        {
            if (isInitialized()) {
                org_kde_plasma_virtual_desktop_destroy(object());
            }
        }

        void detachOwner() { m_owner = nullptr; }

        QString desktopId() const { return m_id; }
        QString desktopName() const { return m_name; }
        uint32_t desktopPosition() const { return m_position; }

      protected:
        void org_kde_plasma_virtual_desktop_name(const QString &name) override
        {
            if (!m_owner || m_owner->shuttingDown || m_name == name) {
                return;
            }
            m_name = name;
            m_owner->scheduleNotify(false);
        }

        void org_kde_plasma_virtual_desktop_position(uint32_t index) override
        {
            if (!m_owner || m_owner->shuttingDown || m_position == index) {
                return;
            }
            m_position = index;
            m_owner->scheduleNotify(false);
        }

        void org_kde_plasma_virtual_desktop_activated() override
        {
            if (m_owner && !m_owner->shuttingDown && !m_owner->activeDesktopIds.contains(m_id)) {
                m_owner->activeDesktopIds.insert(m_id);
                m_owner->scheduleNotify(false);
            }
        }

        void org_kde_plasma_virtual_desktop_deactivated() override
        {
            if (m_owner && !m_owner->shuttingDown && m_owner->activeDesktopIds.remove(m_id)) {
                m_owner->scheduleNotify(false);
            }
        }

        void org_kde_plasma_virtual_desktop_removed() override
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

      private:
        Private *m_owner = nullptr;
        QString m_id;
        QString m_name;
        uint32_t m_position = 0;
    };

    class VirtualDesktopManager final : public QtWayland::org_kde_plasma_virtual_desktop_management
    {
      public:
        VirtualDesktopManager(Private *owner, struct ::org_kde_plasma_virtual_desktop_management *obj)
            : QtWayland::org_kde_plasma_virtual_desktop_management(obj), m_owner(owner)
        {
        }

        ~VirtualDesktopManager() override
        {
            if (isInitialized()) {
                org_kde_plasma_virtual_desktop_management_destroy(object());
            }
        }

        void detachOwner() { m_owner = nullptr; }

      protected:
        void org_kde_plasma_virtual_desktop_management_desktop_created(const QString &desktop_id,
                                                                       uint32_t position) override
        {
            if (!m_owner || m_owner->shuttingDown || desktop_id.isEmpty() ||
                m_owner->trackedDesktops.contains(desktop_id)) {
                return;
            }
            struct ::org_kde_plasma_virtual_desktop *rawDesk = get_virtual_desktop(desktop_id);
            if (!rawDesk) {
                return;
            }
            m_owner->trackedDesktops.insert(desktop_id, new TrackedDesktop(m_owner, desktop_id, position, rawDesk));
            m_owner->scheduleNotify(false);
        }

        void org_kde_plasma_virtual_desktop_management_desktop_removed(const QString &desktop_id) override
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

      private:
        Private *m_owner = nullptr;
    };

    std::vector<std::unique_ptr<ScreencastStream>> retiredStreams;
    std::vector<std::unique_ptr<TrackedWindow>> retiredWindows;
    std::vector<std::unique_ptr<TrackedDesktop>> retiredDesktops;
    std::vector<std::unique_ptr<StackingOrderCollector>> retiredCollectors;

    void bindManager(struct ::org_kde_plasma_window_management *obj, quint32 ver)
    {
        boundVersion = ver;
        manager = std::make_unique<WindowManagement>(this, obj, ver);
    }

    void bindScreencast(struct ::zkde_screencast_unstable_v1 *obj, quint32 ver)
    {
        screencastVersion = ver;
        screencast = std::make_unique<ScreencastManager>(obj);
    }

    void bindVirtualDesktopManager(struct ::org_kde_plasma_virtual_desktop_management *obj)
    {
        virtualDesktopManager = std::make_unique<VirtualDesktopManager>(this, obj);
    }

    static void registry_global(void *data, struct wl_registry *reg, uint32_t name, const char *interface,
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

    static void registry_global_remove(void *data, struct wl_registry *reg, uint32_t name)
    {
        Q_UNUSED(data);
        Q_UNUSED(reg);
        Q_UNUSED(name);
    }

    static const struct wl_registry_listener registry_listener;
};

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
    // Move para vetores locais antes de limpar, caso algum destrutor dispare lógica adicional.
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
    for (const PlasmaWindowInfo &w : std::as_const(d->windowsSnapshot)) {
        if (!isManageableWindow(w) || !w.isActive() || w.isMinimized() || w.isShaded() || isDesktopShellWindow(w)) {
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

    if (!foundActive) {
        // Foco na área de trabalho (ou transição rápida de popup): só mantém oculto se houver tela cheia ativa.
        return false;
    }

    // Diálogo filho ativo (ex.: "Renomear" / "Excluir" dentro do Dolphin maximizado):
    // mantém oculto se existir janela maximizada visível neste monitor e desktop.
    if (activeIsChildDialog) {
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
