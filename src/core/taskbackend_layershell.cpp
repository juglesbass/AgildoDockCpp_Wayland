#include "taskbackend.h"
#include "dock_hyprland_helper.h"
#include "plasma_wayland_manager.h"

#include <QGuiApplication>
#include <QMetaObject>
#include <QPainterPath>
#include <QPolygon>
#include <QRegion>
#include <QScreen>
#include <wayland-client.h>
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
#include <QtGui/qpa/qplatformwindow_p.h>
#endif

#include <KWindowEffects>
#include <LayerShellQt/Window>

static bool commitWaylandWindowInputRegion(QWindow *window);

bool TaskBackend::isUsableWaylandScreen(const QScreen *screen)
{
    if (!screen) {
        return false;
    }
    const QRect geom = screen->geometry();
    if (geom.width() <= 0 || geom.height() <= 0) {
        return false;
    }
    if (QGuiApplication::platformName().contains(QStringLiteral("wayland"), Qt::CaseInsensitive)) {
        if (screen->name().trimmed().isEmpty()) {
            return false;
        }
#if QT_CONFIG(wayland)
        auto *waylandScreen = screen->nativeInterface<QNativeInterface::QWaylandScreen>();
        if (!waylandScreen || !waylandScreen->output()) {
            return false;
        }
#endif
    }
    return true;
}

static QScreen *firstUsableScreen()
{
    if (QScreen *primary = QGuiApplication::primaryScreen(); TaskBackend::isUsableWaylandScreen(primary)) {
        return primary;
    }
    const QList<QScreen *> screens = QGuiApplication::screens();
    for (QScreen *sc : screens) {
        if (TaskBackend::isUsableWaylandScreen(sc)) {
            return sc;
        }
    }
    return nullptr;
}

static LayerShellQt::Window::Anchor singleAnchorEdge(LayerShellQt::Window::Anchors anchors)
{
    if (anchors.testFlag(LayerShellQt::Window::AnchorTop) && !anchors.testFlag(LayerShellQt::Window::AnchorBottom)) {
        return LayerShellQt::Window::AnchorTop;
    }
    if (anchors.testFlag(LayerShellQt::Window::AnchorLeft) && !anchors.testFlag(LayerShellQt::Window::AnchorRight)) {
        return LayerShellQt::Window::AnchorLeft;
    }
    if (anchors.testFlag(LayerShellQt::Window::AnchorRight) && !anchors.testFlag(LayerShellQt::Window::AnchorLeft)) {
        return LayerShellQt::Window::AnchorRight;
    }
    return LayerShellQt::Window::AnchorBottom;
}

void TaskBackend::applyLayerShellKeyboardMode(int keyboardMode)
{
    if (!m_mainWindow) {
        return;
    }
    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(m_mainWindow);
    if (!layerWindow) {
        return;
    }
    int clamped = qBound(0, keyboardMode, 2);
    layerWindow->setKeyboardInteractivity(static_cast<LayerShellQt::Window::KeyboardInteractivity>(clamped));
    m_mainWindow->requestUpdate();
}

void TaskBackend::setLayerShellActivateOnShow(bool activate)
{
    if (!m_mainWindow) {
        return;
    }
    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(m_mainWindow);
    if (!layerWindow) {
        return;
    }
    layerWindow->setActivateOnShow(activate);
    m_mainWindow->requestUpdate();
}

void TaskBackend::syncHyprBlurIgnoreAlpha(qreal surfaceAlpha)
{
    DockHyprlandHelper::updateBarBlurIgnoreAlpha(false, surfaceAlpha);
}

