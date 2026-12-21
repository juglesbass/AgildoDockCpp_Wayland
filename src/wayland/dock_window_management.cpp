#include "dock_window_management.h"
#include "dock_browser_utils.h"
#include "dock_hyprland_helper.h"

#include <QCoreApplication>
#include <QDebug>
#include <QGuiApplication>
#include <QtGui/qguiapplication_platform.h>
#include <QStringList>

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusVariant>
#include <QDateTime>

#include <KWindowSystem/kwindowsystem.h>
#if defined(KWINDOWSYSTEM_HAVE_X11) && QT_CONFIG(xcb)
#include <KWindowSystem/KWindowInfo>
#include <KWindowSystem/KX11Extras>
#include <KWindowSystem/netwm.h>
#endif

namespace
{

enum class AppType { Generic, AgildoMonitor, Zen, Faugus, Lact, Chromium };
static AppType identifyApp(const QString &execNameLower)
{
    if (execNameLower.contains(QLatin1String("agildomonitor")))
        return AppType::AgildoMonitor;
    if (execNameLower.contains(QLatin1String("zen")))
        return AppType::Zen;
    if (execNameLower.contains(QLatin1String("faugus")))
        return AppType::Faugus;
    if (execNameLower == QLatin1String("lact"))
        return AppType::Lact;
    if (execNameLower.contains(QLatin1String("chrom")) || execNameLower.contains(QLatin1String("edge")))
        return AppType::Chromium;
    return AppType::Generic;
}

static QString strippedExecBasename(const QString &command)
{
    return DockBrowserUtils::execBasenameFromCommand(command);
}

#if defined(KWINDOWSYSTEM_HAVE_X11) && QT_CONFIG(xcb)
static QStringList allOwnedX11Windows(const QString &command, const QHash<QString, QVariantMap> &knownApps)
{
    QStringList packed;
    const QList<WId> order = KX11Extras::stackingOrder();
    for (const WId wid : order) {
        KWindowInfo iw(wid, NET::WMVisibleName, NET::WM2WindowClass);
        if (!iw.valid(false)) {
            continue;
        }
        const QString clsBlob = combinedWmLower(iw.windowClassName(), iw.windowClassClass());
        const QString caption = iw.visibleName().toLower();
        if (stackingWindowBelongsToCommand(command, clsBlob, caption, knownApps)) {
            packed << encodeX11WId(wid);
        }
    }
    return packed;
}

static WId topmostOwnedX11Window(const QString &command, const QHash<QString, QVariantMap> &knownApps)
{
    const QList<WId> order = KX11Extras::stackingOrder();
    for (qsizetype i = order.size() - 1; i >= 0; --i) {
        const WId wid = order.at(i);
        KWindowInfo iw(wid, NET::WMVisibleName, NET::WM2WindowClass);
        if (!iw.valid(false)) {
            continue;
        }
        const QString clsBlob = combinedWmLower(iw.windowClassName(), iw.windowClassClass());
        const QString caption = iw.visibleName().toLower();
        if (stackingWindowBelongsToCommand(command, clsBlob, caption, knownApps)) {
            return wid;
        }
    }
    return 0;
}
#endif

} // namespace

