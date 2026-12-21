#include "dock_hyprland_capture.h"
#include "dock_hyprland_helper.h"

#include <QElapsedTimer>
#include <QGuiApplication>

#include <cerrno>
#include <cstdint>
#include <cstring>
#include <fcntl.h>
#include <poll.h>
#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>

namespace
{

// Definições mínimas de cliente para hyprland_toplevel_export_v1 (v1/v2).
// Mantidas em namespace interno para evitar dependência de XML externo em tempo de build.
extern const wl_interface kToplevelExportFrameInterface;
extern const wl_interface kToplevelExportManagerInterface;

static const wl_interface *kCaptureToplevelTypes[] = {&kToplevelExportFrameInterface, nullptr, nullptr};
static const wl_interface *kCopyFrameTypes[] = {&wl_buffer_interface, nullptr};
static const wl_interface *kNullTypes[] = {nullptr, nullptr, nullptr, nullptr};

static const wl_message kManagerRequests[] = {
    {"capture_toplevel", "niu", kCaptureToplevelTypes},
    {"destroy", "", kNullTypes},
};

const wl_interface kToplevelExportManagerInterface = {
    "hyprland_toplevel_export_manager_v1", 2, 2, kManagerRequests, 0, nullptr,
};

static const wl_message kFrameRequests[] = {
    {"copy", "oi", kCopyFrameTypes},
    {"destroy", "", kNullTypes},
};

static const wl_message kFrameEvents[] = {
    {"buffer", "uuuu", kNullTypes},   {"damage", "uuuu", kNullTypes}, {"flags", "u", kNullTypes},
    {"ready", "uuu", kNullTypes},     {"failed", "", kNullTypes},     {"linux_dmabuf", "2uuu", kNullTypes},
    {"buffer_done", "2", kNullTypes},
};

const wl_interface kToplevelExportFrameInterface = {
    "hyprland_toplevel_export_frame_v1", 2, 2, kFrameRequests, 7, kFrameEvents,
};

constexpr uint32_t kFlagYInvert = 1u;

bool parseHyprWindowHandle(const QString &address, uint32_t &outHandle)
{
    QString clean = address.trimmed();
    if (clean.startsWith(QLatin1String("0x"), Qt::CaseInsensitive)) {
        clean = clean.mid(2);
    }
    if (clean.isEmpty()) {
        return false;
    }
    bool ok = false;
    const qulonglong raw = clean.toULongLong(&ok, 16);
    if (!ok || raw == 0) {
        return false;
    }
    outHandle = static_cast<uint32_t>(raw & 0xFFFFFFFFULL);
    return outHandle != 0;
}

bool isPreferredShmFormat(uint32_t fmt)
{
    return fmt == WL_SHM_FORMAT_ARGB8888 || fmt == WL_SHM_FORMAT_XRGB8888 || fmt == WL_SHM_FORMAT_ABGR8888 ||
           fmt == WL_SHM_FORMAT_XBGR8888;
}

QImage::Format qImageFormatForShm(uint32_t fmt)
{
    switch (fmt) {
    case WL_SHM_FORMAT_ARGB8888:
        return QImage::Format_ARGB32;
    case WL_SHM_FORMAT_XRGB8888:
        return QImage::Format_RGB32;
    case WL_SHM_FORMAT_ABGR8888:
        return QImage::Format_RGBA8888;
    case WL_SHM_FORMAT_XBGR8888:
        return QImage::Format_RGBX8888;
    default:
        return QImage::Format_Invalid;
    }
}

struct CaptureContext {
    wl_shm *shm = nullptr;
    wl_proxy *manager = nullptr;
    uint32_t managerVersion = 0;
    wl_proxy *frame = nullptr;
    wl_buffer *buffer = nullptr;
    void *mappedData = nullptr;
    size_t mappedSize = 0;

    uint32_t format = 0;
    uint32_t width = 0;
    uint32_t height = 0;
    uint32_t stride = 0;
    uint32_t flags = 0;

    bool hasBufferDesc = false;
    bool copyIssued = false;
    bool done = false;
    bool succeeded = false;