void TaskBackend::applyLayerShellEdge(int edge)
{
    m_dockEdge = qBound(0, edge, 3);
    if (!m_mainWindow) {
        return;
    }
    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(m_mainWindow);
    if (!layerWindow) {
        return;
    }
    LayerShellQt::Window::Anchors anchors = LayerShellQt::Window::AnchorBottom;
    switch (edge) {
    case 1: // Top
        anchors = LayerShellQt::Window::AnchorTop;
        break;
    case 2: // Left
        anchors = LayerShellQt::Window::AnchorLeft;
        break;
    case 3: // Right
        anchors = LayerShellQt::Window::AnchorRight;
        break;
    case 0: // Bottom
    default:
        anchors = LayerShellQt::Window::AnchorBottom;
        break;
    }
    if (layerWindow->anchors() == anchors) {
        return;
    }

    // No KWin Wayland, mudar a âncora de uma zwlr_layer_surface_v1 já mapeada deixa o
    // org_kde_kwin_blur e a geometria de superfície desatualizados (quadrado grande de blur).
    // Remapear a janela limpa o blur antigo e garante a nova borda com dimensões corretas.
    const bool wasVisible = m_mainWindow->isVisible();
    clearBlurRegion();
    m_hasPointerMask = false;
    m_lastPointerMaskUsesRect = false;
    m_lastPointerMaskExcludeTop = -1;
    m_lastPointerMaskRect = QRect();
    m_lastPointerMaskAnchors = -1;
    if (wasVisible) {
        m_mainWindow->hide();
    }
    layerWindow->setAnchors(anchors);
    layerWindow->setExclusiveEdge(singleAnchorEdge(anchors));
    m_hasLastBlur = false;
    if (wasVisible) {
        m_mainWindow->show();
    }
    m_mainWindow->requestUpdate();
}

void TaskBackend::applyLayerShellScreen(const QString &screenName)
{
    const QString desired = screenName.trimmed();
    m_desiredScreenName = desired;

    if (!m_mainWindow) {
        return;
    }
    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(m_mainWindow);
    if (!layerWindow) {
        return;
    }

    // Durante DPMS ou hotplug total de monitores, o QtWaylandClient cria uma tela placeholder
    // sem wl_output real: nunca mapeamos zwlr_layer_surface_v1 sobre ela.
    QScreen *fallbackUsable = firstUsableScreen();
    if (!fallbackUsable) {
        if (m_mainWindow->isVisible()) {
            m_suspendedForNoScreen = true;
            clearBlurRegion();
            m_mainWindow->hide();
        }
        m_hasLastBlur = false;
        m_hasPointerMask = false;
        m_lastPointerMaskUsesRect = false;
        m_lastPointerMaskRect = QRect();
        m_appliedScreenName.clear();
        return;
    }

    const bool shouldRestoreAfterDpms = m_suspendedForNoScreen && !m_dockFullscreenHidden;

    if (desired == QLatin1String("__active__")) {
        if (!shouldRestoreAfterDpms && m_appliedScreenName == desired && layerWindow->wantsToBeOnActiveScreen()) {
            return;
        }
        const bool wasVisible = m_mainWindow->isVisible() || shouldRestoreAfterDpms;
        if (m_mainWindow->isVisible()) {
            m_mainWindow->hide();
        }
        layerWindow->setWantsToBeOnActiveScreen(true);
        m_appliedScreenName = desired;
        m_suspendedForNoScreen = false;
        m_hasLastBlur = false;
        m_hasPointerMask = false;
        if (wasVisible && !m_dockFullscreenHidden) {
            m_mainWindow->show();
        } else {
            m_mainWindow->requestUpdate();
        }
        return;
    }

    QScreen *target = nullptr;
    if (!desired.isEmpty()) {
        const QList<QScreen *> screens = QGuiApplication::screens();
        for (QScreen *sc : screens) {
            if (isUsableWaylandScreen(sc) && sc->name() == desired) {
                target = sc;
                break;
            }
        }
    }
    if (!target) {
        target = fallbackUsable;
    }

    const QString resolvedName = target->name();
    if (!shouldRestoreAfterDpms && !layerWindow->wantsToBeOnActiveScreen() && layerWindow->screen() == target &&
        m_mainWindow->screen() == target && m_appliedScreenName == resolvedName) {
        return;
    }

    const bool wasVisible = m_mainWindow->isVisible() || shouldRestoreAfterDpms;
    if (m_mainWindow->isVisible()) {
        m_mainWindow->hide();
    }
    layerWindow->setWantsToBeOnActiveScreen(false);
    layerWindow->setScreen(target);
    m_mainWindow->setScreen(target);
    m_appliedScreenName = resolvedName;
    m_suspendedForNoScreen = false;
    m_hasLastBlur = false;
    m_hasPointerMask = false;
    if (wasVisible && !m_dockFullscreenHidden) {
        m_mainWindow->show();
    } else {
        m_mainWindow->requestUpdate();
    }
}

