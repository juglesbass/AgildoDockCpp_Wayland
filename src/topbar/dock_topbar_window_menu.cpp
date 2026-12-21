#include "dock_topbar_backend.h"
#include "dock_hyprland_helper.h"
#include "dock_window_management.h"
#include "plasma_wayland_manager.h"
#include "taskbackend.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QGuiApplication>
#include <QPainterPath>
#include <QScopeGuard>
#include <QScreen>

#include <KWindowEffects>
#include <LayerShellQt/Window>
#include <wayland-client.h>
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
#include <QtGui/qpa/qplatformwindow_p.h>
#endif

namespace
{

static QString formatShortcutVariant(const QVariant &v)
{
    if (!v.isValid() || !v.canConvert<QDBusArgument>()) {
        return {};
    }
    const QDBusArgument outer = v.value<QDBusArgument>();
    QStringList combos;
    outer.beginArray();
    while (!outer.atEnd()) {
        QStringList keys;
        outer >> keys;
        if (!keys.isEmpty()) {
            combos.append(keys.join(QLatin1Char('+')));
        }
    }
    outer.endArray();
    return combos.isEmpty() ? QString() : combos.first();
}

static QVariantMap parseDbusMenuNode(const QDBusArgument &arg, int depth)
{
    int id = 0;
    QVariantMap props;
    QVariantList children;

    arg.beginStructure();
    arg >> id;
    arg >> props;
    arg.beginArray();
    while (!arg.atEnd()) {
        QDBusVariant childVar;
        arg >> childVar;
        const QVariant inner = childVar.variant();
        if (depth < 3 && inner.canConvert<QDBusArgument>()) {
            const QVariantMap childMap = parseDbusMenuNode(inner.value<QDBusArgument>(), depth + 1);
            if (!childMap.isEmpty()) {
                children.append(childMap);
            }
        }
    }
    arg.endArray();
    arg.endStructure();

    const bool visible =
        props.contains(QStringLiteral("visible")) ? props.value(QStringLiteral("visible")).toBool() : true;
    if (!visible) {
        return {};
    }

    const QString typeStr = props.value(QStringLiteral("type")).toString();
    const bool isSeparator = (typeStr == QLatin1String("separator"));
    const QString rawLabel = props.value(QStringLiteral("label")).toString();
    const QString cleanLabel = DockTopBarBackend::cleanMenuLabel(rawLabel);
    const bool enabled =
        props.contains(QStringLiteral("enabled")) ? props.value(QStringLiteral("enabled")).toBool() : true;
    const QString iconName = props.value(QStringLiteral("icon-name")).toString();
    const QString toggleType = props.value(QStringLiteral("toggle-type")).toString();
    const int toggleState = props.value(QStringLiteral("toggle-state"), -1).toInt();
    const QString shortcut = formatShortcutVariant(props.value(QStringLiteral("shortcut")));
    const bool hasChildren =
        !children.isEmpty() || props.value(QStringLiteral("children-display")).toString() == QLatin1String("submenu");

    QVariantMap item;
    item.insert(QStringLiteral("id"), id);
    item.insert(QStringLiteral("label"), cleanLabel);
    item.insert(QStringLiteral("enabled"), enabled);
    item.insert(QStringLiteral("isSeparator"), isSeparator);
    item.insert(QStringLiteral("iconName"), iconName);
    item.insert(QStringLiteral("toggleType"), toggleType);
    item.insert(QStringLiteral("toggleState"), toggleState);
    item.insert(QStringLiteral("shortcut"), shortcut);
    item.insert(QStringLiteral("hasChildren"), hasChildren);
    item.insert(QStringLiteral("children"), children);
    return item;
}

static QVariantList extractDbusMenuChildren(const QDBusMessage &reply)
{
    if (reply.type() == QDBusMessage::ErrorMessage || reply.arguments().size() < 2) {
        return {};
    }
    const QVariant layoutVar = reply.arguments().at(1);
    if (!layoutVar.canConvert<QDBusArgument>()) {
        return {};
    }
    const QVariantMap rootNode = parseDbusMenuNode(layoutVar.value<QDBusArgument>(), 0);
    return rootNode.value(QStringLiteral("children")).toList();
}

static QScreen *resolveScreenByName(const QString &screenName)
{
    const QString desired = screenName.trimmed();
    const QList<QScreen *> screens = QGuiApplication::screens();
    if (!desired.isEmpty() && desired != QLatin1String("__active__")) {
        for (QScreen *sc : screens) {
            if (TaskBackend::isUsableWaylandScreen(sc) && sc->name() == desired) {
                return sc;
            }
        }
    }
    if (QScreen *primary = QGuiApplication::primaryScreen(); TaskBackend::isUsableWaylandScreen(primary)) {
        return primary;
    }
    for (QScreen *sc : screens) {
        if (TaskBackend::isUsableWaylandScreen(sc)) {
            return sc;
        }
    }
    return nullptr;
}

static QScreen *resolvePopupTargetScreen(QQuickWindow *topBarWindow, TaskBackend *taskBackend)
{
    if (topBarWindow && TaskBackend::isUsableWaylandScreen(topBarWindow->screen())) {
        return topBarWindow->screen();
    }
    if (taskBackend && taskBackend->mainWindow() &&
        TaskBackend::isUsableWaylandScreen(taskBackend->mainWindow()->screen())) {
        return taskBackend->mainWindow()->screen();
    }
    return resolveScreenByName(QString());
}

static void commitTopBarWaylandSurface(QQuickWindow *win)
{
    if (!win) {
        return;
    }
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    if (auto *waylandWin = win->nativeInterface<QNativeInterface::Private::QWaylandWindow>()) {
        if (wl_surface *surface = waylandWin->surface()) {
            wl_surface_commit(surface);
            if (auto *waylandApp =
                    qGuiApp ? qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>() : nullptr) {
                if (wl_display *display = waylandApp->display()) {
                    wl_display_flush(display);
                }
            }
        }
    }
#endif
}

} // namespace