namespace DockWindowManagement
{

bool nativeX11ClientUsable()
{
#if QT_CONFIG(xcb)
    auto *gui = qobject_cast<QGuiApplication *>(QCoreApplication::instance());
    auto *iface = gui ? gui->nativeInterface<QNativeInterface::QX11Application>() : nullptr;
    return iface != nullptr && KWindowSystem::isPlatformX11();
#else
    return false;
#endif
}

bool fullForeignWindowCtlAvailable()
{
    if (DockHyprlandHelper::isHyprlandActive()) {
        return true;
    }
    return nativeX11ClientUsable();
}

bool commandMatchesForegroundHints(const QString &command, QStringView wmCombinedClassLower, QStringView captionLower,
                                   const QHash<QString, QVariantMap> &knownApps)
{
    if (command.isEmpty()) {
        return false;
    }

    QString appName;
    QString wmClass;
    if (knownApps.contains(command)) {
        appName = knownApps[command][QStringLiteral("name")].toString().toLower();
        wmClass = knownApps[command][QStringLiteral("wmclass")].toString().toLower();
    }

    const QString cmdLower = command.toLower();
    const QString cls = QString(wmCombinedClassLower).trimmed();
    const QString cap = QString(captionLower);

    if (cmdLower.contains(QLatin1String("--app-id="))) {
        QString appId;
        const QStringList parts = cmdLower.split(QLatin1Char(' '), Qt::SkipEmptyParts);
        for (const QString &p : parts) {
            if (p.startsWith(QLatin1String("--app-id="))) {
                appId = p.mid(9);
                appId.remove(QLatin1Char('"')).remove(QLatin1Char('\''));
                break;
            }
        }

        if (!appId.isEmpty() &&
            (cls.contains(QLatin1String("crx_") + appId) || cls.contains(QLatin1String("chrome-") + appId))) {
            return true;
        }
        if (!appName.isEmpty() && cap.contains(appName)) {
            return true;
        }
        return false;
    }

    QString execName = strippedExecBasename(command);
    AppType type = identifyApp(execName);

    if (type == AppType::Lact) {
        return !appName.isEmpty() && cap.toLower().contains(appName);
    }

    if (cls.isEmpty()) {
        return false;
    }

    switch (type) {
    case AppType::Faugus:
        return cls.contains(QLatin1String("faugus"));
    case AppType::Zen:
        return cls.contains(QLatin1String("zen"));
    case AppType::AgildoMonitor:
        return cap.contains(QLatin1String("agildo monitor"));
    case AppType::Chromium: {
        // Chrome's WM class is "google-chrome" but the exec is "google-chrome-stable";
        // check both the exact execName and common Wayland app_id patterns.
        bool classMatches = cls.contains(execName);
        if (!classMatches) {
            // google-chrome-stable → try matching "google-chrome" or just "chrome"
            if (execName == QLatin1String("google-chrome-stable") || execName == QLatin1String("google-chrome")) {
                classMatches = cls.contains(QLatin1String("google-chrome")) || cls.contains(QLatin1String("chrome"));
                // Exclude chromium false positives
                if (classMatches && cls.contains(QLatin1String("chromium"))) {
                    classMatches = false;
                }
            }
            // microsoft-edge-stable → msedge
            if (execName == QLatin1String("microsoft-edge-stable") || execName == QLatin1String("microsoft-edge")) {
                classMatches = cls.contains(QLatin1String("msedge")) || cls.contains(QLatin1String("microsoft-edge"));
            }
            // Use wmClass from .desktop if available
            if (!classMatches && !wmClass.isEmpty()) {
                classMatches = cls.contains(wmClass);
            }
        }
        if (!classMatches) {
            return false;
        }
        for (const QVariantMap &app : knownApps) {
            if (app[QStringLiteral("cmd")].toString().toLower().contains(QLatin1String("--app-id"))) {
                const QString webAppName = app[QStringLiteral("name")].toString().toLower();
                if (!webAppName.isEmpty() && cap.contains(webAppName)) {
                    return false;
                }
            }
        }
        return true;
    }
    case AppType::Generic:
    default:
        break;
    }

    return cls.contains(execName) || (!wmClass.isEmpty() && cls.contains(wmClass));
}

QString encodeX11WId(WId wid)
{
    return QStringLiteral("x11:") + QString::number(static_cast<quintptr>(wid), 16);
}

bool decodeX11WId(const QString &packed, WId *out)
{
    if (!out || !packed.startsWith(QLatin1String("x11:"))) {
        return false;
    }
    bool ok = false;
    const QString tail = packed.sliced(QStringLiteral("x11:").length());
    const quint64 v = tail.toULongLong(&ok, 16);
    if (!ok || v == 0) {
        return false;
    }
    *out = static_cast<WId>(v);
    return true;
}

QString resolveWindowHandleForLaunch(const QString &command, const QHash<QString, QVariantMap> &knownApps)
{
    if (command.isEmpty()) {
        return {};
    }

#if defined(KWINDOWSYSTEM_HAVE_X11) && QT_CONFIG(xcb)
    if (nativeX11ClientUsable()) {
        const WId xid = topmostOwnedX11Window(command, knownApps);
        if (xid != 0) {
            return encodeX11WId(xid);
        }
    }
#else
    Q_UNUSED(knownApps);
#endif
    return {};
}

QStringList resolveAllWindowHandlesForLaunch(const QString &command, const QHash<QString, QVariantMap> &knownApps)
{
    if (command.isEmpty()) {
        return {};
    }

#if defined(KWINDOWSYSTEM_HAVE_X11) && QT_CONFIG(xcb)
    if (nativeX11ClientUsable()) {
        const QStringList x11Packed = allOwnedX11Windows(command, knownApps);
        if (!x11Packed.isEmpty()) {
            return x11Packed;
        }
    }
#else
    Q_UNUSED(knownApps);
#endif
    return {};
}

bool activateKWinWindowView(const QStringList &handles)
{
    QStringList cleaned;
    cleaned.reserve(handles.size());
    for (const QString &h : handles) {
        QString normalized = h.trimmed();
        if (normalized.startsWith(QLatin1String("x11:"))) {
            normalized = normalized.sliced(QStringLiteral("x11:").length());
        }
        if (!normalized.isEmpty()) {
            cleaned.append(normalized);
        }
    }
    if (cleaned.isEmpty()) {
        return false;
    }

    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.KWin"), QStringLiteral("/org/kde/KWin/Effect/WindowView1"),
        QStringLiteral("org.kde.KWin.Effect.WindowView1"), QStringLiteral("activate"));
    msg.setArguments({cleaned});
    const QDBusMessage reply = QDBusConnection::sessionBus().call(msg, QDBus::Block, 250);
    if (reply.type() == QDBusMessage::ErrorMessage) {
        qWarning() << "AgildoDock: WindowView1.activate falhou:" << reply.errorMessage();
        return false;
    }
    return true;
}