bool TaskBackend::isHyprland() const
{
    return DockHyprlandHelper::isHyprlandActive();
}

void TaskBackend::initLayerShellPopup(QQuickWindow *win, const QString &scopeName, bool acceptFocus)
{
    if (!win) {
        return;
    }
    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(win);
    if (layerWindow) {
        const bool isHypr = DockHyprlandHelper::isHyprlandActive();
        const bool isHyprAppMenu =
            isHypr &&
            (scopeName == QLatin1String("agildodock-appmenu") || scopeName == QLatin1String("agildodock-contextmenu") ||
             scopeName == QLatin1String("agildodock-stack")) &&
            acceptFocus;
        const QString effectiveScope =
            (!isHypr && scopeName == QLatin1String("agildodock-preview")) ? QStringLiteral("tooltip") : scopeName;
        layerWindow->setScope(effectiveScope);
        layerWindow->setLayer(LayerShellQt::Window::LayerOverlay);
        // No Hyprland com input:follow_mouse=1 (padrão), um overlay OnDemand menor que a tela
        // perde foco ao cruzar janelas entre a doca e o menu central. Cobrir o monitor inteiro
        // com backdrop transparente + KeyboardInteractivityExclusive mantém o foco e fecha ao
        // clicar fora ou pressionar Esc.
        if (isHyprAppMenu) {
            layerWindow->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityExclusive);
            layerWindow->setAnchors(LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) |
                                    LayerShellQt::Window::AnchorBottom | LayerShellQt::Window::AnchorLeft |
                                    LayerShellQt::Window::AnchorRight);
            layerWindow->setMargins(QMargins(0, 0, 0, 0));
        } else {
            layerWindow->setKeyboardInteractivity(acceptFocus ? LayerShellQt::Window::KeyboardInteractivityOnDemand
                                                              : LayerShellQt::Window::KeyboardInteractivityNone);
            layerWindow->setAnchors(LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorBottom) |
                                    LayerShellQt::Window::AnchorLeft);
        }
        layerWindow->setCloseOnDismissed(true);
        layerWindow->setExclusiveZone(-1);
        if (m_mainWindow && m_mainWindow->screen()) {
            layerWindow->setScreen(m_mainWindow->screen());
            if (win->screen() != m_mainWindow->screen()) {
                win->setScreen(m_mainWindow->screen());
            }
        }
    }
}

void TaskBackend::repositionLayerShellPopup(QQuickWindow *win, int edge, int marginX, int marginY)
{
    if (!win) {
        return;
    }
    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(win);
    if (!layerWindow) {
        return;
    }
    if (m_mainWindow && m_mainWindow->screen() && (!win->isVisible() || win->screen() != m_mainWindow->screen())) {
        layerWindow->setScreen(m_mainWindow->screen());
        if (win->screen() != m_mainWindow->screen()) {
            win->setScreen(m_mainWindow->screen());
        }
    }

    LayerShellQt::Window::Anchors anchors =
        LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorBottom) | LayerShellQt::Window::AnchorLeft;
    QMargins margins(0, 0, 0, 0);

    if (edge == 5) { // Overlay em tela cheia (ex.: Menu de Aplicativos no Hyprland com backdrop transparente)
        anchors = LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) | LayerShellQt::Window::AnchorBottom |
                  LayerShellQt::Window::AnchorLeft | LayerShellQt::Window::AnchorRight;
        margins = QMargins(0, 0, 0, 0);
    } else if (edge == 4) { // Centralizado horizontalmente no ecrã (estilo Spotlight / Apps macOS Tahoe)
        anchors = LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop);
        margins = QMargins(0, qMax(0, marginY), 0, 0);
    } else if (edge == 1) { // Top
        anchors = LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop) | LayerShellQt::Window::AnchorLeft;
        margins = QMargins(marginX, marginY, 0, 0);
    } else if (edge == 2) { // Left
        anchors = LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorLeft) | LayerShellQt::Window::AnchorTop;
        margins = QMargins(marginX, marginY, 0, 0);
    } else if (edge == 3) { // Right
        anchors = LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorRight) | LayerShellQt::Window::AnchorTop;
        margins = QMargins(0, marginY, marginX, 0);
    } else { // Bottom
        anchors = LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorBottom) | LayerShellQt::Window::AnchorLeft;
        margins = QMargins(marginX, 0, 0, marginY);
    }
    layerWindow->setAnchors(anchors);
    layerWindow->setMargins(margins);
    if (edge != 5 && win->width() > 0 && win->height() > 0) {
        layerWindow->setDesiredSize(win->size());
    }
    if (win->isVisible()) {
        if (!commitWaylandWindowInputRegion(win)) {
            win->requestUpdate();
        }
    } else {
        win->requestUpdate();
    }
}