void DockTopBarBackend::configureTopBarWindow(QQuickWindow *win, bool floating, int barHeight, int topMargin,
                                              int sideMargin, const QString &screenName, bool autoHide,
                                              bool reserveSpace, bool retractedSensorStrip, int exclusiveGap)
{
    if (!win) {
        return;
    }
    m_topBarWindow = win;
    LayerShellQt::Window *lw = LayerShellQt::Window::get(win);
    if (!lw) {
        return;
    }

    const bool isHypr = DockHyprlandHelper::isHyprlandActive();
    lw->setScope(isHypr ? QStringLiteral("agildodock-topbar") : QStringLiteral("dock"));
    lw->setLayer(isHypr ? LayerShellQt::Window::LayerOverlay : LayerShellQt::Window::LayerTop);
    lw->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
    lw->setActivateOnShow(false);
    lw->setCloseOnDismissed(false);

    const LayerShellQt::Window::Anchors anchors = LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) |
                                                  LayerShellQt::Window::AnchorLeft | LayerShellQt::Window::AnchorRight;
    const int safeHeight = qBound(22, barHeight, 52);
    // A margem superior visual flutuante é aplicada dentro da janela em DockTopBarWindow.qml
    // para que y=0..floatingTopMargin nunca vire um buraco morto que solta o hover na borda.
    const int safeTopReserve = (floating && !retractedSensorStrip) ? qBound(2, topMargin, 24) : 0;
    const int safeSide = (floating && !retractedSensorStrip) ? qBound(4, sideMargin, 64) : 0;
    const QMargins nextMargins(safeSide, 0, safeSide, 0);

    const int safeExclusiveGap = qBound(0, exclusiveGap, 24);
    const int exZone = (!reserveSpace || autoHide) ? 0 : (safeHeight + safeTopReserve + safeExclusiveGap);
    const bool edgeChanged = (exZone > 0 && lw->exclusiveEdge() != LayerShellQt::Window::AnchorTop);
    const bool zoneOrMarginsChanged =
        (lw->anchors() != anchors) || (lw->margins() != nextMargins) || (lw->exclusionZone() != exZone) || edgeChanged;

    lw->setAnchors(anchors);
    if (exZone > 0) {
        lw->setExclusiveEdge(LayerShellQt::Window::AnchorTop);
    }
    lw->setMargins(nextMargins);
    lw->setExclusiveZone(exZone);

    // Sincroniza monitor alvo com o da doca (nunca mapeia em tela placeholder durante DPMS/hotplug)
    const QString desired = screenName.trimmed();
    const bool wantActive = (desired == QLatin1String("__active__"));
    QScreen *usableTarget = resolveScreenByName(wantActive ? QString() : desired);
    if (!usableTarget) {
        if (win->isVisible()) {
            if (win->handle()) {
                KWindowEffects::enableBlurBehind(win, false);
            }
            win->hide();
        }
        m_lastTopBarBlurEnabled = false;
        m_lastTopBarBlurRect = QRect();
        m_lastTopBarBlurRadius = -1;
        m_hasTopBarSensorMask = false;
        m_appliedBarScreenName.clear();
        return;
    }

    if (wantActive) {
        if (m_appliedBarScreenName != desired || !lw->wantsToBeOnActiveScreen()) {
            const bool wasVis = win->isVisible();
            if (wasVis) {
                win->hide();
                m_lastTopBarBlurEnabled = false;
                m_lastTopBarBlurRect = QRect();
                m_lastTopBarBlurRadius = -1;
                m_hasTopBarSensorMask = false;
            }
            lw->setWantsToBeOnActiveScreen(true);
            m_appliedBarScreenName = desired;
            if (wasVis)
                win->show();
        }
    } else {
        const QString resolved = usableTarget->name();
        if (lw->wantsToBeOnActiveScreen() || lw->screen() != usableTarget || win->screen() != usableTarget ||
            m_appliedBarScreenName != resolved) {
            const bool wasVis = win->isVisible();
            if (wasVis) {
                win->hide();
                m_lastTopBarBlurEnabled = false;
                m_lastTopBarBlurRect = QRect();
                m_lastTopBarBlurRadius = -1;
                m_hasTopBarSensorMask = false;
            }
            lw->setWantsToBeOnActiveScreen(false);
            lw->setScreen(usableTarget);
            win->setScreen(usableTarget);
            m_appliedBarScreenName = resolved;
            if (wasVis)
                win->show();
        }
    }

    if (win->isVisible()) {
        if (zoneOrMarginsChanged) {
            commitTopBarWaylandSurface(win);
        }
        win->requestUpdate();
    }
}

