import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami

// Barra Superior Liquid Glass integrada à AgildoDock.
// Suporta estilo Clássica macOS (full-width) e estilo Flutuante/Ilha (cápsula combinando com a dock).
Window {
    id: topBarWin

    required property var dock

    readonly property bool isFloating: dock.liveTopBarStyle === 1
    readonly property bool isLightTheme: dock.liveThemeMode === 1
    readonly property bool isLiquidGlassStyle: dock.liveBg3dStyle !== 0 && dock.livePresetName === "Liquid Glass"

    readonly property int effectiveBarHeight: Math.max(22, Math.min(52, Math.round(dock.liveTopBarHeight)))
    readonly property real barScale: effectiveBarHeight / 26.0
    readonly property int barFontPrimaryPx: Math.max(15, Math.min(effectiveBarHeight - 4, Math.round(effectiveBarHeight * 0.62)))
    readonly property int barFontSecondaryPx: Math.max(14, Math.min(effectiveBarHeight - 5, Math.round(effectiveBarHeight * 0.58)))
    readonly property int barFontWorkspacePx: Math.max(12, Math.min(effectiveBarHeight - 6, Math.round(effectiveBarHeight * 0.54)))
    readonly property int barHwLabelPx: Math.max(12, Math.min(effectiveBarHeight - 6, Math.round(effectiveBarHeight * 0.48)))
    readonly property int barHwValuePx: Math.max(14, Math.min(effectiveBarHeight - 4, Math.round(effectiveBarHeight * 0.60)))
    readonly property int barHwNetValuePx: Math.max(13, Math.min(effectiveBarHeight - 5, Math.round(effectiveBarHeight * 0.56)))
    readonly property int barIconPx: Math.max(15, Math.min(effectiveBarHeight - 4, Math.round(effectiveBarHeight * 0.64)))
    readonly property int trayIconSize: Math.max(16, Math.min(effectiveBarHeight - 4, Math.round(effectiveBarHeight * 0.68)))
    readonly property int floatingTopMargin: 6
    readonly property int floatingSideMargin: 12
    readonly property int barCornerRadius: isFloating ? Math.min(Math.round(effectiveBarHeight / 2), Math.max(10, Math.round(dock.liveDockRadius * 0.65))) : 0

    readonly property var popupHost: popupHostLoader.item
    readonly property bool anyPopupOpen: Boolean(popupHost && popupHost.visible)

    readonly property bool hiddenForFullscreen: dock.liveTopBarHideInFullscreen && topBarBackend.activeWindowFullscreen
    readonly property bool dodgeMaximizedActive: dock.liveTopBarDodgeMaximized && topBarBackend.activeWindowMaximized
    readonly property bool autoRevealMode: dock.liveTopBarAutoHide || dodgeMaximizedActive
    property bool autoHideRevealed: false
    readonly property bool barRetracted: hiddenForFullscreen || (autoRevealMode && !autoHideRevealed && !anyPopupOpen)
    property bool barSurfaceRetracted: false
    // Faixa sensora ultra-fina (1px lógico encostado em y=0): evita acionar acidentalmente ao clicar no X / abas.
    readonly property int topSensorHeight: 1
    readonly property bool shouldReserveSpace: dock.liveTopBarEnabled && !hiddenForFullscreen && !dock.liveTopBarAutoHide && !dodgeMaximizedActive

    readonly property real effectiveOpacity: Math.max(0.08, Math.min(0.96, dock.liveTopBarOpacity))

    // Contraste adaptativo estilo macOS Tahoe: analisa a luminosidade real dos 12% superiores do papel de parede.
    property real adaptiveTopWallLum: (dock.liveTopBarAdaptiveContrast && typeof wallpaperSource !== "undefined" && wallpaperSource)
                                      ? wallpaperSource.topStripLuminance
                                      : 0.35
    Behavior on adaptiveTopWallLum { NumberAnimation { duration: 420; easing.type: Easing.InOutQuad } }
    readonly property bool adaptiveDarkInk: !isLightTheme && dock.liveTopBarAdaptiveContrast
                                            && !topBarBackend.activeWindowMaximized
                                            && effectiveOpacity <= 0.45 && adaptiveTopWallLum >= 0.68
    readonly property color barTextPrimary: adaptiveDarkInk ? "#14161A" : dock.themeTextPrimary
    readonly property color barTextSecondary: adaptiveDarkInk ? "#3B404D" : dock.themeTextSecondary

    readonly property color barBgTop: {
        if (adaptiveDarkInk) {
            return Qt.rgba(0.95, 0.96, 0.99, Math.min(0.46, effectiveOpacity + 0.14))
        }
        if (isLiquidGlassStyle) {
            return isLightTheme
                   ? Qt.rgba(0.96, 0.97, 0.99, Math.min(0.84, effectiveOpacity + 0.10))
                   : Qt.rgba(0.07, 0.08, 0.11, effectiveOpacity)
        }
        const targetAlpha = isLightTheme
            ? Math.min(0.84, Math.max(0.44, effectiveOpacity + 0.16))
            : effectiveOpacity
        return Qt.rgba(Qt.color(dock.liveGradientColorA).r,
                       Qt.color(dock.liveGradientColorA).g,
                       Qt.color(dock.liveGradientColorA).b,
                       targetAlpha)
    }
    readonly property color barBgBottom: {
        if (adaptiveDarkInk) {
            return Qt.rgba(0.91, 0.93, 0.97, Math.min(0.42, effectiveOpacity + 0.10))
        }
        if (isLiquidGlassStyle) {
            return isLightTheme
                   ? Qt.rgba(0.92, 0.94, 0.98, Math.min(0.80, effectiveOpacity + 0.06))
                   : Qt.rgba(0.04, 0.05, 0.08, Math.min(0.90, effectiveOpacity + 0.05))
        }
        const targetAlpha = isLightTheme
            ? Math.min(0.80, Math.max(0.40, effectiveOpacity + 0.12))
            : Math.min(0.96, effectiveOpacity + 0.05)
        return Qt.rgba(Qt.color(dock.liveGradientColorC).r,
                       Qt.color(dock.liveGradientColorC).g,
                       Qt.color(dock.liveGradientColorC).b,
                       targetAlpha)
    }
    readonly property color barBorderColor: (isLightTheme || adaptiveDarkInk)
        ? Qt.rgba(0, 0, 0, isFloating ? 0.14 : 0.11)
        : Qt.rgba(1, 1, 1, isFloating ? Math.max(0.16, dock.liveBorderGlow * 0.55) : 0.14)
    readonly property color pillHoverColor: (isLightTheme || adaptiveDarkInk) ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(1, 1, 1, 0.13)
    readonly property color pillActiveColor: (isLightTheme || adaptiveDarkInk) ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.21)

    property string clockText: ""
    property real pendingTrayPopupX: 0
    property bool _awaitingTrayMenu: false
    property bool layerReady: false
    property Item hoveredTipOwner: null
    property string hoveredTipText: ""
    property real hoveredTipCenterX: 0
    property bool hoveredTipShown: false

    function requestTrayTip(owner, label) {
        if (!owner || !label || label.length === 0 || topBarWin.anyPopupOpen || !topBarWin.visible) {
            hideTrayTip(owner)
            return
        }
        const pt = owner.mapToItem(null, owner.width * 0.5, 0)
        topBarWin.hoveredTipCenterX = pt.x + (topBarWin.isFloating ? topBarWin.floatingSideMargin : 0)
        if (topBarWin.hoveredTipShown && topBarWin.hoveredTipOwner === owner) {
            topBarWin.hoveredTipText = label
            return
        }
        topBarWin.hoveredTipOwner = owner
        topBarWin.hoveredTipText = label
        topBarWin.hoveredTipShown = false
        topBarTipTimer.restart()
    }

    function hideTrayTip(owner) {
        if (!owner || topBarWin.hoveredTipOwner === owner) {
            topBarTipTimer.stop()
            topBarWin.hoveredTipOwner = null
            topBarWin.hoveredTipShown = false
        }
    }

    // Modelo persistente para a bandeja SNI: atualiza pixmapRev no lugar sem destruir/recriar delegates (zero flicker no AgildoThermo!).
    ListModel {
        id: trayListModel
    }

    function syncTrayListModel() {
        var raw = (typeof topBarBackend !== "undefined" && topBarBackend && topBarBackend.trayItems) ? topBarBackend.trayItems : []
        // Remove itens que não existem mais
        for (var i = trayListModel.count - 1; i >= 0; --i) {
            var curKey = trayListModel.get(i).key
            var stillThere = false
            for (var j = 0; j < raw.length; ++j) {
                if (raw[j] && String(raw[j].key) === curKey) {
                    stillThere = true
                    break
                }
            }
            if (!stillThere) {
                trayListModel.remove(i)
            }
        }
        // Atualiza no lugar ou adiciona novos itens preservando delegates vivos
        for (var k = 0; k < raw.length; ++k) {
            var r = raw[k]
            if (!r || !r.key) continue
            var rKey = String(r.key)
            var foundIdx = -1
            for (var m = 0; m < trayListModel.count; ++m) {
                if (trayListModel.get(m).key === rKey) {
                    foundIdx = m
                    break
                }
            }
            var rTitle = String(r.title || "")
            var rIcon = String(r.iconName || "application-x-executable")
            var rHasPix = r.hasPixmap === true
            var rPixRev = Number(r.pixmapRev || 0)
            var rAtt = r.attention === true
            if (foundIdx >= 0) {
                var row = trayListModel.get(foundIdx)
                if (row.title !== rTitle) trayListModel.setProperty(foundIdx, "title", rTitle)
                if (row.iconName !== rIcon) trayListModel.setProperty(foundIdx, "iconName", rIcon)
                if (row.hasPixmap !== rHasPix) trayListModel.setProperty(foundIdx, "hasPixmap", rHasPix)
                if (row.pixmapRev !== rPixRev) trayListModel.setProperty(foundIdx, "pixmapRev", rPixRev)
                if (row.attention !== rAtt) trayListModel.setProperty(foundIdx, "attention", rAtt)
            } else {
                trayListModel.append({
                    key: rKey,
                    service: String(r.service || ""),
                    path: String(r.path || ""),
                    title: rTitle,
                    iconName: rIcon,
                    hasPixmap: rHasPix,
                    pixmapRev: rPixRev,
                    attention: rAtt
                })
            }
        }
    }

    // Largura gerida pelas âncoras Left|Right do LayerShellQt; altura só encolhe para 3px DEPOIS do deslize para cima.
    // A visibilidade é gerida via syncLayerShellAndBlur() para configurar LayerShell ANTES de mapear a superfície.
    width: (dock && dock.screen) ? (dock.screen.width - (isFloating ? floatingSideMargin * 2 : 0)) : 1920
    height: (!hiddenForFullscreen && barSurfaceRetracted) ? topSensorHeight : effectiveBarHeight
    visible: false
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    transientParent: null

    function updateClockText() {
        var now = new Date()
        var loc = Qt.locale()
        var datePart = now.toLocaleDateString(loc, "ddd, d MMM")
        var fmtMode = dock.liveTopBarClockFormat
        var use12h = (fmtMode === 2) || (fmtMode === 0 && /[aA]/.test(loc.timeFormat(Locale.ShortFormat)))
        var timePattern = use12h
            ? (dock.liveTopBarShowSeconds ? "h:mm:ss AP" : "h:mm AP")
            : (dock.liveTopBarShowSeconds ? "HH:mm:ss" : "HH:mm")
        var timePart = now.toLocaleTimeString(loc, timePattern)
        clockText = datePart + "   " + timePart
    }

    function syncTopBarBlurOnly() {
        if (typeof topBarBackend === "undefined" || !topBarBackend || !topBarWin.visible) {
            return
        }
        var visibleH = Math.round(effectiveBarHeight + barSurface.slideOffsetY)
        // Mantém o blur KWin ativo na Top Bar translúcida em todos os temas/presets (inclusive Minimalista/Grafite).
        if (!barSurfaceRetracted && effectiveOpacity < 0.99 && barSurface.width > 10 && visibleH >= 6) {
            topBarBackend.setTopBarBlur(
                topBarWin,
                true,
                0, 0,
                Math.round(barSurface.width),
                Math.min(Math.round(barSurface.height), visibleH),
                barCornerRadius
            )
        } else {
            topBarBackend.setTopBarBlur(topBarWin, false)
        }
    }

    function syncLayerShellAndBlur() {
        if (typeof topBarBackend === "undefined" || !topBarBackend) {
            return
        }
        var exGap = Math.max(0, Math.min(24, Math.round(dock.liveTopBarExclusiveGap)))
        var shouldBeMapped = layerReady && dock.liveTopBarEnabled && !hiddenForFullscreen
        if (!shouldBeMapped) {
            blurSettleTimer.stop()
            closeAllPopups()
            barSurfaceRetracted = false
            topBarBackend.setTopBarMapped(
                topBarWin,
                false,
                isFloating,
                effectiveBarHeight,
                floatingTopMargin,
                floatingSideMargin,
                dock.liveDockScreenName,
                autoRevealMode,
                false,
                0
            )
            return
        }

        if (!topBarWin.visible) {
            barSurfaceRetracted = barRetracted
            topBarBackend.setTopBarMapped(
                topBarWin,
                true,
                isFloating,
                effectiveBarHeight,
                floatingTopMargin,
                floatingSideMargin,
                dock.liveDockScreenName,
                autoRevealMode,
                shouldReserveSpace,
                exGap
            )
            if (barSurfaceRetracted) {
                topBarBackend.configureTopBarWindow(
                    topBarWin,
                    isFloating,
                    effectiveBarHeight,
                    floatingTopMargin,
                    floatingSideMargin,
                    dock.liveDockScreenName,
                    autoRevealMode,
                    shouldReserveSpace,
                    true,
                    exGap
                )
            }
            updateClockText()
            Qt.callLater(syncTopBarBlurOnly)
            blurSettleTimer.restart()
            return
        }

        topBarBackend.configureTopBarWindow(
            topBarWin,
            isFloating,
            effectiveBarHeight,
            floatingTopMargin,
            floatingSideMargin,
            dock.liveDockScreenName,
            autoRevealMode,
            shouldReserveSpace,
            barSurfaceRetracted,
            exGap
        )
        syncTopBarBlurOnly()
    }

    function popupTopOffset() {
        return (isFloating ? (floatingTopMargin + effectiveBarHeight + 6) : (effectiveBarHeight + 4))
    }

    property var _pendingHostRequest: null

    function openHostView(viewName, opts) {
        popupHostUnloadTimer.stop()
        topBarBackend.setTopBarPopupOpen(true)
        if (popupHostLoader.active && popupHostLoader.item) {
            popupHostLoader.item.openView(viewName, opts)
            return
        }
        _pendingHostRequest = { viewName: viewName, opts: opts }
        popupHostLoader.active = true
    }

    function closeAllPopups() {
        if (popupHost && popupHost.visible) {
            popupHost.closeHost()
        }
    }

    function openSystemMenu(btnItem) {
        if (popupHost && popupHost.visible && popupHost.activeView === "menu" && popupHost.menuMode === "system") {
            popupHost.closeHost()
            return
        }
        const pt = btnItem.mapToItem(null, 0, 0)
        const leftX = (isFloating ? floatingSideMargin : 0) + pt.x
        openHostView("menu", { menuMode: "system", marginLeft: leftX, marginTop: popupTopOffset(), anchorRight: false, marginRight: 0, menuId: -1 })
    }

    function openActiveAppMenu(btnItem) {
        if (popupHost && popupHost.visible && popupHost.activeView === "menu" && popupHost.menuMode === "app") {
            popupHost.closeHost()
            return
        }
        const pt = btnItem.mapToItem(null, 0, 0)
        const leftX = (isFloating ? floatingSideMargin : 0) + pt.x
        openHostView("menu", { menuMode: "app", marginLeft: leftX, marginTop: popupTopOffset(), anchorRight: false, marginRight: 0, menuId: -1 })
    }

    function openGlobalMenuFor(btnItem, menuId) {
        if (popupHost && popupHost.visible && popupHost.activeView === "menu" && popupHost.menuMode === "dbusmenu" && popupHost.openTopMenuId === menuId) {
            popupHost.closeHost()
            return
        }
        const pt = btnItem.mapToItem(null, 0, 0)
        const leftX = (isFloating ? floatingSideMargin : 0) + pt.x
        topBarBackend.requestGlobalMenuPopup(menuId)
        openHostView("menu", { menuMode: "dbusmenu", marginLeft: leftX, marginTop: popupTopOffset(), anchorRight: false, marginRight: 0, menuId: menuId })
    }

    function openBarContextMenu(localX) {
        const leftX = (isFloating ? floatingSideMargin : 0) + localX
        openHostView("menu", { menuMode: "bar", marginLeft: leftX, marginTop: popupTopOffset(), anchorRight: false, marginRight: 0, menuId: -1 })
    }

    function toggleControlCenter() {
        if (popupHost && popupHost.visible && popupHost.activeView === "controlCenter") {
            popupHost.closeHost()
            return
        }
        openHostView("controlCenter", { marginLeft: 0, marginTop: popupTopOffset(), anchorRight: true, marginRight: isFloating ? floatingSideMargin : 8 })
    }

    function toggleNotifications() {
        if (popupHost && popupHost.visible && popupHost.activeView === "notifications") {
            popupHost.closeHost()
            return
        }
        openHostView("notifications", { marginLeft: 0, marginTop: popupTopOffset(), anchorRight: true, marginRight: isFloating ? floatingSideMargin : 8 })
    }

    function toggleMediaPopup() {
        if (popupHost && popupHost.visible && popupHost.activeView === "media") {
            popupHost.closeHost()
            return
        }
        const screenW = (dock && dock.screen) ? dock.screen.width : topBarWin.width
        const leftX = Math.max(8, Math.round((screenW - 344) / 2))
        openHostView("media", { marginLeft: leftX, marginTop: popupTopOffset(), anchorRight: false, marginRight: 0 })
    }

    function toggleCalendar(clockBtn) {
        if (popupHost && popupHost.visible && popupHost.activeView === "calendar") {
            popupHost.closeHost()
            return
        }
        const anchorRight = dock.liveTopBarClockPosition === 0
        let leftX = 0
        if (!anchorRight && clockBtn) {
            const pt = clockBtn.mapToItem(null, clockBtn.width / 2, 0)
            leftX = Math.max(8, (isFloating ? floatingSideMargin : 0) + pt.x - 148)
        }
        const rightM = isFloating ? floatingSideMargin : 8
        openHostView("calendar", { marginLeft: leftX, marginTop: popupTopOffset(), anchorRight: anchorRight, marginRight: rightM })
    }

    function toggleHardwarePopup(hwBtn) {
        if (popupHost && popupHost.visible && popupHost.activeView === "hardware") {
            popupHost.closeHost()
            return
        }
        let rightM = isFloating ? floatingSideMargin : 8
        if (hwBtn) {
            const pt = hwBtn.mapToItem(null, hwBtn.width / 2, 0)
            rightM = Math.max(8, Math.round((isFloating ? floatingSideMargin : 0) + (topBarWin.width - pt.x) - 164))
        }
        openHostView("hardware", { marginLeft: 0, marginTop: popupTopOffset(), anchorRight: true, marginRight: rightM })
    }

    Timer {
        id: wsWheelCooldown
        interval: 180
        repeat: false
    }

    Timer {
        id: clockTimer
        interval: dock.liveTopBarShowSeconds ? 1000 : 15000
        running: topBarWin.visible
        repeat: true
        onTriggered: topBarWin.updateClockText()
    }

    Timer {
        id: blurSettleTimer
        interval: 60
        repeat: false
        onTriggered: topBarWin.syncLayerShellAndBlur()
    }

    Timer {
        id: autoHideRevealTimer
        // Pequeno atraso anti-acidente configurável (estilo macOS): evita abrir a barra ao passar rápido rumo ao botão Fechar (X).
        interval: Math.max(0, Math.min(500, Math.round(dock.liveTopBarRevealDelayMs)))
        repeat: false
        onTriggered: {
            if (topBarWin.autoRevealMode && barHoverHandler.hovered && barHoverHandler.point.position.y <= 1.5) {
                topBarWin.autoHideRevealed = true
            }
        }
    }

    Timer {
        id: autoHideLeaveTimer
        interval: 420
        repeat: false
        onTriggered: {
            if (topBarWin.autoRevealMode && !barHoverHandler.hovered && !topBarWin.anyPopupOpen) {
                topBarWin.autoHideRevealed = false
            }
        }
    }

    Timer {
        id: trayMenuTimeoutTimer
        interval: 2000
        repeat: false
        onTriggered: topBarWin._awaitingTrayMenu = false
    }

    Timer {
        id: topBarTipTimer
        interval: 320
        repeat: false
        onTriggered: {
            if (topBarWin.hoveredTipOwner && topBarWin.hoveredTipText.length > 0
                    && !topBarWin.anyPopupOpen && topBarWin.visible) {
                const pt = topBarWin.hoveredTipOwner.mapToItem(null, topBarWin.hoveredTipOwner.width * 0.5, 0)
                topBarWin.hoveredTipCenterX = pt.x + (topBarWin.isFloating ? topBarWin.floatingSideMargin : 0)
                topBarWin.hoveredTipShown = true
            }
        }
    }

    Connections {
        target: taskBackend
        function onKwinOverviewExited() {
            if (topBarWin.visible) {
                blurSettleTimer.restart()
            }
        }
    }

    Connections {
        target: topBarBackend
        function onTrayItemsChanged() {
            topBarWin.syncTrayListModel()
        }
        function onTrayMenuReady(service, menuPath) {
            if (!topBarWin._awaitingTrayMenu) {
                return
            }
            topBarWin._awaitingTrayMenu = false
            trayMenuTimeoutTimer.stop()
            const rightEdge = Math.max(8, (topBarWin.isFloating ? topBarWin.floatingSideMargin : 0) + (topBarWin.width - topBarWin.pendingTrayPopupX) - 120)
            topBarWin.openHostView("menu", { menuMode: "dbusmenu", marginLeft: 0, marginTop: topBarWin.popupTopOffset(), anchorRight: true, marginRight: Math.max(8, rightEdge), menuId: -2 })
        }
    }

    Connections {
        target: dock
        function onLiveTopBarEnabledChanged() { syncLayerShellAndBlur() }
        function onLiveTopBarStyleChanged() { syncLayerShellAndBlur(); blurSettleTimer.restart() }
        function onLiveTopBarHeightChanged() { syncLayerShellAndBlur(); blurSettleTimer.restart() }
        function onLiveTopBarExclusiveGapChanged() { syncLayerShellAndBlur() }
        function onLiveTopBarAutoHideChanged() { syncLayerShellAndBlur(); blurSettleTimer.restart() }
        function onLiveTopBarDodgeMaximizedChanged() { syncLayerShellAndBlur(); blurSettleTimer.restart() }
        function onLiveTopBarHideInFullscreenChanged() { syncLayerShellAndBlur() }
        function onLiveTopBarShowSecondsChanged() { updateClockText() }
        function onLiveTopBarClockFormatChanged() { updateClockText() }
        function onLiveDockScreenNameChanged() { syncLayerShellAndBlur(); blurSettleTimer.restart() }
        function onLiveBg3dStyleChanged() { blurSettleTimer.restart() }
        function onLivePresetNameChanged() { blurSettleTimer.restart() }
        function onLiveTopBarOpacityChanged() { blurSettleTimer.restart() }
        function onLiveDockRadiusChanged() { blurSettleTimer.restart() }
    }

    onHiddenForFullscreenChanged: {
        syncLayerShellAndBlur()
    }

    onAutoRevealModeChanged: {
        if (!autoRevealMode) {
            autoHideRevealTimer.stop()
            autoHideLeaveTimer.stop()
            autoHideRevealed = false
        }
        syncLayerShellAndBlur()
    }

    onAnyPopupOpenChanged: {
        topBarBackend.setTopBarPopupOpen(anyPopupOpen)
        if (anyPopupOpen) {
            hideTrayTip(null)
        }
        if (!anyPopupOpen && autoRevealMode && !barHoverHandler.hovered) {
            autoHideLeaveTimer.restart()
        }
    }

    onBarRetractedChanged: {
        if (!barRetracted) {
            // Expande a superfície ANTES do deslize para baixo (estilo macOS)
            barSurfaceRetracted = false
            syncLayerShellAndBlur()
            if (visible) {
                blurSettleTimer.restart()
            }
        } else {
            // Limpa blur imediatamente e libera exclusiveZone antes/durante o deslize para cima
            syncLayerShellAndBlur()
            if (!visible || hiddenForFullscreen || dock.liveAnimationProfile === 3
                    || (!topBarSlideAnim.running && barSurface.slideOffsetY <= -(effectiveBarHeight + 1))) {
                barSurfaceRetracted = !hiddenForFullscreen
                syncLayerShellAndBlur()
            }
        }
    }

    onWidthChanged: if (visible) blurSettleTimer.restart()
    onHeightChanged: if (visible) blurSettleTimer.restart()

    Component.onCompleted: {
        updateClockText()
        syncTrayListModel()
        // Configura âncoras LayerShellQt ANTES de mapear a superfície Wayland!
        layerReady = true
        syncLayerShellAndBlur()
    }

    HoverHandler {
        id: barHoverHandler
        onHoveredChanged: {
            if (hovered) {
                autoHideLeaveTimer.stop()
                if (topBarWin.autoRevealMode && topBarWin.barRetracted) {
                    if (point.position.y <= 1.5) {
                        autoHideRevealTimer.restart()
                    }
                }
            } else {
                autoHideRevealTimer.stop()
                if (topBarWin.autoRevealMode && !topBarWin.anyPopupOpen) {
                    autoHideLeaveTimer.restart()
                }
            }
        }
        onPointChanged: {
            if (!hovered || !topBarWin.autoRevealMode || !topBarWin.barRetracted) {
                return
            }
            if (point.position.y <= 1.5) {
                if (!autoHideRevealTimer.running) {
                    autoHideRevealTimer.restart()
                }
            } else {
                autoHideRevealTimer.stop()
            }
        }
    }

    // ────────────────────────── SUPERFÍCIE VISUAL DA BARRA ──────────────────────────
    Rectangle {
        id: barSurface
        anchors.fill: parent
        visible: !topBarWin.barSurfaceRetracted
        readonly property real slideProgress: Math.max(0.0, Math.min(1.0, 1.0 + (slideOffsetY / Math.max(1, topBarWin.effectiveBarHeight))))
        opacity: Math.min(1.0, Math.pow(slideProgress, 0.55))
        radius: topBarWin.barCornerRadius
        border.color: topBarWin.barBorderColor
        border.width: topBarWin.isFloating ? 1 : 0
        clip: true

        property real slideOffsetY: topBarWin.barRetracted ? -(topBarWin.effectiveBarHeight + 2) : 0
        onSlideOffsetYChanged: {
            if (topBarWin.visible && !topBarWin.barSurfaceRetracted) {
                topBarWin.syncTopBarBlurOnly()
            }
        }
        Behavior on slideOffsetY {
            id: topBarSlideBehavior
            enabled: topBarWin.visible && !topBarWin.hiddenForFullscreen && dock.liveAnimationProfile !== 3
            NumberAnimation {
                id: topBarSlideAnim
                readonly property bool retracting: topBarSlideBehavior.targetValue < 0
                duration: DockTheme.slideDuration(dock.liveAnimationProfile, retracting)
                easing.type: Easing.Bezier
                // Entrada: easeOutQuint igual à Dock (arranca ágil e assenta como seda).
                // Saída: curva Apple/macOS contínua [0.40, 0.0, 0.20, 1.0] que desliza suavemente do 1º ao último quadro.
                easing.bezierCurve: retracting
                    ? [0.40, 0.0, 0.20, 1.0, 1.0, 1.0]
                    : DockConstants.dockSlideSmoothBezier
                onRunningChanged: {
                    if (!running) {
                        topBarWin.barSurfaceRetracted = topBarWin.barRetracted && !topBarWin.hiddenForFullscreen
                        topBarWin.syncLayerShellAndBlur()
                    }
                }
            }
        }
        transform: Translate { y: barSurface.slideOffsetY }

        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: topBarWin.barBgTop }
            GradientStop { position: 1.0; color: topBarWin.barBgBottom }
        }

        // Reflexo especular superior (Liquid Glass)
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: Math.max(8, Math.round(parent.height * 0.42))
            radius: parent.radius
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: (topBarWin.isLightTheme || topBarWin.adaptiveDarkInk) ? Qt.rgba(1, 1, 1, 0.34) : Qt.rgba(1, 1, 1, 0.11) }
                GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
            }
        }

        // Borda inferior sutil de 1px no modo Clássica Full-Width
        Rectangle {
            visible: !topBarWin.isFloating
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: topBarWin.barBorderColor
        }

        // Gestos na área vazia da barra: clique direito = menu rápido; duplo clique esquerdo = Visão Geral (Overview); scroll = trocar área de trabalho.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: (mouse) => {
                if (mouse.button === Qt.RightButton) {
                    topBarWin.openBarContextMenu(mouse.x)
                }
            }
            onDoubleClicked: (mouse) => {
                if (mouse.button === Qt.LeftButton) {
                    topBarWin.closeAllPopups()
                    topBarBackend.triggerWindowOverview()
                }
            }

            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                enabled: topBarBackend.virtualDesktops && topBarBackend.virtualDesktops.length > 1
                onWheel: (ev) => {
                    if (wsWheelCooldown.running) {
                        ev.accepted = true
                        return
                    }
                    var d = ev.angleDelta.y !== 0 ? ev.angleDelta.y : (ev.angleDelta.x !== 0 ? ev.angleDelta.x : ev.pixelDelta.y)
                    if (d !== 0) {
                        wsWheelCooldown.restart()
                        topBarBackend.switchVirtualDesktopDelta(d > 0 ? -1 : 1)
                        ev.accepted = true
                    }
                }
            }
        }

        // ────────── ZONA ESQUERDA: Logo Distro + App em Foco + Menu Global + Workspaces ──────────
        RowLayout {
            id: leftZone
            anchors.left: parent.left
            anchors.leftMargin: topBarWin.isFloating ? 10 : 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            // Botão Logo colorido original da Distro (Menu do Sistema estilo Apple Menu)
            BarPillButton {
                id: distroBtn
                horizontalPadding: 6
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "menu" && topBarWin.popupHost.menuMode === "system")
                onClicked: topBarWin.openSystemMenu(distroBtn)

                Kirigami.Icon {
                    readonly property int emblemPx: Math.max(16, topBarWin.effectiveBarHeight - 4)
                    source: (typeof taskBackend !== "undefined" && taskBackend) ? taskBackend.detectDistroLogoIcon() : "start-here-kde"
                    implicitWidth: emblemPx
                    implicitHeight: emblemPx
                    smooth: true
                    isMask: false
                }
            }

            // Nome do App em Foco (Negrito, estilo macOS)
            BarPillButton {
                id: activeAppBtn
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "menu" && topBarWin.popupHost.menuMode === "app")
                onClicked: topBarWin.openActiveAppMenu(activeAppBtn)

                Text {
                    text: topBarBackend.activeAppName
                    color: topBarWin.barTextPrimary
                    font.pixelSize: topBarWin.barFontPrimaryPx
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    width: Math.min(implicitWidth, Math.round(210 * topBarWin.barScale))
                }
            }

            // Menu Global nativo (com.canonical.dbusmenu)
            Row {
                visible: dock.liveTopBarShowGlobalMenu && topBarBackend.hasGlobalMenu
                spacing: 1
                Layout.alignment: Qt.AlignVCenter

                Repeater {
                    model: (dock.liveTopBarShowGlobalMenu && topBarBackend.hasGlobalMenu) ? topBarBackend.globalMenuItems : []
                    delegate: BarPillButton {
                        id: gmBtn
                        required property var modelData
                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                        active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "menu" && topBarWin.popupHost.menuMode === "dbusmenu" && topBarWin.popupHost.openTopMenuId === Number(modelData.id))
                        onClicked: topBarWin.openGlobalMenuFor(gmBtn, Number(modelData.id))
                        onEntered: {
                            // Comportamento macOS: se outro menu da barra já estiver aberto, passar o mouse troca na hora!
                            if (topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "menu" && topBarWin.popupHost.menuMode === "dbusmenu" && topBarWin.popupHost.openTopMenuId >= 0 && topBarWin.popupHost.openTopMenuId !== Number(modelData.id)) {
                                topBarWin.openGlobalMenuFor(gmBtn, Number(modelData.id))
                            }
                        }

                        Text {
                            text: String(modelData.label || "")
                            color: topBarWin.barTextPrimary
                            font.pixelSize: topBarWin.barFontPrimaryPx
                            font.weight: Font.Normal
                        }
                    }
                }
            }

            // Separador sutil antes dos Workspaces
            Rectangle {
                visible: workspacesRow.visible
                implicitWidth: 1
                implicitHeight: Math.max(12, Math.round(topBarWin.effectiveBarHeight * 0.5))
                color: topBarWin.barBorderColor
                Layout.leftMargin: 4
                Layout.rightMargin: 4
            }

            // Indicador de Áreas de Trabalho Virtuais (opcional, com scroll direto!)
            Row {
                id: workspacesRow
                visible: dock.liveTopBarShowWorkspaces && topBarBackend.virtualDesktops && topBarBackend.virtualDesktops.length > 1
                spacing: 3
                Layout.alignment: Qt.AlignVCenter

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: (ev) => {
                        if (wsWheelCooldown.running) {
                            ev.accepted = true
                            return
                        }
                        var d = ev.angleDelta.y !== 0 ? ev.angleDelta.y : (ev.angleDelta.x !== 0 ? ev.angleDelta.x : ev.pixelDelta.y)
                        if (d !== 0) {
                            wsWheelCooldown.restart()
                            topBarBackend.switchVirtualDesktopDelta(d > 0 ? -1 : 1)
                            ev.accepted = true
                        }
                    }
                }

                Repeater {
                    model: workspacesRow.visible ? topBarBackend.virtualDesktops : []
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool isActive: modelData.active === true
                        readonly property int wsDim: Math.max(18, Math.min(topBarWin.effectiveBarHeight - 4, Math.round(19 * topBarWin.barScale)))
                        implicitWidth: isActive ? Math.max(wsDim + 2, wsTxt.implicitWidth + Math.round(10 * topBarWin.barScale)) : wsDim
                        implicitHeight: wsDim
                        radius: Math.round(wsDim / 2)
                        color: isActive
                               ? dock.accentFocus
                               : (wsMa.containsMouse ? topBarWin.pillHoverColor : Qt.rgba(topBarWin.barTextSecondary.r, topBarWin.barTextSecondary.g, topBarWin.barTextSecondary.b, 0.16))

                        Behavior on implicitWidth { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: 120 } }

                        Text {
                            id: wsTxt
                            anchors.centerIn: parent
                            text: String(modelData.index || "")
                            color: isActive ? "#12141A" : topBarWin.barTextSecondary
                            font.pixelSize: topBarWin.barFontWorkspacePx
                            font.weight: isActive ? Font.Bold : Font.Medium
                        }

                        MouseArea {
                            id: wsMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: topBarBackend.activateVirtualDesktop(String(modelData.id || ""))
                        }
                    }
                }
            }
        }

        // ────────── ZONA CENTRAL: Relógio Central (se configurado) OU Pill de Mídia MPRIS2 ──────────
        Item {
            anchors.centerIn: parent
            height: parent.height
            width: Math.min(Math.round(340 * topBarWin.barScale), Math.max(0, barSurface.width - leftZone.width - rightZone.width - 36))
            visible: width >= 90

            // Relógio no centro (modo GNOME/Hyprland)
            BarPillButton {
                id: centerClockBtn
                anchors.centerIn: parent
                visible: dock.liveTopBarClockPosition === 1
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "calendar")
                onClicked: topBarWin.toggleCalendar(centerClockBtn)

                Text {
                    text: topBarWin.clockText
                    color: topBarWin.barTextPrimary
                    font.pixelSize: topBarWin.barFontPrimaryPx
                    font.weight: Font.DemiBold
                }
            }

            // Pill de Mídia ao vivo (clique abre popup "Tocando Agora"; clique do meio Play/Pause; scroll controla volume)
            BarPillButton {
                id: mediaPillBtn
                anchors.centerIn: parent
                visible: dock.liveTopBarClockPosition === 0 && dock.liveTopBarShowMedia && topBarBackend.mediaActive
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "media")
                maxContentWidth: parent.width - 12
                onClicked: topBarWin.toggleMediaPopup()
                onMiddleClicked: topBarBackend.mediaPlayPause()

                readonly property bool eqAnimated: topBarWin.visible && !topBarWin.barRetracted
                    && visible && topBarBackend.mediaPlaying && dock.liveAnimationProfile !== 3

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: (ev) => {
                        var d = ev.angleDelta.y !== 0 ? ev.angleDelta.y : ev.pixelDelta.y
                        if (d !== 0) {
                            topBarBackend.adjustVolumeStep(d > 0 ? 1 : -1)
                            ev.accepted = true
                        }
                    }
                }

                Row {
                    spacing: 6

                    // Mini equalizador animado de 3 barrinhas enquanto toca (0 ticks quando pausado/oculto)
                    Row {
                        visible: topBarBackend.mediaPlaying
                        spacing: 1.5
                        height: Math.max(12, Math.round(12 * topBarWin.barScale))
                        anchors.verticalCenter: parent.verticalCenter

                        Rectangle {
                            width: 2; radius: 1; color: dock.accentFocus; anchors.bottom: parent.bottom; height: 6
                            SequentialAnimation on height {
                                running: mediaPillBtn.eqAnimated
                                loops: Animation.Infinite
                                NumberAnimation { from: 4; to: 11; duration: 420; easing.type: Easing.InOutSine }
                                NumberAnimation { from: 11; to: 4; duration: 420; easing.type: Easing.InOutSine }
                            }
                        }
                        Rectangle {
                            width: 2; radius: 1; color: dock.accentFocus; anchors.bottom: parent.bottom; height: 10
                            SequentialAnimation on height {
                                running: mediaPillBtn.eqAnimated
                                loops: Animation.Infinite
                                NumberAnimation { from: 11; to: 3; duration: 360; easing.type: Easing.InOutSine }
                                NumberAnimation { from: 3; to: 11; duration: 360; easing.type: Easing.InOutSine }
                            }
                        }
                        Rectangle {
                            width: 2; radius: 1; color: dock.accentFocus; anchors.bottom: parent.bottom; height: 7
                            SequentialAnimation on height {
                                running: mediaPillBtn.eqAnimated
                                loops: Animation.Infinite
                                NumberAnimation { from: 5; to: 10; duration: 480; easing.type: Easing.InOutSine }
                                NumberAnimation { from: 10; to: 5; duration: 480; easing.type: Easing.InOutSine }
                            }
                        }
                    }

                    Kirigami.Icon {
                        visible: !topBarBackend.mediaPlaying
                        source: "media-playback-pause-symbolic"
                        implicitWidth: Math.max(12, topBarWin.barIconPx - 3)
                        implicitHeight: Math.max(12, topBarWin.barIconPx - 3)
                        isMask: true
                        color: topBarWin.barTextSecondary
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: topBarBackend.mediaTitle + (topBarBackend.mediaArtist ? (" — " + topBarBackend.mediaArtist) : "")
                        color: topBarWin.barTextPrimary
                        font.pixelSize: topBarWin.barFontSecondaryPx
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, Math.round(240 * topBarWin.barScale))
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
        }

        // ────────── ZONA DIREITA: Foco + Monitor de Hardware + Bandeja SNI + Status + Centro de Controle + Relógio ──────────
        RowLayout {
            id: rightZone
            anchors.right: parent.right
            anchors.rightMargin: topBarWin.isFloating ? 10 : 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            // Pílula discreta do Modo Foco / Pomodoro (visível apenas quando rodando)
            BarPillButton {
                id: focusPillBtn
                visible: topBarBackend.focusRunning
                horizontalPadding: 7
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "calendar")
                onClicked: topBarWin.toggleCalendar(rightClockBtn)
                onMiddleClicked: topBarBackend.togglePauseFocusTimer()
                onRightClicked: topBarBackend.stopFocusTimer()

                Kirigami.Icon {
                    source: topBarBackend.focusPaused ? "media-playback-pause-symbolic" : "chronometer-symbolic"
                    implicitWidth: Math.max(13, topBarWin.barIconPx - 2)
                    implicitHeight: Math.max(13, topBarWin.barIconPx - 2)
                    isMask: true
                    color: dock.accentFocus
                }
                Text {
                    text: topBarBackend.focusTimeText
                    color: dock.accentFocus
                    font.pixelSize: topBarWin.barFontSecondaryPx
                    font.weight: Font.Bold
                    font.features: ({ "tnum": 1 })
                    width: Math.round(44 * topBarWin.barScale)
                    horizontalAlignment: Text.AlignHCenter
                }
            }

            // Monitor de Hardware nativo em linha única legível (CPU, GPU, RAM, NET)
            BarPillButton {
                id: hwMonitorBtn
                readonly property var hw: topBarBackend.hardware
                readonly property color tempCoolColor: (topBarWin.isLightTheme || topBarWin.adaptiveDarkInk) ? "#0284C7" : "#38BDF8"
                readonly property color netColor: (topBarWin.isLightTheme || topBarWin.adaptiveDarkInk) ? "#16A34A" : "#4ADE80"
                function colorForTemp(c) {
                    if (c >= 85) return "#FF5C5C"
                    if (c >= 72) return "#F59E0B"
                    return tempCoolColor
                }
                visible: dock.liveTopBarShowHardwareMonitor && hw !== null
                horizontalPadding: Math.max(7, Math.round(8 * topBarWin.barScale))
                implicitHeight: Math.max(20, topBarWin.effectiveBarHeight - 2)
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "hardware")
                onClicked: topBarWin.toggleHardwarePopup(hwMonitorBtn)
                onMiddleClicked: if (hw) hw.refreshNow()

                Row {
                    spacing: Math.max(8, Math.round(10 * topBarWin.barScale))

                    // CPU
                    Row {
                        spacing: Math.max(3, Math.round(4 * topBarWin.barScale))
                        anchors.verticalCenter: parent.verticalCenter
                        Text {
                            text: "CPU"
                            color: hwMonitorBtn.hw && hwMonitorBtn.hw.hasCpuTemp
                                   ? hwMonitorBtn.colorForTemp(hwMonitorBtn.hw.cpuTempC)
                                   : hwMonitorBtn.tempCoolColor
                            font.pixelSize: topBarWin.barHwLabelPx
                            font.weight: Font.DemiBold
                            opacity: 0.85
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: hwMonitorBtn.hw
                                  ? (hwMonitorBtn.hw.hasCpuTemp ? (hwMonitorBtn.hw.cpuTempC + "°") : (hwMonitorBtn.hw.cpuUsagePercent + "%"))
                                  : "--"
                            color: hwMonitorBtn.hw && hwMonitorBtn.hw.hasCpuTemp
                                   ? hwMonitorBtn.colorForTemp(hwMonitorBtn.hw.cpuTempC)
                                   : hwMonitorBtn.tempCoolColor
                            font.pixelSize: topBarWin.barHwValuePx
                            font.weight: Font.Bold
                            font.features: ({ "tnum": 1 })
                            width: Math.max(implicitWidth, Math.round(32 * topBarWin.barScale))
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    // GPU (exibe apenas quando sensor de GPU ou uso está disponível)
                    Row {
                        visible: Boolean(hwMonitorBtn.hw && (hwMonitorBtn.hw.hasGpuTemp || hwMonitorBtn.hw.hasGpuUsage))
                        spacing: Math.max(3, Math.round(4 * topBarWin.barScale))
                        anchors.verticalCenter: parent.verticalCenter
                        Text {
                            text: "GPU"
                            color: hwMonitorBtn.hw && hwMonitorBtn.hw.hasGpuTemp
                                   ? hwMonitorBtn.colorForTemp(hwMonitorBtn.hw.gpuTempC)
                                   : hwMonitorBtn.tempCoolColor
                            font.pixelSize: topBarWin.barHwLabelPx
                            font.weight: Font.DemiBold
                            opacity: 0.85
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: hwMonitorBtn.hw
                                  ? (hwMonitorBtn.hw.hasGpuTemp ? (hwMonitorBtn.hw.gpuTempC + "°") : (hwMonitorBtn.hw.gpuUsagePercent + "%"))
                                  : "--"
                            color: hwMonitorBtn.hw && hwMonitorBtn.hw.hasGpuTemp
                                   ? hwMonitorBtn.colorForTemp(hwMonitorBtn.hw.gpuTempC)
                                   : hwMonitorBtn.tempCoolColor
                            font.pixelSize: topBarWin.barHwValuePx
                            font.weight: Font.Bold
                            font.features: ({ "tnum": 1 })
                            width: Math.max(implicitWidth, Math.round(32 * topBarWin.barScale))
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    // RAM
                    Row {
                        spacing: Math.max(3, Math.round(4 * topBarWin.barScale))
                        anchors.verticalCenter: parent.verticalCenter
                        Text {
                            text: "RAM"
                            color: hwMonitorBtn.hw && hwMonitorBtn.hw.ramPercent >= 88 ? "#FF5C5C" : topBarWin.barTextPrimary
                            font.pixelSize: topBarWin.barHwLabelPx
                            font.weight: Font.DemiBold
                            opacity: 0.85
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: (hwMonitorBtn.hw ? hwMonitorBtn.hw.ramPercent : 0) + "%"
                            color: hwMonitorBtn.hw && hwMonitorBtn.hw.ramPercent >= 88 ? "#FF5C5C" : topBarWin.barTextPrimary
                            font.pixelSize: topBarWin.barHwValuePx
                            font.weight: Font.Bold
                            font.features: ({ "tnum": 1 })
                            width: Math.max(implicitWidth, Math.round(32 * topBarWin.barScale))
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    // NET
                    Row {
                        spacing: Math.max(3, Math.round(4 * topBarWin.barScale))
                        anchors.verticalCenter: parent.verticalCenter
                        Text {
                            text: "NET"
                            color: hwMonitorBtn.netColor
                            font.pixelSize: topBarWin.barHwLabelPx
                            font.weight: Font.DemiBold
                            opacity: 0.85
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: hwMonitorBtn.hw ? String(hwMonitorBtn.hw.netRateText || "0B/s") : "0B/s"
                            color: hwMonitorBtn.netColor
                            font.pixelSize: topBarWin.barHwNetValuePx
                            font.weight: Font.Bold
                            font.features: ({ "tnum": 1 })
                            width: Math.max(implicitWidth, Math.round(62 * topBarWin.barScale))
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }

            Rectangle {
                visible: hwMonitorBtn.visible
                implicitWidth: 1
                implicitHeight: Math.max(12, Math.round(topBarWin.effectiveBarHeight * 0.5))
                color: topBarWin.barBorderColor
                Layout.leftMargin: 2
                Layout.rightMargin: 2
            }

            // Bandeja do Sistema real (StatusNotifierItem — delegates persistentes, sem flicker)
            Row {
                visible: dock.liveTopBarShowTray && trayListModel.count > 0
                spacing: 2
                Layout.alignment: Qt.AlignVCenter

                Repeater {
                    model: dock.liveTopBarShowTray ? trayListModel : null
                    delegate: BarPillButton {
                        id: trayBtn
                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                        horizontalPadding: 3
                        implicitHeight: Math.max(20, topBarWin.effectiveBarHeight - 2)
                        readonly property string tipTitle: model.title

                        onHoveredChanged: {
                            if (hovered) topBarWin.requestTrayTip(trayBtn, tipTitle)
                            else topBarWin.hideTrayTip(trayBtn)
                        }
                        onTipTitleChanged: {
                            if (trayBtn.hovered) topBarWin.requestTrayTip(trayBtn, tipTitle)
                        }

                        onClicked: {
                            topBarWin.hideTrayTip(null)
                            var pt = trayBtn.mapToItem(null, trayBtn.width / 2, topBarWin.effectiveBarHeight)
                            topBarWin.pendingTrayPopupX = pt.x
                            topBarBackend.activateTrayItem(model.service, model.path, Math.round(pt.x), Math.round(pt.y))
                        }
                        onMiddleClicked: {
                            topBarWin.hideTrayTip(null)
                            var pt = trayBtn.mapToItem(null, trayBtn.width / 2, topBarWin.effectiveBarHeight)
                            topBarBackend.secondaryActivateTrayItem(model.service, model.path, Math.round(pt.x), Math.round(pt.y))
                        }
                        onRightClicked: {
                            topBarWin.hideTrayTip(null)
                            var pt = trayBtn.mapToItem(null, trayBtn.width / 2, topBarWin.effectiveBarHeight)
                            topBarWin.pendingTrayPopupX = pt.x
                            topBarWin._awaitingTrayMenu = true
                            trayMenuTimeoutTimer.restart()
                            topBarBackend.openTrayContextMenu(model.service, model.path, Math.round(pt.x), Math.round(pt.y))
                        }

                        Item {
                            readonly property int iconDim: model.hasPixmap === true ? topBarWin.trayIconSize : Math.max(16, topBarWin.barIconPx)
                            implicitWidth: iconDim
                            implicitHeight: iconDim

                            Image {
                                id: sniPix
                                anchors.fill: parent
                                visible: model.hasPixmap === true && status === Image.Ready
                                source: model.hasPixmap === true
                                        ? ("image://sniicon/" + encodeURIComponent(model.key) + "?r=" + model.pixmapRev)
                                        : ""
                                sourceSize: Qt.size(Math.round(parent.iconDim * Screen.devicePixelRatio),
                                                    Math.round(parent.iconDim * Screen.devicePixelRatio))
                                fillMode: Image.PreserveAspectFit
                                asynchronous: false
                                smooth: true
                                cache: false
                            }

                            Kirigami.Icon {
                                anchors.fill: parent
                                visible: !(model.hasPixmap === true && sniPix.status === Image.Ready)
                                source: model.iconName || "application-x-executable"
                                smooth: true
                            }

                            Rectangle {
                                visible: model.attention === true
                                anchors.right: parent.right
                                anchors.top: parent.top
                                width: 5
                                height: 5
                                radius: 2.5
                                color: "#FF6B6B"
                            }
                        }
                    }
                }
            }

            Rectangle {
                visible: dock.liveTopBarShowTray && trayListModel.count > 0
                implicitWidth: 1
                implicitHeight: Math.max(12, Math.round(topBarWin.effectiveBarHeight * 0.5))
                color: topBarWin.barBorderColor
                Layout.leftMargin: 3
                Layout.rightMargin: 3
            }

            // Indicador discreto de "Manter Tela Acesa" (só aparece quando bloqueio está impedido)
            BarPillButton {
                visible: topBarBackend.screenLockInhibited
                horizontalPadding: 6
                onClicked: topBarWin.toggleControlCenter()
                onMiddleClicked: topBarBackend.toggleScreenLockInhibited()

                Kirigami.Icon {
                    source: "object-unlocked-symbolic"
                    implicitWidth: Math.max(14, topBarWin.barIconPx - 1)
                    implicitHeight: Math.max(14, topBarWin.barIconPx - 1)
                    isMask: true
                    color: dock.accentFocus
                }
            }

            // Rede
            BarPillButton {
                horizontalPadding: 6
                onClicked: topBarWin.toggleControlCenter()

                Kirigami.Icon {
                    source: topBarBackend.networkIcon
                    implicitWidth: topBarWin.barIconPx
                    implicitHeight: topBarWin.barIconPx
                    isMask: true
                    color: topBarBackend.networkConnected ? topBarWin.barTextPrimary : topBarWin.barTextSecondary
                }
            }

            // Volume (com scroll direto na barra!)
            BarPillButton {
                horizontalPadding: 6
                onClicked: topBarWin.toggleControlCenter()
                onMiddleClicked: topBarBackend.toggleMute()

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: (ev) => {
                        var d = ev.angleDelta.y !== 0 ? ev.angleDelta.y : ev.pixelDelta.y
                        if (d !== 0) {
                            topBarBackend.adjustVolumeStep(d > 0 ? 1 : -1)
                            ev.accepted = true
                        }
                    }
                }

                Kirigami.Icon {
                    source: (topBarBackend.volumeMuted || topBarBackend.volumePercent === 0)
                            ? "audio-volume-muted-symbolic"
                            : (topBarBackend.volumePercent < 40 ? "audio-volume-low-symbolic" : "audio-volume-high-symbolic")
                    implicitWidth: topBarWin.barIconPx
                    implicitHeight: topBarWin.barIconPx
                    isMask: true
                    color: topBarBackend.volumeMuted ? topBarWin.barTextSecondary : topBarWin.barTextPrimary
                }
            }

            // Bateria (somente laptops)
            BarPillButton {
                visible: topBarBackend.hasBattery
                horizontalPadding: 6
                onClicked: topBarWin.toggleControlCenter()

                Row {
                    spacing: 4
                    Kirigami.Icon {
                        source: topBarBackend.batteryCharging ? "battery-charging-symbolic" : "battery-good-symbolic"
                        implicitWidth: topBarWin.barIconPx
                        implicitHeight: topBarWin.barIconPx
                        isMask: true
                        color: topBarBackend.batteryPercent <= 15 && !topBarBackend.batteryCharging ? "#FF6B6B" : topBarWin.barTextPrimary
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: topBarBackend.batteryPercent + "%"
                        color: topBarWin.barTextPrimary
                        font.pixelSize: topBarWin.barFontSecondaryPx
                        font.weight: Font.Medium
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }

            // Lupa Spotlight (abre busca rápida KRunner / Rofi)
            BarPillButton {
                visible: dock.liveTopBarShowSearch
                horizontalPadding: 6
                onClicked: {
                    topBarWin.closeAllPopups()
                    topBarBackend.openSearch()
                }

                Kirigami.Icon {
                    source: "edit-find-symbolic"
                    implicitWidth: Math.max(14, topBarWin.barIconPx - 1)
                    implicitHeight: Math.max(14, topBarWin.barIconPx - 1)
                    isMask: true
                    color: topBarWin.barTextPrimary
                }
            }

            // Ícone do Centro de Controle (dois seletores estilo macOS)
            BarPillButton {
                horizontalPadding: 7
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "controlCenter")
                onClicked: topBarWin.toggleControlCenter()

                Item {
                    implicitWidth: Math.round(15 * topBarWin.barScale)
                    implicitHeight: Math.round(14 * topBarWin.barScale)

                    Item {
                        anchors.centerIn: parent
                        width: 15
                        height: 14
                        scale: Math.max(1.0, topBarWin.barScale)

                        // Pill superior (knob à esquerda)
                        Rectangle {
                            x: 0; y: 1
                            width: 15; height: 5.5; radius: 2.75
                            color: "transparent"
                            border.color: topBarWin.barTextPrimary
                            border.width: 1.2
                            Rectangle {
                                x: 1.2; anchors.verticalCenter: parent.verticalCenter
                                width: 3.4; height: 3.4; radius: 1.7
                                color: topBarWin.barTextPrimary
                            }
                        }
                        // Pill inferior (knob à direita)
                        Rectangle {
                            x: 0; y: 7.5
                            width: 15; height: 5.5; radius: 2.75
                            color: "transparent"
                            border.color: topBarWin.barTextPrimary
                            border.width: 1.2
                            Rectangle {
                                x: parent.width - width - 1.2; anchors.verticalCenter: parent.verticalCenter
                                width: 3.4; height: 3.4; radius: 1.7
                                color: topBarWin.barTextPrimary
                            }
                        }
                    }
                }
            }

            // Sino de Notificações (clique abre Central de Notificações; clique direito/meio alterna Não Perturbe)
            BarPillButton {
                visible: dock.liveTopBarShowNotifications
                horizontalPadding: 6
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "notifications")
                onClicked: topBarWin.toggleNotifications()
                onMiddleClicked: {
                    topBarBackend.toggleDoNotDisturb()
                    dock.liveTopBarDoNotDisturb = topBarBackend.doNotDisturb
                    dock.appSettings.topBarDoNotDisturb = dock.liveTopBarDoNotDisturb
                    if (typeof dock.appSettings.sync === "function") dock.appSettings.sync()
                }
                onRightClicked: {
                    topBarBackend.toggleDoNotDisturb()
                    dock.liveTopBarDoNotDisturb = topBarBackend.doNotDisturb
                    dock.appSettings.topBarDoNotDisturb = dock.liveTopBarDoNotDisturb
                    if (typeof dock.appSettings.sync === "function") dock.appSettings.sync()
                }

                Item {
                    implicitWidth: topBarWin.barIconPx + 1
                    implicitHeight: topBarWin.barIconPx

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        source: topBarBackend.doNotDisturb ? "notifications-disabled-symbolic" : "notifications-symbolic"
                        implicitWidth: topBarWin.barIconPx
                        implicitHeight: topBarWin.barIconPx
                        isMask: true
                        color: topBarBackend.doNotDisturb
                               ? topBarWin.barTextSecondary
                               : (topBarBackend.unreadNotificationCount > 0 ? dock.accentFocus : topBarWin.barTextPrimary)
                    }

                    Rectangle {
                        visible: !topBarBackend.doNotDisturb && topBarBackend.unreadNotificationCount > 0
                        anchors.right: parent.right
                        anchors.top: parent.top
                        width: Math.max(6, Math.round(6 * topBarWin.barScale))
                        height: width
                        radius: width / 2
                        color: dock.accentFocus
                    }
                }
            }

            // Relógio à direita (estilo macOS padrão)
            BarPillButton {
                id: rightClockBtn
                visible: dock.liveTopBarClockPosition === 0
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "calendar")
                onClicked: topBarWin.toggleCalendar(rightClockBtn)

                Text {
                    text: topBarWin.clockText
                    color: topBarWin.barTextPrimary
                    font.pixelSize: topBarWin.barFontPrimaryPx
                    font.weight: Font.DemiBold
                }
            }
        }
    }

    // ────────────────────────── HOST ÚNICO DE POPUPS DA BARRA SUPERIOR ──────────────────────────
    // Compartilha 1 única QQuickWindow + 1 único contexto OpenGL/Mesa entre todos os popups;
    // após 25s fechado, descarrega o host inteiro devolvendo memória ao sistema.
    Timer {
        id: popupHostUnloadTimer
        interval: 25000
        repeat: false
        onTriggered: {
            if (popupHostLoader.active && (!popupHostLoader.item || !popupHostLoader.item.visible)) {
                popupHostLoader.active = false
                gc()
                taskBackend.trimMemory()
            }
        }
    }

    Loader {
        id: popupHostLoader
        active: false
        sourceComponent: DockTopBarPopupHost {
            dock: topBarWin.dock
            topBar: topBarWin
            backend: topBarBackend
            task: taskBackend
            onVisibleChanged: {
                if (visible) popupHostUnloadTimer.stop()
                else popupHostUnloadTimer.restart()
            }
        }
        onLoaded: {
            if (item && topBarWin._pendingHostRequest) {
                const req = topBarWin._pendingHostRequest
                topBarWin._pendingHostRequest = null
                item.openView(req.viewName, req.opts)
            }
        }
    }

    Loader {
        id: toastLoader
        active: dock.liveTopBarEnabled && typeof topBarBackend !== "undefined" && topBarBackend !== null
                && Number(topBarBackend.activeToast.id || 0) > 0
        sourceComponent: DockTopBarNotificationToast {
            dock: topBarWin.dock
            topBar: topBarWin
        }
    }

    Loader {
        id: osdLoader
        active: dock.liveTopBarEnabled && dock.liveTopBarShowOsd
                && typeof topBarBackend !== "undefined" && topBarBackend !== null
                && topBarBackend.osdState && topBarBackend.osdState.active === true
        sourceComponent: DockTopBarOsdWindow {
            dock: topBarWin.dock
            backend: topBarBackend
        }
    }

    // Tooltip click-through sob demanda para ícones da bandeja na Barra Superior (posicionado abaixo da barra)
    Loader {
        id: trayTipLoader
        active: dock.liveTopBarEnabled && topBarWin.hoveredTipShown
                && topBarWin.hoveredTipText.length > 0 && !topBarWin.anyPopupOpen
        sourceComponent: Component {
            Window {
                id: tipWin
                readonly property int tipW: Math.min(260, Math.max(48, Math.round(tipTxt.implicitWidth + 20)))
                readonly property int tipH: Math.max(24, Math.round(tipTxt.implicitHeight + 10))
                width: tipW
                height: tipH
                minimumWidth: width
                minimumHeight: height
                visible: false
                color: "transparent"
                flags: Qt.ToolTip | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput | Qt.NoDropShadowWindowHint
                transientParent: null

                function syncTipPos() {
                    if (typeof topBarBackend === "undefined" || !topBarBackend) {
                        return
                    }
                    const screenW = (dock && dock.screen) ? dock.screen.width : 1920
                    const leftM = Math.max(8, Math.min(screenW - tipW - 8, Math.round(topBarWin.hoveredTipCenterX - (tipW * 0.5))))
                    topBarBackend.positionTopBarPopup(tipWin, leftM, topBarWin.popupTopOffset(), false, 0, tipW, tipH, false)
                }

                Component.onCompleted: {
                    if (typeof topBarBackend !== "undefined" && topBarBackend) {
                        topBarBackend.initTopBarPopup(tipWin, "agildodock-topbar-tip", true)
                        syncTipPos()
                    }
                    tipWin.show()
                }
                onWidthChanged: syncTipPos()
                Connections {
                    target: topBarWin
                    function onHoveredTipCenterXChanged() { tipWin.syncTipPos() }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: 8
                    color: dock.themeMenuBg
                    border.color: topBarWin.barBorderColor
                    border.width: 1

                    Text {
                        id: tipTxt
                        anchors.centerIn: parent
                        width: Math.min(240, implicitWidth)
                        text: topBarWin.hoveredTipText
                        color: topBarWin.barTextPrimary
                        font.pixelSize: Math.max(12, Math.round(12.5 * topBarWin.barScale))
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }

    // Botão pill reutilizável da barra superior
    component BarPillButton: Rectangle {
        id: pill
        default property alias innerContent: innerBox.data
        property bool active: false
        property int horizontalPadding: Math.max(6, Math.round(8 * topBarWin.barScale))
        property real maxContentWidth: 9999
        readonly property bool hovered: pillMa.containsMouse
        signal clicked()
        signal middleClicked()
        signal rightClicked()
        signal entered()

        implicitWidth: Math.min(maxContentWidth, innerBox.implicitWidth + horizontalPadding * 2)
        implicitHeight: Math.max(20, topBarWin.effectiveBarHeight - 2)
        radius: Math.min(Math.round(9 * topBarWin.barScale), Math.round(implicitHeight / 2))
        color: active ? topBarWin.pillActiveColor : (pillMa.containsMouse ? topBarWin.pillHoverColor : "transparent")
        Layout.alignment: Qt.AlignVCenter

        Behavior on color { ColorAnimation { duration: 90 } }

        Row {
            id: innerBox
            anchors.centerIn: parent
            spacing: 5
        }

        MouseArea {
            id: pillMa
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onEntered: pill.entered()
            onClicked: (mouse) => {
                if (mouse.button === Qt.RightButton) pill.rightClicked()
                else if (mouse.button === Qt.MiddleButton) pill.middleClicked()
                else pill.clicked()
            }
        }
    }
}