    void issueCopyIfReady()
    {
        if (copyIssued || done || !hasBufferDesc || !shm || !frame || width == 0 || height == 0 || stride == 0) {
            return;
        }
        // Limite defensivo contra buffers gigantes inválidos (máx ~8K RGBA).
        if (width > 8192 || height > 8192 || stride < width * 4) {
            done = true;
            return;
        }
        const size_t totalBytes = static_cast<size_t>(stride) * static_cast<size_t>(height);
        const int fd = ::memfd_create("agildodock_hypr_thumb", MFD_CLOEXEC);
        if (fd < 0) {
            done = true;
            return;
        }
        if (::ftruncate(fd, static_cast<off_t>(totalBytes)) != 0) {
            ::close(fd);
            done = true;
            return;
        }
        void *mem = ::mmap(nullptr, totalBytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
        if (mem == MAP_FAILED) {
            ::close(fd);
            done = true;
            return;
        }
        wl_shm_pool *pool = wl_shm_create_pool(shm, fd, static_cast<int32_t>(totalBytes));
        ::close(fd);
        if (!pool) {
            ::munmap(mem, totalBytes);
            done = true;
            return;
        }
        buffer = wl_shm_pool_create_buffer(pool, 0, static_cast<int32_t>(width), static_cast<int32_t>(height),
                                           static_cast<int32_t>(stride), format);
        wl_shm_pool_destroy(pool);
        if (!buffer) {
            ::munmap(mem, totalBytes);
            done = true;
            return;
        }
        mappedData = mem;
        mappedSize = totalBytes;
        copyIssued = true;
        // opcode 0 = copy(wl_buffer, ignore_damage = 1)
        wl_proxy_marshal(frame, 0, buffer, 1);
    }

    void cleanup()
    {
        if (frame) {
            wl_proxy_marshal(frame, 1); // destroy
            wl_proxy_destroy(frame);
            frame = nullptr;
        }
        if (buffer) {
            wl_buffer_destroy(buffer);
            buffer = nullptr;
        }
        if (mappedData) {
            ::munmap(mappedData, mappedSize);
            mappedData = nullptr;
            mappedSize = 0;
        }
        if (manager) {
            wl_proxy_marshal(manager, 1); // destroy
            wl_proxy_destroy(manager);
            manager = nullptr;
        }
        if (shm) {
            wl_shm_destroy(shm);
            shm = nullptr;
        }
    }
};

static void onRegistryGlobal(void *data, wl_registry *registry, uint32_t name, const char *interface, uint32_t version)
{
    auto *ctx = static_cast<CaptureContext *>(data);
    if (std::strcmp(interface, wl_shm_interface.name) == 0) {
        ctx->shm = static_cast<wl_shm *>(wl_registry_bind(registry, name, &wl_shm_interface, 1));
    } else if (std::strcmp(interface, kToplevelExportManagerInterface.name) == 0) {
        ctx->managerVersion = (version < 2u) ? version : 2u;
        ctx->manager = static_cast<wl_proxy *>(
            wl_registry_bind(registry, name, &kToplevelExportManagerInterface, ctx->managerVersion));
    }
}

static void onRegistryGlobalRemove(void *data, wl_registry *registry, uint32_t name)
{
    Q_UNUSED(data);
    Q_UNUSED(registry);
    Q_UNUSED(name);
}

static const wl_registry_listener kRegistryListener = {
    onRegistryGlobal,
    onRegistryGlobalRemove,
};

static void onFrameBuffer(void *data, void *proxy, uint32_t format, uint32_t width, uint32_t height, uint32_t stride)
{
    Q_UNUSED(proxy);
    auto *ctx = static_cast<CaptureContext *>(data);
    if (!isPreferredShmFormat(format)) {
        return;
    }
    if (!ctx->hasBufferDesc || format == WL_SHM_FORMAT_ARGB8888 || format == WL_SHM_FORMAT_XRGB8888) {
        ctx->format = format;
        ctx->width = width;
        ctx->height = height;
        ctx->stride = stride;
        ctx->hasBufferDesc = true;
    }
    if (ctx->managerVersion < 2u) {
        ctx->issueCopyIfReady();
    }
}

static void onFrameDamage(void *data, void *proxy, uint32_t x, uint32_t y, uint32_t w, uint32_t h)
{
    Q_UNUSED(data);
    Q_UNUSED(proxy);
    Q_UNUSED(x);
    Q_UNUSED(y);
    Q_UNUSED(w);
    Q_UNUSED(h);
}

static void onFrameFlags(void *data, void *proxy, uint32_t flags)
{
    Q_UNUSED(proxy);
    static_cast<CaptureContext *>(data)->flags = flags;
}

static void onFrameReady(void *data, void *proxy, uint32_t tvSecHi, uint32_t tvSecLo, uint32_t tvNsec)
{
    Q_UNUSED(proxy);
    Q_UNUSED(tvSecHi);
    Q_UNUSED(tvSecLo);
    Q_UNUSED(tvNsec);
    auto *ctx = static_cast<CaptureContext *>(data);
    ctx->succeeded = true;
    ctx->done = true;
}

static void onFrameFailed(void *data, void *proxy)
{
    Q_UNUSED(proxy);
    auto *ctx = static_cast<CaptureContext *>(data);
    ctx->succeeded = false;
    ctx->done = true;
}

static void onFrameLinuxDmabuf(void *data, void *proxy, uint32_t format, uint32_t width, uint32_t height)
{
    Q_UNUSED(data);
    Q_UNUSED(proxy);
    Q_UNUSED(format);
    Q_UNUSED(width);
    Q_UNUSED(height);
}

static void onFrameBufferDone(void *data, void *proxy)
{
    Q_UNUSED(proxy);
    auto *ctx = static_cast<CaptureContext *>(data);
    if (!ctx->hasBufferDesc) {
        ctx->done = true;
        return;
    }
    ctx->issueCopyIfReady();
}

static void (*const kFrameListener[])(void) = {
    reinterpret_cast<void (*)(void)>(onFrameBuffer),     reinterpret_cast<void (*)(void)>(onFrameDamage),
    reinterpret_cast<void (*)(void)>(onFrameFlags),      reinterpret_cast<void (*)(void)>(onFrameReady),
    reinterpret_cast<void (*)(void)>(onFrameFailed),     reinterpret_cast<void (*)(void)>(onFrameLinuxDmabuf),
    reinterpret_cast<void (*)(void)>(onFrameBufferDone),
};

bool dispatchUntilDone(wl_display *display, CaptureContext &ctx, int timeoutMs)
{
    QElapsedTimer timer;
    timer.start();
    const int fd = wl_display_get_fd(display);
    while (!ctx.done) {
        while (wl_display_prepare_read(display) != 0) {
            if (wl_display_dispatch_pending(display) < 0) {
                return false;
            }
            if (ctx.done) {
                return true;
            }
        }
        if (wl_display_flush(display) < 0 && errno != EAGAIN) {
            wl_display_cancel_read(display);
            return false;
        }
        const qint64 elapsed = timer.elapsed();
        const int remaining = timeoutMs - static_cast<int>(elapsed);
        if (remaining <= 0) {
            wl_display_cancel_read(display);
            return false;
        }
        pollfd pfd{};
        pfd.fd = fd;
        pfd.events = POLLIN;
        const int rc = ::poll(&pfd, 1, remaining);
        if (rc <= 0) {
            wl_display_cancel_read(display);
            if (rc < 0 && errno == EINTR) {
                continue;
            }
            return false;
        }
        if (wl_display_read_events(display) < 0) {
            return false;
        }
        if (wl_display_dispatch_pending(display) < 0) {
            return false;
        }
    }
    return true;
}

} // namespace

bool DockHyprlandCapture::isSupported()
{
    static const bool s_supported = []() {
        if (!DockHyprlandHelper::isHyprlandActive()) {
            return false;
        }
        if (qGuiApp && !QGuiApplication::platformName().contains(QLatin1String("wayland"), Qt::CaseInsensitive)) {
            return false;
        }
        wl_display *display = wl_display_connect(nullptr);
        if (!display) {
            return false;
        }
        CaptureContext ctx;
        wl_registry *registry = wl_display_get_registry(display);
        if (registry) {
            wl_registry_add_listener(registry, &kRegistryListener, &ctx);
            wl_display_roundtrip(display);
            wl_registry_destroy(registry);
        }
        const bool ok = (ctx.manager != nullptr && ctx.shm != nullptr);
        ctx.cleanup();
        wl_display_disconnect(display);
        return ok;
    }();
    return s_supported;
}

QImage DockHyprlandCapture::captureWindow(const QString &address, int timeoutMs)
{
    uint32_t handle = 0;
    if (!parseHyprWindowHandle(address, handle)) {
        return {};
    }

    wl_display *display = wl_display_connect(nullptr);
    if (!display) {
        return {};
    }

    CaptureContext ctx;
    wl_registry *registry = wl_display_get_registry(display);
    if (!registry) {
        wl_display_disconnect(display);
        return {};
    }
    wl_registry_add_listener(registry, &kRegistryListener, &ctx);
    wl_display_roundtrip(display);

    QImage result;
    if (ctx.manager && ctx.shm) {
        // opcode 0 = capture_toplevel(overlay_cursor = 0, handle)
        ctx.frame = wl_proxy_marshal_constructor(ctx.manager, 0, &kToplevelExportFrameInterface, nullptr, 0, handle);
        if (ctx.frame) {
            wl_proxy_add_listener(ctx.frame, const_cast<void (**)(void)>(kFrameListener), &ctx);
            if (dispatchUntilDone(display, ctx, qMax(150, timeoutMs)) && ctx.succeeded && ctx.mappedData) {
                const QImage::Format qFmt = qImageFormatForShm(ctx.format);
                if (qFmt != QImage::Format_Invalid) {
                    const QImage view(static_cast<const uchar *>(ctx.mappedData), static_cast<int>(ctx.width),
                                      static_cast<int>(ctx.height), static_cast<int>(ctx.stride), qFmt);
                    // Faz downscale antes de copiar/converter para manter cópia rápida em janelas 4K.
                    QImage scaled = (view.width() > 360 || view.height() > 240)
                                        ? view.scaled(360, 240, Qt::KeepAspectRatio, Qt::SmoothTransformation)
                                        : view.copy();
                    if (ctx.flags & kFlagYInvert) {
                        scaled.flip(Qt::Vertical);
                    }
                    result = scaled.convertToFormat(QImage::Format_ARGB32_Premultiplied);
                }
            }
        }
    }

    ctx.cleanup();
    wl_registry_destroy(registry);
    wl_display_disconnect(display);
    return result;
}