void DockTopBarBackend::setTopBarMapped(QQuickWindow *win, bool mapped, bool floating, int barHeight, int topMargin,
                                        int sideMargin, const QString &screenName, bool autoHide, bool reserveSpace,
                                        int exclusiveGap)
{
    if (!win) {
        return;
    }
    m_topBarWindow = win;
    if (!mapped) {
        if (win->isVisible() && win->handle()) {
            KWindowEffects::enableBlurBehind(win, false);
        }
        m_lastTopBarBlurEnabled = false;
        m_lastTopBarBlurRect = QRect();
        m_lastTopBarBlurRadius = -1;
        if (LayerShellQt::Window *lw = LayerShellQt::Window::get(win)) {
            lw->setExclusiveZone(0);
        }
        if (win->isVisible()) {
            win->hide();
        }
        return;
    }

    // Não mapeia a Barra Superior em tela placeholder durante DPMS/hotplug de monitor.
    if (!resolveScreenByName(screenName)) {
        m_lastTopBarBlurEnabled = false;
        m_lastTopBarBlurRect = QRect();
        m_lastTopBarBlurRadius = -1;
        m_hasTopBarSensorMask = false;
        if (win->isVisible()) {
            win->hide();
        }
        return;
    }

    // Configura LayerShell (âncoras, camada, monitor e exclusiveZone) ANTES de mapear a superfície Wayland!
    configureTopBarWindow(win, floating, barHeight, topMargin, sideMargin, screenName, autoHide, reserveSpace, false,
                          exclusiveGap);
    m_lastTopBarBlurEnabled = false;
    m_lastTopBarBlurRect = QRect();
    m_lastTopBarBlurRadius = -1;
    m_hasTopBarSensorMask = false;
    if (!win->isVisible()) {
        win->show();
    }
    win->requestUpdate();
}

void DockTopBarBackend::setTopBarSensorMask(QQuickWindow *win, bool sensorOnly, int sensorHeight, bool deferCommit)
{
    if (!win || !QGuiApplication::platformName().contains(QStringLiteral("wayland"), Qt::CaseInsensitive)) {
        return;
    }
    const int winW = win->width();
    const int winH = win->height();
    const QSize curSize(winW, winH);
    const int safeSensorH = (sensorOnly && winW > 10 && winH > 4) ? qBound(2, sensorHeight, winH) : 0;
    const bool effectiveSensorOnly = (safeSensorH > 0 && safeSensorH < winH);

    if (m_hasTopBarSensorMask && m_lastTopBarSensorOnly == effectiveSensorOnly && m_lastTopBarSensorH == safeSensorH &&
        m_lastTopBarMaskWinSize == curSize) {
        return;
    }

    if (effectiveSensorOnly) {
        win->setMask(QRegion(0, 0, winW, safeSensorH));
    } else {
        win->setMask(QRegion());
    }

    m_hasTopBarSensorMask = true;
    m_lastTopBarSensorOnly = effectiveSensorOnly;
    m_lastTopBarSensorH = safeSensorH;
    m_lastTopBarMaskWinSize = curSize;

    if (!win->isVisible()) {
        return;
    }
    if (deferCommit) {
        win->requestUpdate();
    } else {
        commitTopBarWaylandSurface(win);
        win->requestUpdate();
    }
}

void DockTopBarBackend::initTopBarPopup(QQuickWindow *win, const QString &scopeName, bool nonInteractive)
{
    if (!win) {
        return;
    }
    LayerShellQt::Window *lw = LayerShellQt::Window::get(win);
    if (!lw) {
        return;
    }
    const bool isHypr = DockHyprlandHelper::isHyprlandActive();
    const bool isHyprInteractivePopup =
        isHypr && !nonInteractive && scopeName == QLatin1String("agildodock-topbar-popup");
    QString effectiveScope = scopeName;
    if (!isHypr) {
        if (scopeName == QLatin1String("agildodock-topbar-toast")) {
            effectiveScope = QStringLiteral("notification");
        } else if (scopeName == QLatin1String("agildodock-topbar-tip")) {
            effectiveScope = QStringLiteral("tooltip");
        }
    }
    lw->setScope(effectiveScope);
    lw->setLayer(LayerShellQt::Window::LayerOverlay);
    // No Hyprland não existe janela de área de trabalho para capturar foco ao clicar no papel de parede:
    // overlay exclusivo cobrindo a área abaixo da barra fecha ao clicar fora (desktop/janelas) e mantém
    // a barra superior livre para alternar menus em 1 clique.
    if (isHyprInteractivePopup) {
        lw->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityExclusive);
        lw->setAnchors(LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) |
                       LayerShellQt::Window::AnchorBottom | LayerShellQt::Window::AnchorLeft |
                       LayerShellQt::Window::AnchorRight);
        lw->setMargins(QMargins(0, 0, 0, 0));
    } else {
        lw->setKeyboardInteractivity(nonInteractive ? LayerShellQt::Window::KeyboardInteractivityNone
                                                    : LayerShellQt::Window::KeyboardInteractivityOnDemand);
        lw->setAnchors(LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) |
                       LayerShellQt::Window::AnchorLeft);
    }
    lw->setActivateOnShow(!nonInteractive);
    lw->setCloseOnDismissed(!nonInteractive);
    lw->setExclusiveZone(-1);
    if (QScreen *targetScreen = resolvePopupTargetScreen(m_topBarWindow, m_taskBackend)) {
        lw->setScreen(targetScreen);
        if (win->screen() != targetScreen) {
            win->setScreen(targetScreen);
        }
    }
}

