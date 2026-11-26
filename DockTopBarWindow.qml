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

    readonly property int effectiveBarHeight: Math.max(22, Math.min(44, Math.round(dock.liveTopBarHeight)))
    readonly property int trayIconSize: Math.max(18, effectiveBarHeight - 2)
    readonly property int floatingTopMargin: 6
    readonly property int floatingSideMargin: 12
    readonly property int barCornerRadius: isFloating ? Math.min(Math.round(effectiveBarHeight / 2), Math.max(10, Math.round(dock.liveDockRadius * 0.65))) : 0

    readonly property var menuPopup: menuPopupLoader.item
    readonly property bool anyPopupOpen: Boolean(menuPopup && menuPopup.visible)
        || (ccLoader.active && ccLoader.item && ccLoader.item.visible)
        || (calLoader.active && calLoader.item && calLoader.item.visible)
        || (notifLoader.active && notifLoader.item && notifLoader.item.visible)
        || (mediaLoader.active && mediaLoader.item && mediaLoader.item.visible)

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
        return Qt.rgba(Qt.color(dock.liveGradientColorA).r,
                       Qt.color(dock.liveGradientColorA).g,
                       Qt.color(dock.liveGradientColorA).b,
                       effectiveOpacity)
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
        return Qt.rgba(Qt.color(dock.liveGradientColorC).r,
                       Qt.color(dock.liveGradientColorC).g,
                       Qt.color(dock.liveGradientColorC).b,
                       Math.min(0.96, effectiveOpacity + 0.05))
    }
    readonly property color barBorderColor: (isLightTheme || adaptiveDarkInk)
        ? Qt.rgba(0, 0, 0, isFloating ? 0.14 : 0.11)
        : Qt.rgba(1, 1, 1, isFloating ? Math.max(0.16, dock.liveBorderGlow * 0.55) : 0.14)
    readonly property color pillHoverColor: (isLightTheme || adaptiveDarkInk) ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(1, 1, 1, 0.13)
    readonly property color pillActiveColor: (isLightTheme || adaptiveDarkInk) ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.21)

    property string clockText: ""
    property real pendingTrayPopupX: 0
    property bool layerReady: false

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
        var timePart = now.toLocaleTimeString(loc, dock.liveTopBarShowSeconds ? "HH:mm:ss" : "HH:mm")
        clockText = datePart + "   " + timePart
    }

    function syncTopBarBlurOnly() {
        if (typeof topBarBackend === "undefined" || !topBarBackend || !topBarWin.visible) {
            return
        }
        var visibleH = Math.round(effectiveBarHeight + barSurface.slideOffsetY)
        if (!barSurfaceRetracted && dock.liveBg3dStyle !== 0 && barSurface.width > 10 && visibleH >= 6) {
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
                false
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
                shouldReserveSpace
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
                    true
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
            barSurfaceRetracted
        )
        syncTopBarBlurOnly()
    }

    function popupTopOffset() {
        return (isFloating ? (floatingTopMargin + effectiveBarHeight + 6) : (effectiveBarHeight + 4))
    }

    function openMenuPopupAt(mode, marginLeft, marginTop, anchorRight, marginRight, menuId) {
        menuPopupUnloadTimer.stop()
        if (menuPopupLoader.active && menuPopupLoader.item) {
            menuPopupLoader.item.openAt(mode, marginLeft, marginTop, anchorRight, marginRight, menuId)
            return
        }
        _pendingMenuArgs = {
            mode: mode,
            marginLeft: marginLeft,
            marginTop: marginTop,
            anchorRight: anchorRight,
            marginRight: marginRight,
            menuId: menuId
        }
        menuPopupLoader.active = true
    }

    function closeAllPopups() {
        if (menuPopup && menuPopup.visible) menuPopup.closePopup()
        if (ccLoader.active && ccLoader.item && ccLoader.item.visible) ccLoader.item.closePanel()
        if (calLoader.active && calLoader.item && calLoader.item.visible) calLoader.item.closePopup()
        if (notifLoader.active && notifLoader.item && notifLoader.item.visible) notifLoader.item.closePanel()
        if (mediaLoader.active && mediaLoader.item && mediaLoader.item.visible) mediaLoader.item.closePanel()
    }

    function openSystemMenu(btnItem) {
        if (menuPopup && menuPopup.visible && menuPopup.menuMode === "system") {
            menuPopup.closePopup()
            return
        }
        closeAllPopups()
        var pt = btnItem.mapToItem(null, 0, 0)
        var leftX = (isFloating ? floatingSideMargin : 0) + pt.x
        openMenuPopupAt("system", leftX, popupTopOffset(), false, 0, -1)
    }

    function openActiveAppMenu(btnItem) {
        if (menuPopup && menuPopup.visible && menuPopup.menuMode === "app") {
            menuPopup.closePopup()
            return
        }
        closeAllPopups()
        var pt = btnItem.mapToItem(null, 0, 0)
        var leftX = (isFloating ? floatingSideMargin : 0) + pt.x
        openMenuPopupAt("app", leftX, popupTopOffset(), false, 0, -1)
    }

    function openGlobalMenuFor(btnItem, menuId) {
        if (menuPopup && menuPopup.visible && menuPopup.menuMode === "dbusmenu" && menuPopup.openTopMenuId === menuId) {
            menuPopup.closePopup()
            return
        }
        if (ccLoader.active && ccLoader.item && ccLoader.item.visible) ccLoader.item.closePanel()
        if (calLoader.active && calLoader.item && calLoader.item.visible) calLoader.item.closePopup()
        if (notifLoader.active && notifLoader.item && notifLoader.item.visible) notifLoader.item.closePanel()
        if (mediaLoader.active && mediaLoader.item && mediaLoader.item.visible) mediaLoader.item.closePanel()

        var pt = btnItem.mapToItem(null, 0, 0)
        var leftX = (isFloating ? floatingSideMargin : 0) + pt.x
        topBarBackend.requestGlobalMenuPopup(menuId)
        openMenuPopupAt("dbusmenu", leftX, popupTopOffset(), false, 0, menuId)
    }

    function openBarContextMenu(localX) {
        closeAllPopups()
        var leftX = (isFloating ? floatingSideMargin : 0) + localX
        openMenuPopupAt("bar", leftX, popupTopOffset(), false, 0, -1)
    }

    function toggleControlCenter() {
        ccUnloadTimer.stop()
        if (menuPopup && menuPopup.visible) menuPopup.closePopup()
        if (calLoader.active && calLoader.item && calLoader.item.visible) calLoader.item.closePopup()
        if (notifLoader.active && notifLoader.item && notifLoader.item.visible) notifLoader.item.closePanel()
        if (mediaLoader.active && mediaLoader.item && mediaLoader.item.visible) mediaLoader.item.closePanel()
        if (ccLoader.active && ccLoader.item) {
            if (ccLoader.item.visible) {
                ccLoader.item.closePanel()
            } else {
                ccLoader.item.openPanel(popupTopOffset(), isFloating ? floatingSideMargin : 8)
            }
            return
        }
        ccLoader.active = true
    }

    function toggleNotifications() {
        notifUnloadTimer.stop()
        if (menuPopup && menuPopup.visible) menuPopup.closePopup()
        if (ccLoader.active && ccLoader.item && ccLoader.item.visible) ccLoader.item.closePanel()
        if (calLoader.active && calLoader.item && calLoader.item.visible) calLoader.item.closePopup()
        if (mediaLoader.active && mediaLoader.item && mediaLoader.item.visible) mediaLoader.item.closePanel()
        if (notifLoader.active && notifLoader.item) {
            if (notifLoader.item.visible) {
                notifLoader.item.closePanel()
            } else {
                notifLoader.item.openPanel(popupTopOffset(), isFloating ? floatingSideMargin : 8)
            }
            return
        }
        notifLoader.active = true
    }

    function toggleMediaPopup() {
        mediaUnloadTimer.stop()
        if (menuPopup && menuPopup.visible) menuPopup.closePopup()
        if (ccLoader.active && ccLoader.item && ccLoader.item.visible) ccLoader.item.closePanel()
        if (calLoader.active && calLoader.item && calLoader.item.visible) calLoader.item.closePopup()
        if (notifLoader.active && notifLoader.item && notifLoader.item.visible) notifLoader.item.closePanel()

        var screenW = (dock && dock.screen) ? dock.screen.width : topBarWin.width
        var leftX = Math.max(8, Math.round((screenW - 344) / 2))
        if (mediaLoader.active && mediaLoader.item) {
            if (mediaLoader.item.visible) {
                mediaLoader.item.closePanel()
            } else {
                mediaLoader.item.openAt(leftX, popupTopOffset())
            }
            return
        }
        _pendingMediaLeftX = leftX
        mediaLoader.active = true
    }

    function toggleCalendar(clockBtn) {
        calUnloadTimer.stop()
        if (menuPopup && menuPopup.visible) menuPopup.closePopup()
        if (ccLoader.active && ccLoader.item && ccLoader.item.visible) ccLoader.item.closePanel()
        if (notifLoader.active && notifLoader.item && notifLoader.item.visible) notifLoader.item.closePanel()
        if (mediaLoader.active && mediaLoader.item && mediaLoader.item.visible) mediaLoader.item.closePanel()

        var anchorRight = dock.liveTopBarClockPosition === 0
        var leftX = 0
        if (!anchorRight && clockBtn) {
            var pt = clockBtn.mapToItem(null, clockBtn.width / 2, 0)
            leftX = Math.max(8, (isFloating ? floatingSideMargin : 0) + pt.x - 148)
        }
        var rightM = isFloating ? floatingSideMargin : 8

        if (calLoader.active && calLoader.item) {
            if (calLoader.item.visible) {
                calLoader.item.closePopup()
            } else {
                calLoader.item.openAt(leftX, popupTopOffset(), anchorRight, rightM)
            }
            return
        }
        _pendingCalArgs = { leftX: leftX, anchorRight: anchorRight, rightM: rightM }
        calLoader.active = true
    }

    property var _pendingCalArgs: null
    property var _pendingMenuArgs: null
    property real _pendingMediaLeftX: 0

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

    Connections {
        target: topBarBackend
        function onTrayItemsChanged() {
            topBarWin.syncTrayListModel()
        }
        function onTrayMenuReady(service, menuPath) {
            if (ccLoader.active && ccLoader.item && ccLoader.item.visible) ccLoader.item.closePanel()
            if (calLoader.active && calLoader.item && calLoader.item.visible) calLoader.item.closePopup()
            if (notifLoader.active && notifLoader.item && notifLoader.item.visible) notifLoader.item.closePanel()
            if (mediaLoader.active && mediaLoader.item && mediaLoader.item.visible) mediaLoader.item.closePanel()
            var rightEdge = Math.max(8, (topBarWin.isFloating ? topBarWin.floatingSideMargin : 0) + (topBarWin.width - topBarWin.pendingTrayPopupX) - 120)
            topBarWin.openMenuPopupAt("dbusmenu", 0, topBarWin.popupTopOffset(), true, Math.max(8, rightEdge), -2)
        }
    }

    Connections {
        target: dock
        function onLiveTopBarEnabledChanged() { syncLayerShellAndBlur() }
        function onLiveTopBarStyleChanged() { syncLayerShellAndBlur(); blurSettleTimer.restart() }
        function onLiveTopBarHeightChanged() { syncLayerShellAndBlur(); blurSettleTimer.restart() }
        function onLiveTopBarAutoHideChanged() { syncLayerShellAndBlur(); blurSettleTimer.restart() }
        function onLiveTopBarDodgeMaximizedChanged() { syncLayerShellAndBlur(); blurSettleTimer.restart() }
        function onLiveTopBarHideInFullscreenChanged() { syncLayerShellAndBlur() }
        function onLiveTopBarShowSecondsChanged() { updateClockText() }
        function onLiveDockScreenNameChanged() { syncLayerShellAndBlur(); blurSettleTimer.restart() }
        function onLiveBg3dStyleChanged() { blurSettleTimer.restart() }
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
            if (!visible || hiddenForFullscreen || dock.liveAnimationProfile === 3) {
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

            // Botão Logo da Distro (Menu do Sistema estilo Apple Menu)
            BarPillButton {
                id: distroBtn
                active: Boolean(menuPopup && menuPopup.visible && menuPopup.menuMode === "system")
                onClicked: topBarWin.openSystemMenu(distroBtn)

                Kirigami.Icon {
                    source: (typeof taskBackend !== "undefined" && taskBackend) ? taskBackend.detectDistroLogoIcon() : "start-here-kde"
                    implicitWidth: 16
                    implicitHeight: 16
                    smooth: true
                }
            }

            // Nome do App em Foco (Negrito, estilo macOS)
            BarPillButton {
                id: activeAppBtn
                active: Boolean(menuPopup && menuPopup.visible && menuPopup.menuMode === "app")
                onClicked: topBarWin.openActiveAppMenu(activeAppBtn)

                Text {
                    text: topBarBackend.activeAppName
                    color: topBarWin.barTextPrimary
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    width: Math.min(implicitWidth, 185)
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
                        active: Boolean(menuPopup && menuPopup.visible && menuPopup.menuMode === "dbusmenu" && menuPopup.openTopMenuId === Number(modelData.id))
                        onClicked: topBarWin.openGlobalMenuFor(gmBtn, Number(modelData.id))
                        onEntered: {
                            // Comportamento macOS: se outro menu da barra já estiver aberto, passar o mouse troca na hora!
                            if (menuPopup && menuPopup.visible && menuPopup.menuMode === "dbusmenu" && menuPopup.openTopMenuId >= 0 && menuPopup.openTopMenuId !== Number(modelData.id)) {
                                topBarWin.openGlobalMenuFor(gmBtn, Number(modelData.id))
                            }
                        }

                        Text {
                            text: String(modelData.label || "")
                            color: topBarWin.barTextPrimary
                            font.pixelSize: 13
                            font.weight: Font.Normal
                        }
                    }
                }
            }

            // Separador sutil antes dos Workspaces
            Rectangle {
                visible: workspacesRow.visible
                implicitWidth: 1
                implicitHeight: 12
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
                        implicitWidth: isActive ? Math.max(20, wsTxt.implicitWidth + 10) : 18
                        implicitHeight: 18
                        radius: 9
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
                            font.pixelSize: 11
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
            width: Math.min(340, Math.max(0, barSurface.width - leftZone.width - rightZone.width - 36))
            visible: width >= 90

            // Relógio no centro (modo GNOME/Hyprland)
            BarPillButton {
                id: centerClockBtn
                anchors.centerIn: parent
                visible: dock.liveTopBarClockPosition === 1
                active: calLoader.active && calLoader.item && calLoader.item.visible
                onClicked: topBarWin.toggleCalendar(centerClockBtn)

                Text {
                    text: topBarWin.clockText
                    color: topBarWin.barTextPrimary
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
            }

            // Pill de Mídia ao vivo (clique abre popup dedicado "Tocando Agora"; clique do meio Play/Pause)
            BarPillButton {
                anchors.centerIn: parent
                visible: dock.liveTopBarClockPosition === 0 && dock.liveTopBarShowMedia && topBarBackend.mediaActive
                active: mediaLoader.active && mediaLoader.item && mediaLoader.item.visible
                maxContentWidth: parent.width - 12
                onClicked: topBarWin.toggleMediaPopup()
                onMiddleClicked: topBarBackend.mediaPlayPause()

                Row {
                    spacing: 6
                    Kirigami.Icon {
                        source: topBarBackend.mediaPlaying ? "media-playback-start-symbolic" : "media-playback-pause-symbolic"
                        implicitWidth: 12
                        implicitHeight: 12
                        isMask: true
                        color: topBarBackend.mediaPlaying ? dock.accentFocus : topBarWin.barTextSecondary
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: topBarBackend.mediaTitle + (topBarBackend.mediaArtist ? (" — " + topBarBackend.mediaArtist) : "")
                        color: topBarWin.barTextPrimary
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, 240)
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
        }

        // ────────── ZONA DIREITA: Bandeja SNI + Status + Centro de Controle + Relógio ──────────
        RowLayout {
            id: rightZone
            anchors.right: parent.right
            anchors.rightMargin: topBarWin.isFloating ? 10 : 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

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

                        onClicked: {
                            var pt = trayBtn.mapToItem(null, trayBtn.width / 2, topBarWin.effectiveBarHeight)
                            topBarWin.pendingTrayPopupX = pt.x
                            topBarBackend.activateTrayItem(model.service, model.path, Math.round(pt.x), Math.round(pt.y))
                        }
                        onMiddleClicked: {
                            var pt = trayBtn.mapToItem(null, trayBtn.width / 2, topBarWin.effectiveBarHeight)
                            topBarBackend.secondaryActivateTrayItem(model.service, model.path, Math.round(pt.x), Math.round(pt.y))
                        }
                        onRightClicked: {
                            var pt = trayBtn.mapToItem(null, trayBtn.width / 2, topBarWin.effectiveBarHeight)
                            topBarWin.pendingTrayPopupX = pt.x
                            topBarBackend.openTrayContextMenu(model.service, model.path, Math.round(pt.x), Math.round(pt.y))
                        }

                        Item {
                            readonly property int iconDim: model.hasPixmap === true ? topBarWin.trayIconSize : Math.min(18, topBarWin.trayIconSize)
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
                implicitHeight: 12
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
                    implicitWidth: 14
                    implicitHeight: 14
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
                    implicitWidth: 15
                    implicitHeight: 15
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
                    implicitWidth: 15
                    implicitHeight: 15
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
                        implicitWidth: 15
                        implicitHeight: 15
                        isMask: true
                        color: topBarBackend.batteryPercent <= 15 && !topBarBackend.batteryCharging ? "#FF6B6B" : topBarWin.barTextPrimary
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: topBarBackend.batteryPercent + "%"
                        color: topBarWin.barTextPrimary
                        font.pixelSize: 12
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
                    implicitWidth: 14
                    implicitHeight: 14
                    isMask: true
                    color: topBarWin.barTextPrimary
                }
            }

            // Ícone do Centro de Controle (dois seletores estilo macOS)
            BarPillButton {
                horizontalPadding: 7
                active: ccLoader.active && ccLoader.item && ccLoader.item.visible
                onClicked: topBarWin.toggleControlCenter()

                Item {
                    implicitWidth: 15
                    implicitHeight: 14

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

            // Sino de Notificações (clique abre Central de Notificações; clique direito/meio alterna Não Perturbe)
            BarPillButton {
                visible: dock.liveTopBarShowNotifications
                horizontalPadding: 6
                active: notifLoader.active && notifLoader.item && notifLoader.item.visible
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
                    implicitWidth: 16
                    implicitHeight: 15

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        source: topBarBackend.doNotDisturb ? "notifications-disabled-symbolic" : "notifications-symbolic"
                        implicitWidth: 15
                        implicitHeight: 15
                        isMask: true
                        color: topBarBackend.doNotDisturb
                               ? topBarWin.barTextSecondary
                               : (topBarBackend.unreadNotificationCount > 0 ? dock.accentFocus : topBarWin.barTextPrimary)
                    }

                    Rectangle {
                        visible: !topBarBackend.doNotDisturb && topBarBackend.unreadNotificationCount > 0
                        anchors.right: parent.right
                        anchors.top: parent.top
                        width: 6
                        height: 6
                        radius: 3
                        color: dock.accentFocus
                    }
                }
            }

            // Relógio à direita (estilo macOS padrão)
            BarPillButton {
                id: rightClockBtn
                visible: dock.liveTopBarClockPosition === 0
                active: calLoader.active && calLoader.item && calLoader.item.visible
                onClicked: topBarWin.toggleCalendar(rightClockBtn)

                Text {
                    text: topBarWin.clockText
                    color: topBarWin.barTextPrimary
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
            }
        }
    }

    // ────────────────────────── POPUPS DA BARRA SUPERIOR (CARREGAMENTO SOB DEMANDA) ──────────────────────────
    Timer {
        id: menuPopupUnloadTimer
        interval: 6000
        repeat: false
        onTriggered: {
            if (menuPopupLoader.active && (!menuPopupLoader.item || !menuPopupLoader.item.visible)) {
                menuPopupLoader.active = false
                gc()
                taskBackend.trimMemory()
            }
        }
    }

    Loader {
        id: menuPopupLoader
        active: false
        sourceComponent: DockTopBarMenuPopup {
            dock: topBarWin.dock
            topBar: topBarWin
            onVisibleChanged: {
                if (visible) menuPopupUnloadTimer.stop()
                else menuPopupUnloadTimer.restart()
            }
        }
        onLoaded: {
            if (item && topBarWin._pendingMenuArgs) {
                var a = topBarWin._pendingMenuArgs
                topBarWin._pendingMenuArgs = null
                item.openAt(a.mode, a.marginLeft, a.marginTop, a.anchorRight, a.marginRight, a.menuId)
            }
        }
    }

    Timer {
        id: ccUnloadTimer
        interval: 6000
        repeat: false
        onTriggered: {
            if (ccLoader.active && (!ccLoader.item || !ccLoader.item.visible)) {
                ccLoader.active = false
                gc()
                taskBackend.trimMemory()
            }
        }
    }

    Loader {
        id: ccLoader
        active: false
        sourceComponent: DockTopBarControlCenter {
            dock: topBarWin.dock
            topBar: topBarWin
            onVisibleChanged: {
                if (visible) ccUnloadTimer.stop()
                else ccUnloadTimer.restart()
            }
        }
        onLoaded: {
            if (item) {
                item.openPanel(topBarWin.popupTopOffset(), topBarWin.isFloating ? topBarWin.floatingSideMargin : 8)
            }
        }
    }

    Timer {
        id: calUnloadTimer
        interval: 6000
        repeat: false
        onTriggered: {
            if (calLoader.active && (!calLoader.item || !calLoader.item.visible)) {
                calLoader.active = false
                gc()
                taskBackend.trimMemory()
            }
        }
    }

    Loader {
        id: calLoader
        active: false
        sourceComponent: DockTopBarCalendarPopup {
            dock: topBarWin.dock
            topBar: topBarWin
            onVisibleChanged: {
                if (visible) calUnloadTimer.stop()
                else calUnloadTimer.restart()
            }
        }
        onLoaded: {
            if (item && topBarWin._pendingCalArgs) {
                var a = topBarWin._pendingCalArgs
                topBarWin._pendingCalArgs = null
                item.openAt(a.leftX, topBarWin.popupTopOffset(), a.anchorRight, a.rightM)
            }
        }
    }

    Timer {
        id: notifUnloadTimer
        interval: 6000
        repeat: false
        onTriggered: {
            if (notifLoader.active && (!notifLoader.item || !notifLoader.item.visible)) {
                notifLoader.active = false
                gc()
                taskBackend.trimMemory()
            }
        }
    }

    Loader {
        id: notifLoader
        active: false
        sourceComponent: DockTopBarNotificationsPopup {
            dock: topBarWin.dock
            topBar: topBarWin
            onVisibleChanged: {
                if (visible) notifUnloadTimer.stop()
                else notifUnloadTimer.restart()
            }
        }
        onLoaded: {
            if (item) {
                item.openPanel(topBarWin.popupTopOffset(), topBarWin.isFloating ? topBarWin.floatingSideMargin : 8)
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

    Timer {
        id: mediaUnloadTimer
        interval: 6000
        repeat: false
        onTriggered: {
            if (mediaLoader.active && (!mediaLoader.item || !mediaLoader.item.visible)) {
                mediaLoader.active = false
                gc()
                taskBackend.trimMemory()
            }
        }
    }

    Loader {
        id: mediaLoader
        active: false
        sourceComponent: DockTopBarMediaPopup {
            dock: topBarWin.dock
            topBar: topBarWin
            onVisibleChanged: {
                if (visible) mediaUnloadTimer.stop()
                else mediaUnloadTimer.restart()
            }
        }
        onLoaded: {
            if (item) {
                item.openAt(topBarWin._pendingMediaLeftX, topBarWin.popupTopOffset())
            }
        }
    }

    // Botão pill reutilizável da barra superior
    component BarPillButton: Rectangle {
        id: pill
        default property alias innerContent: innerBox.data
        property bool active: false
        property int horizontalPadding: 8
        property real maxContentWidth: 9999
        readonly property bool hovered: pillMa.containsMouse
        signal clicked()
        signal middleClicked()
        signal rightClicked()
        signal entered()

        implicitWidth: Math.min(maxContentWidth, innerBox.implicitWidth + horizontalPadding * 2)
        implicitHeight: Math.max(18, topBarWin.effectiveBarHeight - 4)
        radius: Math.min(7, Math.round(implicitHeight / 2))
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