bool isKWinOverviewOrWindowViewActive()
{
    if (DockHyprlandHelper::isHyprlandActive()) {
        return false;
    }

    // Consulta 100% assíncrona com cache de 40 ms para nunca bloquear a GUI/render thread.
    static bool s_cachedActive = false;
    static bool s_inFlight = false;
    static qint64 s_lastFetchMs = 0;
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    if (!s_inFlight && (nowMs - s_lastFetchMs) >= 40 && QCoreApplication::instance()) {
        s_inFlight = true;
        QDBusMessage msg =
            QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/Effects"),
                                           QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Get"));
        msg.setArguments({QStringLiteral("org.kde.kwin.Effects"), QStringLiteral("activeEffects")});
        auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg, 120),
                                                    QCoreApplication::instance());
        QObject::connect(watcher, &QDBusPendingCallWatcher::finished, watcher, [watcher]() {
            const QDBusMessage reply = watcher->reply();
            watcher->deleteLater();
            s_inFlight = false;
            s_lastFetchMs = QDateTime::currentMSecsSinceEpoch();
            bool activeNow = false;
            if (reply.type() == QDBusMessage::ReplyMessage && !reply.arguments().isEmpty()) {
                const QVariant arg = reply.arguments().constFirst();
                const QStringList active = arg.canConvert<QDBusVariant>()
                                               ? arg.value<QDBusVariant>().variant().toStringList()
                                               : arg.toStringList();
                for (const QString &effect : active) {
                    if (effect.compare(QLatin1String("overview"), Qt::CaseInsensitive) == 0 ||
                        effect.compare(QLatin1String("windowview"), Qt::CaseInsensitive) == 0) {
                        activeNow = true;
                        break;
                    }
                }
            }
            s_cachedActive = activeNow;
        });
    }
    return s_cachedActive;
}

bool fillActiveHintsFromNativeStacking(QString &outClassLower, QString &outTitleLower, QSize *outInnerSizeOpt,
                                       QSize * /*ignored*/)
{
#if defined(KWINDOWSYSTEM_HAVE_X11) && QT_CONFIG(xcb)
    if (!nativeX11ClientUsable()) {
        return false;
    }
    const WId wid = KX11Extras::activeWindow();
    if (wid == 0) {
        return false;
    }
    KWindowInfo iw(wid, NET::WMGeometry | NET::WMVisibleName, NET::WM2WindowClass);
    if (!iw.valid(false)) {
        return false;
    }
    const QString vn = iw.visibleName();
    outTitleLower = vn.toLower();
    outClassLower = QString::fromUtf8(iw.windowClassName()).toLower();

    if (outInnerSizeOpt) {
        *outInnerSizeOpt = iw.geometry().size();
    }
    return true;
#else
    Q_UNUSED(outClassLower);
    Q_UNUSED(outTitleLower);
    Q_UNUSED(outInnerSizeOpt);
    return false;
#endif
}

bool activeWindowProbablyCoversWorkArea(const QSize &windowInner, const QSize &screenPx, qreal widthRatio,
                                        qreal heightRatio)
{
    bool covers = false;
    if (windowInner.isValid() && screenPx.width() > 0 && screenPx.height() > 0) {
        covers = windowInner.width() >= int(screenPx.width() * widthRatio) &&
                 windowInner.height() >= int(screenPx.height() * heightRatio);
    }
    return covers;
}