void DockTopBarBackend::positionTopBarPopup(QQuickWindow *win, int marginLeft, int marginTop, bool anchorRight,
                                            int marginRight, int desiredWidth, int desiredHeight, bool anchorBottom)
{
    if (!win) {
        return;
    }
    LayerShellQt::Window *lw = LayerShellQt::Window::get(win);
    if (!lw) {
        return;
    }

    const auto vertAnchor = anchorBottom ? LayerShellQt::Window::AnchorBottom : LayerShellQt::Window::AnchorTop;
    const auto horizAnchor = anchorRight ? LayerShellQt::Window::AnchorRight : LayerShellQt::Window::AnchorLeft;
    const auto targetAnchors = LayerShellQt::Window::Anchors(vertAnchor) | horizAnchor;
    const QMargins targetMargins(anchorRight ? 0 : qMax(0, marginLeft), anchorBottom ? 0 : qMax(0, marginTop),
                                 anchorRight ? qMax(0, marginRight) : 0, anchorBottom ? qMax(0, marginTop) : 0);

    // Blindagem Wayland LayerShell: superfícies ancoradas em apenas um eixo não podem mapear com largura/altura 0.
    const int safeW = qMax(1, desiredWidth > 0 ? desiredWidth : win->width());
    const int safeH = qMax(1, desiredHeight > 0 ? desiredHeight : win->height());

    const bool wasVisible = win->isVisible();
    QScreen *targetScreen = resolvePopupTargetScreen(m_topBarWindow, m_taskBackend);
    const bool screenMismatch = targetScreen && (lw->screen() != targetScreen || win->screen() != targetScreen);
    const bool anchorChanged = (lw->anchors() != targetAnchors);

    // Ao alternar âncora (ex.: Menu à esquerda → Centro de Controle à direita) ou monitor em uma janela
    // LayerShell reutilizada, remapeia a superfície Wayland mantendo o mesmo QQuickWindow + contexto OpenGL!
    if (wasVisible && (anchorChanged || screenMismatch)) {
        if (win->handle()) {
            KWindowEffects::enableBlurBehind(win, false);
        }
        win->hide();
    }

    if (targetScreen && (!win->isVisible() || screenMismatch)) {
        lw->setScreen(targetScreen);
        if (win->screen() != targetScreen) {
            win->setScreen(targetScreen);
        }
    }

    lw->setAnchors(targetAnchors);
    lw->setMargins(targetMargins);
    if (win->width() != safeW || win->height() != safeH) {
        win->resize(safeW, safeH);
    }
    lw->setDesiredSize(QSize(safeW, safeH));

    if (wasVisible && !win->isVisible()) {
        win->show();
        if (!win->flags().testFlag(Qt::WindowDoesNotAcceptFocus)) {
            win->requestActivate();
        }
    }
    if (win->isVisible()) {
        win->requestUpdate();
    }
}

void DockTopBarBackend::positionTopBarPopupOverlay(QQuickWindow *win, int topInset, int bottomInset)
{
    if (!win) {
        return;
    }
    LayerShellQt::Window *lw = LayerShellQt::Window::get(win);
    if (!lw) {
        return;
    }

    const auto targetAnchors = LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) |
                               LayerShellQt::Window::AnchorBottom | LayerShellQt::Window::AnchorLeft |
                               LayerShellQt::Window::AnchorRight;
    const QMargins targetMargins(0, qMax(0, topInset), 0, qMax(0, bottomInset));

    QScreen *targetScreen = resolvePopupTargetScreen(m_topBarWindow, m_taskBackend);
    const bool screenMismatch = targetScreen && (lw->screen() != targetScreen || win->screen() != targetScreen);
    const bool wasVisible = win->isVisible();
    if (wasVisible && screenMismatch) {
        if (win->handle()) {
            KWindowEffects::enableBlurBehind(win, false);
        }
        win->hide();
    }
    if (targetScreen && (!win->isVisible() || screenMismatch)) {
        lw->setScreen(targetScreen);
        if (win->screen() != targetScreen) {
            win->setScreen(targetScreen);
        }
    }

    lw->setAnchors(targetAnchors);
    lw->setMargins(targetMargins);
    lw->setDesiredSize(QSize(0, 0));

    if (wasVisible && !win->isVisible()) {
        win->show();
        if (!win->flags().testFlag(Qt::WindowDoesNotAcceptFocus)) {
            win->requestActivate();
        }
    }
    if (win->isVisible()) {
        win->requestUpdate();
    }
}

void DockTopBarBackend::positionOsdWindow(QQuickWindow *win, int desiredWidth, int desiredHeight, int bottomMargin)
{
    if (!win) {
        return;
    }
    LayerShellQt::Window *lw = LayerShellQt::Window::get(win);
    if (!lw) {
        return;
    }
    const int safeW = qMax(120, desiredWidth > 0 ? desiredWidth : win->width());
    const int safeH = qMax(40, desiredHeight > 0 ? desiredHeight : win->height());
    lw->setScope(DockHyprlandHelper::isHyprlandActive() ? QStringLiteral("agildodock-topbar-osd")
                                                        : QStringLiteral("on-screen-display"));
    lw->setLayer(LayerShellQt::Window::LayerOverlay);
    lw->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
    lw->setActivateOnShow(false);
    lw->setCloseOnDismissed(false);
    lw->setExclusiveZone(-1);
    lw->setAnchors(LayerShellQt::Window::AnchorBottom);
    lw->setMargins(QMargins(0, 0, 0, qMax(16, bottomMargin)));
    if (QScreen *targetScreen = resolvePopupTargetScreen(m_topBarWindow, m_taskBackend)) {
        lw->setScreen(targetScreen);
        if (win->screen() != targetScreen) {
            win->setScreen(targetScreen);
        }
    }
    if (win->width() != safeW || win->height() != safeH) {
        win->resize(safeW, safeH);
    }
    lw->setDesiredSize(QSize(safeW, safeH));
    if (win->isVisible()) {
        win->requestUpdate();
    }
}

void DockTopBarBackend::syncHyprBlurIgnoreAlpha(qreal surfaceAlpha)
{
    DockHyprlandHelper::updateBarBlurIgnoreAlpha(true, surfaceAlpha);
}