void TaskBackend::updateExclusiveZone(int size)
{
    if (!m_mainWindow) {
        return;
    }

    const int effectiveSize = m_dockFullscreenHidden ? 0 : qMax(0, size);
    m_lastExclusiveZone = effectiveSize;
    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(m_mainWindow);
    if (layerWindow) {
        const LayerShellQt::Window::Anchor edge = singleAnchorEdge(layerWindow->anchors());
        const bool edgeChanged = (effectiveSize > 0 && layerWindow->exclusiveEdge() != edge);
        if (layerWindow->exclusionZone() == effectiveSize && !edgeChanged) {
            return;
        }
        if (effectiveSize > 0) {
            layerWindow->setExclusiveEdge(edge);
        }
        layerWindow->setExclusiveZone(effectiveSize);
        if (m_mainWindow->isVisible()) {
            // zwlr_layer_surface_v1.set_exclusive_zone é double-buffered: em cena QML parada,
            // requestUpdate() não força wl_surface.commit() e o KWin só aplica o recorte depois.
            if (!commitWaylandWindowInputRegion(m_mainWindow)) {
                m_mainWindow->requestUpdate();
            }
        }
    }
}

void TaskBackend::setDockFullscreenHidden(bool hidden, int restoreExclusiveZone)
{
    if (m_dockFullscreenHidden == hidden) {
        return;
    }
    m_dockFullscreenHidden = hidden;

    if (!m_mainWindow) {
        return;
    }

    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(m_mainWindow);
    if (hidden) {
        clearBlurRegion();
        if (layerWindow) {
            layerWindow->setExclusiveZone(0);
        }
        if (m_mainWindow->isVisible()) {
            m_mainWindow->hide();
        }
    } else {
        if (layerWindow) {
            layerWindow->setLayer(DockHyprlandHelper::isHyprlandActive() ? LayerShellQt::Window::LayerOverlay
                                                                         : LayerShellQt::Window::LayerTop);
            layerWindow->setCloseOnDismissed(false);
            if (restoreExclusiveZone >= 0) {
                if (restoreExclusiveZone > 0) {
                    layerWindow->setExclusiveEdge(singleAnchorEdge(layerWindow->anchors()));
                }
                layerWindow->setExclusiveZone(restoreExclusiveZone);
            }
        }
        m_hasLastBlur = false;
        m_hasPointerMask = false;
        m_lastPointerMaskUsesRect = false;
        m_lastPointerMaskRect = QRect();
        if (!m_mainWindow->isVisible()) {
            m_mainWindow->show();
        }
        m_mainWindow->requestUpdate();
    }
}

static wl_surface *waylandSurfaceForWindow(QWindow *window)
{
    if (!window) {
        return nullptr;
    }
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    if (auto *waylandWindow = window->nativeInterface<QNativeInterface::Private::QWaylandWindow>()) {
        return waylandWindow->surface();
    }
#endif
    return nullptr;
}

static bool commitWaylandWindowInputRegion(QWindow *window)
{
    wl_surface *surface = waylandSurfaceForWindow(window);
    if (!surface) {
        return false;
    }
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
    wl_surface_commit(surface);
    if (auto *waylandApp = qGuiApp ? qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>() : nullptr) {
        if (wl_display *display = waylandApp->display()) {
            wl_display_flush(display);
        }
    }
    return true;
#else
    return false;
#endif
}