bool windowBelongsToScreen(const QRect &windowGeom, const QRect &screenGeom)
{
    if (!screenGeom.isValid() || screenGeom.isEmpty() || !windowGeom.isValid() || windowGeom.isEmpty()) {
        return true;
    }
    if (screenGeom.contains(windowGeom.center())) {
        return true;
    }
    const QRect inter = windowGeom.intersected(screenGeom);
    if (inter.isEmpty()) {
        return false;
    }
    const qint64 interArea = static_cast<qint64>(inter.width()) * static_cast<qint64>(inter.height());
    const qint64 winArea = static_cast<qint64>(windowGeom.width()) * static_cast<qint64>(windowGeom.height());
    const qint64 scrArea = static_cast<qint64>(screenGeom.width()) * static_cast<qint64>(screenGeom.height());
    return (winArea > 0 && interArea * 2 >= winArea) || (scrArea > 0 && interArea * 2 >= scrArea);
}

bool windowGeometryCoversScreen(const QRect &windowGeom, const QRect &screenGeom, int tolerancePx)
{
    if (!windowGeom.isValid() || windowGeom.isEmpty() || !screenGeom.isValid() || screenGeom.width() < 100 ||
        screenGeom.height() < 100) {
        return false;
    }
    const int tol = qMax(0, tolerancePx);
    return windowGeom.x() <= screenGeom.x() + tol && windowGeom.y() <= screenGeom.y() + tol &&
           windowGeom.right() >= screenGeom.right() - tol && windowGeom.bottom() >= screenGeom.bottom() - tol;
}

bool windowIntersectsDockEdge(const QRect &windowGeom, const QRect &screenGeom, int dockEdge, int bandPx)
{
    if (!windowGeom.isValid() || windowGeom.isEmpty() || !screenGeom.isValid() || screenGeom.width() < 100 ||
        screenGeom.height() < 100) {
        return false;
    }
    if (!windowBelongsToScreen(windowGeom, screenGeom)) {
        return false;
    }
    const int band = qBound(24, bandPx, qMin(screenGeom.width(), screenGeom.height()) / 2);
    QRect dockBand;
    switch (dockEdge) {
    case 1: // Top
        dockBand = QRect(screenGeom.x(), screenGeom.top(), screenGeom.width(), band);
        break;
    case 2: // Left
        dockBand = QRect(screenGeom.x(), screenGeom.top(), band, screenGeom.height());
        break;
    case 3: // Right
        dockBand = QRect(screenGeom.right() - band + 1, screenGeom.top(), band, screenGeom.height());
        break;
    case 0: // Bottom
    default:
        dockBand = QRect(screenGeom.x(), screenGeom.bottom() - band + 1, screenGeom.width(), band);
        break;
    }
    return windowGeom.intersects(dockBand);
}

bool activatePackedOrMinimize(const QString &packedWin, bool minimizeIfFocused, const QString &commandForHints,
                              QString &outActiveAppClassGuess)
{
    WId wid = 0;
    outActiveAppClassGuess.clear();

    if (!decodeX11WId(packedWin, &wid)) {
        return false;
    }

#if defined(KWINDOWSYSTEM_HAVE_X11) && QT_CONFIG(xcb)
    if (!nativeX11ClientUsable()) {
        return false;
    }

    if (minimizeIfFocused) {
        KX11Extras::minimizeWindow(wid);
        return true;
    }
    KX11Extras::forceActiveWindow(wid);
    outActiveAppClassGuess = strippedExecBasename(commandForHints);
    return true;
#else
    Q_UNUSED(minimizeIfFocused);
    Q_UNUSED(commandForHints);
    return false;
#endif
}

bool closePackedWindow(const QString &packedWin)
{
    WId wid = 0;
    if (!decodeX11WId(packedWin, &wid))
        return false;

#if defined(KWINDOWSYSTEM_HAVE_X11) && QT_CONFIG(xcb)
    auto *gui = qobject_cast<QGuiApplication *>(QCoreApplication::instance());
    auto *iface = gui ? gui->nativeInterface<QNativeInterface::QX11Application>() : nullptr;
    auto *cx = iface ? iface->connection() : nullptr;
    if (cx) {
        NETRootInfo net(cx, NET::Supported, {}, -1, false);
        net.closeWindowRequest(static_cast<xcb_window_t>(wid));
        return true;
    }
#endif

    return false;
}

} // namespace DockWindowManagement