void DockTopBarBackend::setTopBarBlur(QQuickWindow *win, bool enable, int x, int y, int w, int h, int radius)
{
    if (!win || !win->isVisible() || !win->handle()) {
        return;
    }
    if (DockHyprlandHelper::isHyprlandActive()) {
        return;
    }
    const bool isMainBar = (win == m_topBarWindow);
    if (!enable) {
        if (isMainBar && !m_lastTopBarBlurEnabled) {
            return;
        }
        if (isMainBar) {
            m_lastTopBarBlurEnabled = false;
            m_lastTopBarBlurRect = QRect();
            m_lastTopBarBlurRegion = QRegion();
            m_lastTopBarBlurRadius = -1;
        }
        KWindowEffects::enableBlurBehind(win, false);
        commitTopBarWaylandSurface(win);
        win->requestUpdate();
        return;
    }
    const int rw = (w > 0) ? w : win->width();
    const int rh = (h > 0) ? h : win->height();
    if (rw < 8 || rh < 4) {
        if (isMainBar && m_lastTopBarBlurEnabled) {
            m_lastTopBarBlurEnabled = false;
            m_lastTopBarBlurRect = QRect();
            m_lastTopBarBlurRegion = QRegion();
            m_lastTopBarBlurRadius = -1;
            KWindowEffects::enableBlurBehind(win, false);
            commitTopBarWaylandSurface(win);
            win->requestUpdate();
        }
        return;
    }
    const int clampedRadius = qBound(0, radius, qMin(rw, rh) / 2);
    const QRect targetRect(x, y, rw, rh);
    if (isMainBar && m_lastTopBarBlurEnabled && m_lastTopBarBlurRect == targetRect &&
        m_lastTopBarBlurRadius == clampedRadius) {
        return;
    }
    if (isMainBar) {
        m_lastTopBarBlurEnabled = true;
        m_lastTopBarBlurRect = targetRect;
        m_lastTopBarBlurRegion = QRegion();
        m_lastTopBarBlurRadius = clampedRadius;
    }
    if (clampedRadius > 0) {
        QPainterPath path;
        path.addRoundedRect(QRectF(x, y, rw, rh), clampedRadius, clampedRadius);
        const QPolygon poly = path.toFillPolygon().toPolygon();
        if (!poly.isEmpty()) {
            KWindowEffects::enableBlurBehind(win, true, QRegion(poly));
        }
    } else {
        KWindowEffects::enableBlurBehind(win, true, QRegion(targetRect));
    }
    if (win->isVisible()) {
        commitTopBarWaylandSurface(win);
        win->requestUpdate();
    }
}

void DockTopBarBackend::setTopBarBlurRects(QQuickWindow *win, const QVariantList &rects, int radius)
{
    if (!win || !win->isVisible() || !win->handle()) {
        return;
    }
    if (DockHyprlandHelper::isHyprlandActive()) {
        return;
    }

    QRegion combined;
    for (const QVariant &entry : rects) {
        const QVariantMap r = entry.toMap();
        const int rx = qRound(r.value(QStringLiteral("x")).toDouble());
        const int ry = qRound(r.value(QStringLiteral("y")).toDouble());
        const int rw = qRound(r.value(QStringLiteral("width")).toDouble());
        const int rh = qRound(r.value(QStringLiteral("height")).toDouble());
        if (rw < 8 || rh < 4) {
            continue;
        }
        const int clampedRadius = qBound(0, radius, qMin(rw, rh) / 2);
        if (clampedRadius > 0) {
            QPainterPath path;
            path.addRoundedRect(QRectF(rx, ry, rw, rh), clampedRadius, clampedRadius);
            const QPolygon poly = path.toFillPolygon().toPolygon();
            if (!poly.isEmpty()) {
                combined = combined.united(QRegion(poly));
                continue;
            }
        }
        combined = combined.united(QRegion(rx, ry, rw, rh));
    }

    const bool enable = !combined.isEmpty();
    const bool isMainBar = (win == m_topBarWindow);
    if (isMainBar) {
        if (!enable && !m_lastTopBarBlurEnabled) {
            return;
        }
        if (enable && m_lastTopBarBlurEnabled && m_lastTopBarBlurRegion == combined &&
            m_lastTopBarBlurRadius == radius) {
            return;
        }
        m_lastTopBarBlurEnabled = enable;
        m_lastTopBarBlurRect = QRect();
        m_lastTopBarBlurRegion = combined;
        m_lastTopBarBlurRadius = enable ? radius : -1;
    }

    KWindowEffects::enableBlurBehind(win, enable, combined);
    if (win->isVisible()) {
        commitTopBarWaylandSurface(win);
        win->requestUpdate();
    }
}

void DockTopBarBackend::setTopBarPopupOpen(bool open)
{
    if (m_topBarPopupOpen == open) {
        return;
    }
    m_topBarPopupOpen = open;
    if (!open && m_enabled) {
        QTimer::singleShot(40, this, &DockTopBarBackend::refreshActiveWindow);
    }
}

void DockTopBarBackend::refreshActiveWindow()
{
    refreshActiveWindowInternal(true);
}

void DockTopBarBackend::syncForegroundWindowHints()
{
    refreshActiveWindowInternal(false);
}

