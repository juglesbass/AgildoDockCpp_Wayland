#pragma once

#include "plasma_wayland_manager.h"

#include <QMutex>
#include <QPointer>
#include <QRect>
#include <QSet>
#include <QStringList>
#include <QTimer>
#include <QVariantList>

#include <memory>
#include <vector>

#include <wayland-client.h>

// Generated Wayland bindings
#include "qwayland-plasma-window-management.h"
#include "wayland-plasma-window-management-client-protocol.h"
#include "qwayland-zkde-screencast-unstable-v1.h"
#include "wayland-zkde-screencast-unstable-v1-client-protocol.h"
#include "qwayland-org-kde-plasma-virtual-desktop.h"
#include "wayland-org-kde-plasma-virtual-desktop-client-protocol.h"

namespace PlasmaWaylandInternal
{
constexpr quint32 kStateActive = QtWayland::org_kde_plasma_window_management::state_active;
constexpr quint32 kStateMinimized = QtWayland::org_kde_plasma_window_management::state_minimized;

inline bool isOwnDockWindow(const PlasmaWindowInfo &w)
{
    return w.combinedClassLower().contains(QLatin1String("agildodock"));
}

inline bool isManageableWindow(const PlasmaWindowInfo &w)
{
    return w.initialStateDone && !w.skipTaskbar() && !isOwnDockWindow(w);
}
} // namespace PlasmaWaylandInternal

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
    QStringList windowCreationOrder;
    std::vector<std::unique_ptr<StackingOrderCollector>> activeCollectors;
    QStringList stackingOrder;

    mutable QMutex snapshotMutex;
    QList<PlasmaWindowInfo> windowsSnapshot;
    QStringList stackingOrderSnapshot;
    QStringList minimizedOrderSnapshot;
    QStringList windowCreationOrderSnapshot;
    QSet<QString> activeDesktopIdsSnapshot;
    QVariantList virtualDesktopsSnapshot;
    bool filterCurrentDesktopSnapshot = false;

    QTimer *notifyTimer = nullptr;
    bool pendingUnmapSignal = false;
    bool shuttingDown = false;
    bool retireFlushScheduled = false;

    QRect defaultMinGeomRect;
    QPointer<QQuickWindow> defaultMinGeomWindow;

    void applyDefaultMinGeomToWindow(TrackedWindow *tw) const;
    void flushDisplay() const;
    void rebuildSnapshot();
    static bool windowOnCurrentDesktop(const PlasmaWindowInfo &w, bool filterEnabled, const QSet<QString> &activeIds);
    void updateMinimizedOrder(const QString &uuid, bool minimized);

    void retireStream(ScreencastStream *raw);
    void retireWindow(TrackedWindow *raw);
    void retireCollector(StackingOrderCollector *raw);
    void retireDesktop(TrackedDesktop *raw);
    void scheduleRetireFlush();
    void flushRetiredObjects();

    void scheduleNotify(bool unmapped);
    void closeStreamImmediate(const QString &uuid, bool emitClosed);
    void removeTrackedWindow(const QString &uuid);
    void setStackingOrder(const QStringList &order);
    void removeCollector(StackingOrderCollector *collector);

    std::vector<std::unique_ptr<ScreencastStream>> retiredStreams;
    std::vector<std::unique_ptr<TrackedWindow>> retiredWindows;
    std::vector<std::unique_ptr<TrackedDesktop>> retiredDesktops;
    std::vector<std::unique_ptr<StackingOrderCollector>> retiredCollectors;

    void bindManager(struct ::org_kde_plasma_window_management *obj, quint32 ver);
    void bindScreencast(struct ::zkde_screencast_unstable_v1 *obj, quint32 ver);
    void bindVirtualDesktopManager(struct ::org_kde_plasma_virtual_desktop_management *obj);

    static void registry_global(void *data, struct wl_registry *reg, uint32_t name, const char *interface,
                                uint32_t version);
    static void registry_global_remove(void *data, struct wl_registry *reg, uint32_t name);
    static const struct wl_registry_listener registry_listener;
};

class PlasmaWaylandManager::Private::TrackedWindow final : public QtWayland::org_kde_plasma_window
{
  public:
    TrackedWindow(Private *owner, const QString &uuid, struct ::org_kde_plasma_window *obj);
    ~TrackedWindow() override;

    void detachOwner() { m_owner = nullptr; }
    void destroyProtocolObject();

    PlasmaWindowInfo info;