void TaskBackend::setPointerInputExcludeTop(int excludeTopPixels)
{
    if (!m_mainWindow) {
        return;
    }

    if (!QGuiApplication::platformName().contains(QStringLiteral("wayland"), Qt::CaseInsensitive)) {
        return;
    }

    if (!waylandSurfaceForWindow(m_mainWindow)) {
        m_hasPointerMask = false;
        return;
    }

    const int w = m_mainWindow->width();
    const int h = m_mainWindow->height();
    LayerShellQt::Window *layerWindow = LayerShellQt::Window::get(m_mainWindow);
    const LayerShellQt::Window::Anchors anchors =
        layerWindow ? layerWindow->anchors() : LayerShellQt::Window::AnchorBottom;
    const int effectiveExclude = (w <= 10 || h <= 10 || excludeTopPixels <= 0) ? 0 : excludeTopPixels;
    const QSize curSize(w, h);
    const int anchorsInt = static_cast<int>(anchors);

    // Evita reenviar wl_surface.set_input_region + commit quando a máscara não mudou.
    if (m_hasPointerMask && !m_lastPointerMaskUsesRect && m_lastPointerMaskExcludeTop == effectiveExclude &&
        m_lastPointerMaskWindowSize == curSize && m_lastPointerMaskAnchors == anchorsInt) {
        return;
    }

    if (effectiveExclude <= 0) {
        m_mainWindow->setMask(QRegion());
    } else {
        QRegion maskRegion;
        if (anchors.testFlag(LayerShellQt::Window::AnchorBottom)) {
            const int safeY = qBound(0, effectiveExclude, h - 10);
            maskRegion = QRegion(0, safeY, w, h - safeY);
        } else if (anchors.testFlag(LayerShellQt::Window::AnchorTop)) {
            const int safeH = qMax(10, h - effectiveExclude);
            maskRegion = QRegion(0, 0, w, safeH);
        } else if (anchors.testFlag(LayerShellQt::Window::AnchorLeft)) {
            const int safeW = qMax(10, w - effectiveExclude);
            maskRegion = QRegion(0, 0, safeW, h);
        } else if (anchors.testFlag(LayerShellQt::Window::AnchorRight)) {
            const int safeX = qBound(0, effectiveExclude, w - 10);
            maskRegion = QRegion(safeX, 0, w - safeX, h);
        } else {
            maskRegion = QRegion(0, 0, w, h);
        }
        m_mainWindow->setMask(maskRegion);
    }

    // QWaylandWindow::setMask() envia wl_surface.set_input_region sem wl_surface.commit();
    // em cena QML parada, requestUpdate() não faz swap/commit e o compositor nunca aplica a máscara.
    if (commitWaylandWindowInputRegion(m_mainWindow)) {
        m_hasPointerMask = true;
        m_lastPointerMaskUsesRect = false;
        m_lastPointerMaskExcludeTop = effectiveExclude;
        m_lastPointerMaskRect = QRect();
        m_lastPointerMaskWindowSize = curSize;
        m_lastPointerMaskAnchors = anchorsInt;
    } else {
        m_hasPointerMask = false;
        m_mainWindow->requestUpdate();
    }
}