void DockTopBarBackend::refreshActiveWindowInternal(bool refreshWorkspaces)
{
    if (!m_enabled) {
        return;
    }

    const bool prevFullscreen = m_activeWindowFullscreen;
    const auto syncFullscreenGuards = qScopeGuard([this, prevFullscreen]() {
        if (m_activeWindowFullscreen != prevFullscreen) {
            syncHardwareMonitorState();
            syncCapsLockTimerState();
        }
    });

    QScreen *targetScreen =
        (m_topBarWindow && m_topBarWindow->screen()) ? m_topBarWindow->screen() : QGuiApplication::primaryScreen();
    const QRect screenGeom = targetScreen ? targetScreen->geometry() : QRect();

    PlasmaWaylandManager *wm = PlasmaWaylandManager::instance();
    if (wm && wm->isAvailable()) {
        // Atualiza lista de áreas de trabalho virtuais
        const QVariantList nextDesks = wm->virtualDesktops();
        if (nextDesks != m_virtualDesktops) {
            m_virtualDesktops = nextDesks;
            emit virtualDesktopsChanged();
        }

        const PlasmaWindowInfo active = wm->activeWindow();
        const bool nextFull =
            wm->hasFullscreenWindowOnScreen(screenGeom) || (!active.uuid.isEmpty() && active.isFullscreen());
        const bool nextMax = nextFull || wm->hasMaximizedWindowOnScreen(screenGeom);
        bool nextOverlapsTop = nextMax;
        if (!nextOverlapsTop && !active.uuid.isEmpty() && active.geometry.isValid()) {
            nextOverlapsTop = DockWindowManagement::windowIntersectsDockEdge(active.geometry, screenGeom, 1, 56);
        }

        if (!active.uuid.isEmpty()) {
            QVariantMap meta;
            if (m_taskBackend) {
                meta = m_taskBackend->resolveAppMetadata(active.combinedClassLower(), active.title.toLower(),
                                                         active.procCmdlineLower, active.appId);
            }
            const QString nextName = meta.value(QStringLiteral("name")).toString().isEmpty()
                                         ? (active.appId.isEmpty() ? tr("Área de Trabalho") : active.appId)
                                         : meta.value(QStringLiteral("name")).toString();
            const QString nextIcon = meta.value(QStringLiteral("icon")).toString();
            const QString nextCmd = meta.value(QStringLiteral("cmd")).toString();

            if (m_activeAppName != nextName || m_activeAppIcon != nextIcon || m_activeAppCmd != nextCmd ||
                m_activeWindowUuid != active.uuid || m_activeWindowTitle != active.title ||
                m_activeWindowFullscreen != nextFull || m_activeWindowMaximized != nextMax ||
                m_activeWindowOverlapsTopBar != nextOverlapsTop) {
                m_activeAppName = nextName;
                m_activeAppIcon = nextIcon;
                m_activeAppCmd = nextCmd;
                m_activeWindowUuid = active.uuid;
                m_activeWindowTitle = active.title;
                m_activeWindowFullscreen = nextFull;
                m_activeWindowMaximized = nextMax;
                m_activeWindowOverlapsTopBar = nextOverlapsTop;
                emit activeAppChanged();
            }

            bindActiveAppMenu(active.appMenuServiceName, active.appMenuObjectPath);
            return;
        }

        // Quando Overview/WindowView está ativo no KWin, congela o estado da barra para
        // evitar descida/salto de exclusiveZone ao entrar e sair da Visão de Tarefas.
        if (DockWindowManagement::isKWinOverviewOrWindowViewActive()) {
            return;
        }

        // Quando um popup da própria barra está aberto ou uma janela da própria dock está em foco,
        // preservamos o último app/menu para não piscar para "Área de Trabalho" (mas sempre propagamos tela cheia/maximizada!).
        const bool ownPopupOrSurfaceActive =
            (m_activePopupMenuId >= 0) || m_topBarPopupOpen || (QGuiApplication::focusWindow() != nullptr);
        if (ownPopupOrSurfaceActive && !nextFull) {
            if (m_activeWindowMaximized != nextMax || m_activeWindowOverlapsTopBar != nextOverlapsTop) {
                m_activeWindowMaximized = nextMax;
                m_activeWindowOverlapsTopBar = nextOverlapsTop;
                emit activeAppChanged();
            }
            return;
        }

        const QString desktopLabel = tr("Área de Trabalho");
        if (m_activeWindowFullscreen != nextFull || m_activeWindowMaximized != nextMax ||
            m_activeWindowOverlapsTopBar != nextOverlapsTop || !m_activeWindowUuid.isEmpty() ||
            m_activeAppName != desktopLabel) {
            m_activeAppName = desktopLabel;
            m_activeAppIcon = QStringLiteral("user-desktop");
            m_activeAppCmd.clear();
            m_activeWindowUuid.clear();
            m_activeWindowTitle.clear();
            m_activeWindowFullscreen = nextFull;
            m_activeWindowMaximized = nextMax;
            m_activeWindowOverlapsTopBar = nextOverlapsTop;
            emit activeAppChanged();
        }
        bindActiveAppMenu(QString(), QString());
        return;
    }

    if (DockHyprlandHelper::isHyprlandActive()) {
        if (refreshWorkspaces) {
            refreshHyprlandWorkspaces();
        }

        const HyprClient active = DockHyprlandHelper::getActiveWindow();
        const bool nextFull = active.fullscreen || DockHyprlandHelper::hasFullscreenWindowOnScreen(screenGeom);
        const bool nextMax = nextFull || DockHyprlandHelper::hasMaximizedWindowOnScreen(screenGeom);
        bool nextOverlapsTop = nextMax;
        if (!nextOverlapsTop) {
            nextOverlapsTop = DockHyprlandHelper::hasWindowIntersectingDockEdge(screenGeom, 1, 56);
        }
        if (!active.address.isEmpty()) {
            QVariantMap meta;
            if (m_taskBackend) {
                meta = m_taskBackend->resolveAppMetadata(active.cls.toLower(), active.title.toLower(), QString(),
                                                         active.cls);
            }
            const QString nextName = meta.value(QStringLiteral("name")).toString().isEmpty()
                                         ? active.cls
                                         : meta.value(QStringLiteral("name")).toString();
            const QString nextIcon = meta.value(QStringLiteral("icon")).toString();
            const QString nextCmd = meta.value(QStringLiteral("cmd")).toString();
            if (m_activeAppName != nextName || m_activeAppIcon != nextIcon || m_activeAppCmd != nextCmd ||
                m_activeWindowUuid != active.address || m_activeWindowTitle != active.title ||
                m_activeWindowFullscreen != nextFull || m_activeWindowMaximized != nextMax ||
                m_activeWindowOverlapsTopBar != nextOverlapsTop) {
                m_activeAppName = nextName;
                m_activeAppIcon = nextIcon;
                m_activeAppCmd = nextCmd;
                m_activeWindowUuid = active.address;
                m_activeWindowTitle = active.title;
                m_activeWindowFullscreen = nextFull;
                m_activeWindowMaximized = nextMax;
                m_activeWindowOverlapsTopBar = nextOverlapsTop;
                emit activeAppChanged();
            }
            return;
        }

        const bool ownPopupOrSurfaceActive =
            (m_activePopupMenuId >= 0) || m_topBarPopupOpen || (QGuiApplication::focusWindow() != nullptr);
        if (ownPopupOrSurfaceActive && !nextFull) {
            if (m_activeWindowMaximized != nextMax || m_activeWindowOverlapsTopBar != nextOverlapsTop) {
                m_activeWindowMaximized = nextMax;
                m_activeWindowOverlapsTopBar = nextOverlapsTop;
                emit activeAppChanged();
            }
            return;
        }

        const QString desktopLabel = tr("Área de Trabalho");
        if (m_activeWindowFullscreen != nextFull || m_activeWindowMaximized != nextMax ||
            m_activeWindowOverlapsTopBar != nextOverlapsTop || !m_activeWindowUuid.isEmpty() ||
            m_activeAppName != desktopLabel) {
            m_activeAppName = desktopLabel;
            m_activeAppIcon = QStringLiteral("user-desktop");
            m_activeAppCmd.clear();
            m_activeWindowUuid.clear();
            m_activeWindowTitle.clear();
            m_activeWindowFullscreen = nextFull;
            m_activeWindowMaximized = nextMax;
            m_activeWindowOverlapsTopBar = nextOverlapsTop;
            emit activeAppChanged();
        }
    }
}