  protected:
    void org_kde_plasma_window_title_changed(const QString &title) override;
    void org_kde_plasma_window_app_id_changed(const QString &appId) override;
    void org_kde_plasma_window_resource_name_changed(const QString &resName) override;
    void org_kde_plasma_window_state_changed(uint32_t flags) override;
    void org_kde_plasma_window_geometry(int32_t x, int32_t y, uint32_t width, uint32_t height) override;
    void org_kde_plasma_window_pid_changed(uint32_t pid) override;
    void org_kde_plasma_window_parent_window(struct ::org_kde_plasma_window *parent) override;
    void org_kde_plasma_window_virtual_desktop_entered(const QString &id) override;
    void org_kde_plasma_window_virtual_desktop_left(const QString &id) override;
    void org_kde_plasma_window_application_menu(const QString &service_name, const QString &object_path) override;
    void org_kde_plasma_window_initial_state() override;
    void org_kde_plasma_window_unmapped() override;

  private:
    Private *m_owner = nullptr;
    bool m_destroyed = false;
};

class PlasmaWaylandManager::Private::StackingOrderCollector final : public QtWayland::org_kde_plasma_stacking_order
{
  public:
    StackingOrderCollector(Private *owner, struct ::org_kde_plasma_stacking_order *obj);
    ~StackingOrderCollector() override;

    void detachOwner() { m_owner = nullptr; }

  protected:
    void org_kde_plasma_stacking_order_window(const QString &uuid) override;
    void org_kde_plasma_stacking_order_done() override;

  private:
    Private *m_owner = nullptr;
    QStringList m_order;
    bool m_destroyed = false;
};

class PlasmaWaylandManager::Private::WindowManagement final : public QtWayland::org_kde_plasma_window_management
{
  public:
    WindowManagement(Private *owner, struct ::org_kde_plasma_window_management *obj, quint32 ver);
    void detachOwner() { m_owner = nullptr; }

  protected:
    void org_kde_plasma_window_management_window_with_uuid(uint32_t id, const QString &uuid) override;
    void org_kde_plasma_window_management_window(uint32_t id) override;
    void org_kde_plasma_window_management_stacking_order_uuid_changed(const QString &uuids) override;
    void org_kde_plasma_window_management_stacking_order_changed_2() override;

  private:
    Private *m_owner = nullptr;
    quint32 m_version = 0;
};

class PlasmaWaylandManager::Private::ScreencastStream final : public QtWayland::zkde_screencast_stream_unstable_v1
{
  public:
    ScreencastStream(Private *owner, const QString &uuid, struct ::zkde_screencast_stream_unstable_v1 *obj);
    ~ScreencastStream() override;

    void detachOwner() { m_owner = nullptr; }
    void closeProtocolObject();

    int refCount = 1;
    quint32 nodeId = 0;
    quint64 objectSerial = 0;
    bool ready = false;

  protected:
    void zkde_screencast_stream_unstable_v1_serial(uint32_t hi, uint32_t lo) override;
    void zkde_screencast_stream_unstable_v1_created(uint32_t node) override;
    void zkde_screencast_stream_unstable_v1_closed() override;
    void zkde_screencast_stream_unstable_v1_failed(const QString &error) override;

  private:
    Private *m_owner = nullptr;
    QString m_uuid;
    bool m_closed = false;
};

class PlasmaWaylandManager::Private::ScreencastManager final : public QtWayland::zkde_screencast_unstable_v1
{
  public:
    explicit ScreencastManager(struct ::zkde_screencast_unstable_v1 *obj);
    ~ScreencastManager() override;
};

class PlasmaWaylandManager::Private::TrackedDesktop final : public QtWayland::org_kde_plasma_virtual_desktop
{
  public:
    TrackedDesktop(Private *owner, const QString &id, uint32_t initialPosition,
                   struct ::org_kde_plasma_virtual_desktop *obj);
    ~TrackedDesktop() override;

    void detachOwner() { m_owner = nullptr; }

    QString desktopId() const { return m_id; }
    QString desktopName() const { return m_name; }
    uint32_t desktopPosition() const { return m_position; }

  protected:
    void org_kde_plasma_virtual_desktop_name(const QString &name) override;
    void org_kde_plasma_virtual_desktop_position(uint32_t index) override;
    void org_kde_plasma_virtual_desktop_activated() override;
    void org_kde_plasma_virtual_desktop_deactivated() override;
    void org_kde_plasma_virtual_desktop_removed() override;

  private:
    Private *m_owner = nullptr;
    QString m_id;
    QString m_name;
    uint32_t m_position = 0;
};

class PlasmaWaylandManager::Private::VirtualDesktopManager final
    : public QtWayland::org_kde_plasma_virtual_desktop_management
{
  public:
    VirtualDesktopManager(Private *owner, struct ::org_kde_plasma_virtual_desktop_management *obj);
    ~VirtualDesktopManager() override;

    void detachOwner() { m_owner = nullptr; }

  protected:
    void org_kde_plasma_virtual_desktop_management_desktop_created(const QString &desktop_id,
                                                                   uint32_t position) override;
    void org_kde_plasma_virtual_desktop_management_desktop_removed(const QString &desktop_id) override;

  private:
    Private *m_owner = nullptr;
};