void TaskBackend::setPointerInputRect(int x, int y, int w, int h)
{
    if (!m_mainWindow) {
        return;
    }

    if (!QGuiApplication::platformName().contains(QStringLiteral("wayland"), Qt::CaseInsensitive)) {
        return;
    }

    if (!waylandSurfaceForWindow(m_mainWindow)) {
        m_hasPointerMask = false;
        return;
    }

    const int winW = m_mainWindow->width();
    const int winH = m_mainWindow->height();
    const QSize curSize(winW, winH);

    QRect clamped;
    if (winW > 10 && winH > 10 && w > 0 && h > 0) {
        const int rx = qBound(0, x, winW - 1);
        const int ry = qBound(0, y, winH - 1);
        const int rw = qBound(1, w - (rx - x), winW - rx);
        const int rh = qBound(1, h - (ry - y), winH - ry);
        clamped = QRect(rx, ry, rw, rh);
        if (clamped == QRect(0, 0, winW, winH)) {
            clamped = QRect();
        }
    }

    if (m_hasPointerMask && m_lastPointerMaskUsesRect && m_lastPointerMaskRect == clamped &&
        m_lastPointerMaskWindowSize == curSize) {
        return;
    }

    if (clamped.isEmpty()) {
        m_mainWindow->setMask(QRegion());
    } else {
        m_mainWindow->setMask(QRegion(clamped));
    }

    // Durante animações ativas (onda ou deslize), o swapBuffers do próximo VSync já
    // commita a superfície Wayland com a nova input_region; chamar wl_surface_commit()
    // manualmente fora de fase causava perda de frame logo ao revelar a doca.
    if (m_dockWaveAnimating) {
        m_hasPointerMask = true;
        m_lastPointerMaskUsesRect = true;
        m_lastPointerMaskExcludeTop = -1;
        m_lastPointerMaskRect = clamped;
        m_lastPointerMaskWindowSize = curSize;
        m_mainWindow->requestUpdate();
        return;
    }

    // Garante que wl_surface.set_input_region (estado double-buffered no Wayland) entre em vigor
    // imediatamente no compositor mesmo com a doca parada (sem frame QSG sujo).
    if (commitWaylandWindowInputRegion(m_mainWindow)) {
        m_hasPointerMask = true;
        m_lastPointerMaskUsesRect = true;
        m_lastPointerMaskExcludeTop = -1;
        m_lastPointerMaskRect = clamped;
        m_lastPointerMaskWindowSize = curSize;
    } else {
        m_hasPointerMask = false;
        m_mainWindow->requestUpdate();
    }
}

bool TaskBackend::areaHasWindowBehind(int x, int y, int w, int h) const
{
    if (w <= 0 || h <= 0) {
        return false;
    }
    if (DockHyprlandHelper::isHyprlandActive()) {
        return DockHyprlandHelper::areaCoveredByWindow(QRect(x, y, w, h));
    }
    if (isPlasmaWaylandNativeActive()) {
        return m_waylandManager->areaCoveredByWindow(QRect(x, y, w, h));
    }
    // Falha fechada em compositores sem geometria de janelas disponível.
    return true;
}

void TaskBackend::setBlurRegion(int x, int y, int w, int h, int radius, bool immediate, int trapezoidSlant)
{
    if (DockHyprlandHelper::isHyprlandActive()) {
        return;
    }
    m_pendingBlurX = x;
    m_pendingBlurY = y;
    m_pendingBlurW = w;
    m_pendingBlurH = h;
    m_pendingBlurRadius = radius;
    m_pendingBlurSlant = trapezoidSlant;

    if (immediate) {
        m_blurFlushPending = false;
        // Durante animações ativas, o próximo swapBuffers do QtQuick já commita a superfície
        // em sincronia com o VSync — evitar wl_surface_commit/wl_display_flush extra fora de fase.
        flushBlurRegionWithCommit(false);
        return;
    }

    if (!m_blurFlushPending) {
        m_blurFlushPending = true;
        QMetaObject::invokeMethod(this, "flushBlurRegion", Qt::QueuedConnection);
    }
}

void TaskBackend::flushBlurRegion()
{
    flushBlurRegionWithCommit(true);
}