void DockTopBarBackend::refreshHyprlandWorkspaces()
{
    if (!m_enabled || !DockHyprlandHelper::isHyprlandActive()) {
        return;
    }
    QScreen *targetScreen =
        (m_topBarWindow && m_topBarWindow->screen()) ? m_topBarWindow->screen() : QGuiApplication::primaryScreen();
    const QString screenName = targetScreen ? targetScreen->name() : QString();
    const QVariantList nextDesks = DockHyprlandHelper::getVirtualDesktops(screenName);
    if (nextDesks != m_virtualDesktops) {
        m_virtualDesktops = nextDesks;
        emit virtualDesktopsChanged();
    }
}

void DockTopBarBackend::bindActiveAppMenu(const QString &service, const QString &path)
{
    if (m_menuService == service && m_menuPath == path) {
        return;
    }

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!m_menuService.isEmpty() && !m_menuPath.isEmpty() && bus.isConnected()) {
        bus.disconnect(m_menuService, m_menuPath, QStringLiteral("com.canonical.dbusmenu"),
                       QStringLiteral("LayoutUpdated"), this, SLOT(onActiveMenuLayoutUpdated(uint, int)));
    }

    m_menuService = service;
    m_menuPath = path;

    if (m_menuService.isEmpty() || m_menuPath.isEmpty()) {
        if (!m_globalMenuItems.isEmpty()) {
            m_globalMenuItems.clear();
            emit globalMenuChanged();
        }
        return;
    }

    if (bus.isConnected()) {
        bus.connect(m_menuService, m_menuPath, QStringLiteral("com.canonical.dbusmenu"),
                    QStringLiteral("LayoutUpdated"), this, SLOT(onActiveMenuLayoutUpdated(uint, int)));
    }
    fetchTopLevelMenuItems(m_menuService, m_menuPath);
}

void DockTopBarBackend::onActiveMenuLayoutUpdated(uint revision, int parentId)
{
    Q_UNUSED(revision);
    if (m_menuService.isEmpty() || m_menuPath.isEmpty()) {
        return;
    }
    if (parentId == 0) {
        fetchTopLevelMenuItems(m_menuService, m_menuPath);
    } else if (parentId == m_activePopupMenuId && m_activePopupService == m_menuService &&
               m_activePopupPath == m_menuPath) {
        fetchDbusMenuSubtree(m_menuService, m_menuPath, parentId, false);
    }
}

void DockTopBarBackend::fetchTopLevelMenuItems(const QString &service, const QString &path)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || service.isEmpty() || path.isEmpty()) {
        return;
    }

    const quint64 seq = ++m_topLevelFetchSeq;
    QDBusMessage msg = QDBusMessage::createMethodCall(service, path, QStringLiteral("com.canonical.dbusmenu"),
                                                      QStringLiteral("GetLayout"));
    msg << static_cast<int>(0) << static_cast<int>(1) << QStringList();

    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1200), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, seq, service, path]() {
        const QDBusMessage reply = watcher->reply();
        watcher->deleteLater();
        if (seq != m_topLevelFetchSeq || service != m_menuService || path != m_menuPath) {
            return;
        }
        const QVariantList raw = extractDbusMenuChildren(reply);
        QVariantList filtered;
        filtered.reserve(raw.size());
        for (const QVariant &v : raw) {
            const QVariantMap m = v.toMap();
            if (!m.value(QStringLiteral("isSeparator")).toBool() &&
                !m.value(QStringLiteral("label")).toString().isEmpty()) {
                filtered.append(m);
            }
        }
        if (filtered != m_globalMenuItems) {
            m_globalMenuItems = std::move(filtered);
            emit globalMenuChanged();
        }
    });
}