void TaskBackend::flushBlurRegionWithCommit(bool allowManualCommit)
{
    m_blurFlushPending = false;
    if (DockHyprlandHelper::isHyprlandActive()) {
        return;
    }
    if (m_dockFullscreenHidden || !m_mainWindow || !m_mainWindow->isVisible()) {
        return;
    }

    // Ignora frames fantasmas ou layout inválido vindo do QML
    if (m_pendingBlurW < 10 || m_pendingBlurH < 10) {
        return;
    }

    int safeX = qMax(0, m_pendingBlurX);
    int safeY = qMax(0, m_pendingBlurY);
    int adjW = m_pendingBlurW - (safeX - m_pendingBlurX);
    int adjH = m_pendingBlurH - (safeY - m_pendingBlurY);

    int safeW = qBound(0, adjW, m_mainWindow->width() - safeX);
    int safeH = qBound(0, adjH, m_mainWindow->height() - safeY);

    if (safeW < 4 || safeH < 4) {
        clearBlurRegion();
        return;
    }

    // Mesmo retângulo visual — sem expandir (expansão criava “fade”/halo em toda a borda).
    // +1 no raio cobre o AA dos cantos sem blur a extravasar nas arestas retas.
    const int radius = qBound(0, m_pendingBlurRadius + 1, qMin(safeW, safeH) / 2);

    if (m_hasLastBlur && m_lastBlurX == safeX && m_lastBlurY == safeY && m_lastBlurW == safeW && m_lastBlurH == safeH &&
        m_lastBlurRadius == radius && m_lastBlurSlant == m_pendingBlurSlant) {
        return;
    }

    m_hasLastBlur = true;
    m_lastBlurX = safeX;
    m_lastBlurY = safeY;
    m_lastBlurW = safeW;
    m_lastBlurH = safeH;
    m_lastBlurRadius = radius;
    m_lastBlurSlant = m_pendingBlurSlant;

    QPolygon poly;
    if (m_pendingBlurSlant != 0) {
        const int s = qBound(0, qAbs(m_pendingBlurSlant), qMax(0, (safeW / 2) - 4));
        const int lipH = qMax(4, qMin(10, qRound(safeH * 0.22)));
        if (m_pendingBlurSlant > 0) {
            // Borda inferior (trapézio de 4 lados alinhado com o contorno QML)
            poly << QPoint(safeX + s, safeY) << QPoint(safeX + safeW - s, safeY)
                 << QPoint(safeX + safeW, safeY + safeH - lipH) << QPoint(safeX, safeY + safeH - lipH);
        } else {
            // Borda superior (trapézio invertido de 4 lados alinhado com o contorno QML)
            poly << QPoint(safeX, safeY + lipH) << QPoint(safeX + safeW, safeY + lipH)
                 << QPoint(safeX + safeW - s, safeY + safeH) << QPoint(safeX + s, safeY + safeH);
        }
    } else {
        // Polígono arredondado; dimensões inteiras evitam cantos “partidos” no KWin
        QPainterPath path;
        path.addRoundedRect(QRectF(safeX, safeY, safeW, safeH), radius, radius);
        poly = path.toFillPolygon().toPolygon();
    }
    if (poly.isEmpty()) {
        return;
    }
    KWindowEffects::enableBlurBehind(m_mainWindow, true, QRegion(poly));
    if (allowManualCommit && !m_dockWaveAnimating) {
        commitWaylandWindowInputRegion(m_mainWindow);
    }
}

void TaskBackend::clearBlurRegion()
{
    m_blurFlushPending = false;
    if (DockHyprlandHelper::isHyprlandActive()) {
        return;
    }
    m_hasLastBlur = false;
    m_pendingBlurW = 0;
    m_pendingBlurH = 0;
    m_pendingBlurX = 0;
    m_pendingBlurY = 0;
    m_pendingBlurRadius = 0;
    m_pendingBlurSlant = 0;
    m_lastBlurX = -1;
    m_lastBlurY = -1;
    m_lastBlurW = -1;
    m_lastBlurH = -1;
    m_lastBlurRadius = -1;
    m_lastBlurSlant = -1;
    if (!m_mainWindow) {
        return;
    }
    KWindowEffects::enableBlurBehind(m_mainWindow, false, QRegion());
    commitWaylandWindowInputRegion(m_mainWindow);
}

void TaskBackend::enableWindowBlur(QQuickWindow *win, bool enable, int x, int y, int w, int h, int radius)
{
    if (!win) {
        return;
    }
    if (!win->isVisible() || !win->handle() || win->width() <= 10 || win->height() <= 10) {
        return;
    }

    if (!enable) {
        KWindowEffects::enableBlurBehind(win, false);
        commitWaylandWindowInputRegion(win);
        win->requestUpdate();
        return;
    }

    if (w <= 0 || h <= 0) {
        w = win->width();
        h = win->height();
        x = 0;
        y = 0;
    }

    if (w < 10 || h < 10) {
        return;
    }

    if (radius > 0 && (x > 2 || y > 2 || w < win->width() - 4 || h < win->height() - 4)) {
        QPainterPath path;
        path.addRoundedRect(QRectF(x, y, w, h), radius, radius);
        QPolygon poly = path.toFillPolygon().toPolygon();
        KWindowEffects::enableBlurBehind(win, true, QRegion(poly));
    } else {
        KWindowEffects::enableBlurBehind(win, true);
    }
    commitWaylandWindowInputRegion(win);
    win->requestUpdate();
}