void DockTopBarBackend::requestGlobalMenuPopup(int menuId)
{
    if (m_menuService.isEmpty() || m_menuPath.isEmpty() || menuId < 0) {
        return;
    }
    requestDbusMenuPopup(m_menuService, m_menuPath, menuId);
}

void DockTopBarBackend::requestDbusMenuPopup(const QString &service, const QString &menuPath, int parentId)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || service.isEmpty() || menuPath.isEmpty()) {
        return;
    }

    const bool isTray = (service != m_menuService || menuPath != m_menuPath);
    m_activePopupService = service;
    m_activePopupPath = menuPath;
    // Só marca m_activePopupMenuId para menus globais (cujo host já está aberto).
    // Para menus da bandeja SNI, evita envenenar ownPopupOrSurfaceActive caso o app
    // retorne erro, timeout ou lista vazia; quando o popup da bandeja abrir de fato,
    // m_topBarPopupOpen protege o estado ativo normalmente.
    m_activePopupMenuId = isTray ? -1 : parentId;

    // Notifica AboutToShow para apps que populam submenus sob demanda (Qt/KDE/GTK).
    QDBusMessage aboutMsg = QDBusMessage::createMethodCall(service, menuPath, QStringLiteral("com.canonical.dbusmenu"),
                                                           QStringLiteral("AboutToShow"));
    aboutMsg << parentId;

    const quint64 seq = ++m_popupFetchSeq;
    auto *aboutWatcher = new QDBusPendingCallWatcher(bus.asyncCall(aboutMsg, 600), this);
    connect(aboutWatcher, &QDBusPendingCallWatcher::finished, this,
            [this, aboutWatcher, seq, service, menuPath, parentId, isTray]() {
                aboutWatcher->deleteLater();
                if (seq != m_popupFetchSeq) {
                    return;
                }
                fetchDbusMenuSubtree(service, menuPath, parentId, isTray);
            });
}

void DockTopBarBackend::fetchDbusMenuSubtree(const QString &service, const QString &path, int parentId,
                                             bool isTrayPopup)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }

    const quint64 seq = m_popupFetchSeq;
    QDBusMessage msg = QDBusMessage::createMethodCall(service, path, QStringLiteral("com.canonical.dbusmenu"),
                                                      QStringLiteral("GetLayout"));
    msg << parentId << static_cast<int>(2) << QStringList();

    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(msg, 1200), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, seq, service, path, isTrayPopup]() {
        const QDBusMessage reply = watcher->reply();
        watcher->deleteLater();
        if (seq != m_popupFetchSeq) {
            return;
        }
        m_popupMenuItems = extractDbusMenuChildren(reply);
        emit popupMenuChanged();
        if (isTrayPopup && !m_popupMenuItems.isEmpty()) {
            emit trayMenuReady(service, path);
        }
    });
}

void DockTopBarBackend::requestNestedSubmenu(int submenuId)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || m_activePopupService.isEmpty() || m_activePopupPath.isEmpty() || submenuId <= 0) {
        return;
    }

    const QString service = m_activePopupService;
    const QString path = m_activePopupPath;

    QDBusMessage aboutMsg = QDBusMessage::createMethodCall(service, path, QStringLiteral("com.canonical.dbusmenu"),
                                                           QStringLiteral("AboutToShow"));
    aboutMsg << submenuId;

    auto *aboutWatcher = new QDBusPendingCallWatcher(bus.asyncCall(aboutMsg, 600), this);
    connect(aboutWatcher, &QDBusPendingCallWatcher::finished, this, [this, aboutWatcher, service, path, submenuId]() {
        aboutWatcher->deleteLater();
        if (service != m_activePopupService || path != m_activePopupPath) {
            return;
        }
        QDBusMessage layoutMsg = QDBusMessage::createMethodCall(service, path, QStringLiteral("com.canonical.dbusmenu"),
                                                                QStringLiteral("GetLayout"));
        layoutMsg << submenuId << static_cast<int>(2) << QStringList();
        auto *layoutWatcher =
            new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(layoutMsg, 1200), this);
        connect(layoutWatcher, &QDBusPendingCallWatcher::finished, this,
                [this, layoutWatcher, service, path, submenuId]() {
                    const QDBusMessage reply = layoutWatcher->reply();
                    layoutWatcher->deleteLater();
                    if (service != m_activePopupService || path != m_activePopupPath) {
                        return;
                    }
                    const QVariantList items = extractDbusMenuChildren(reply);
                    emit nestedSubmenuReady(submenuId, items);
                });
    });
}

void DockTopBarBackend::triggerActivePopupItem(int itemId)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || m_activePopupService.isEmpty() || m_activePopupPath.isEmpty()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        m_activePopupService, m_activePopupPath, QStringLiteral("com.canonical.dbusmenu"), QStringLiteral("Event"));
    msg << itemId << QStringLiteral("clicked") << QVariant::fromValue(QDBusVariant(QVariant(0)))
        << static_cast<uint>(QDateTime::currentSecsSinceEpoch());
    bus.asyncCall(msg);
}

void DockTopBarBackend::closeActivePopupMenu()
{
    m_activePopupMenuId = -1;
    m_activePopupService.clear();
    m_activePopupPath.clear();
    if (!m_popupMenuItems.isEmpty()) {
        m_popupMenuItems.clear();
    }
    emit popupMenuChanged();
}
