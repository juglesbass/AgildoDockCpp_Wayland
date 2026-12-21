import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami

// Menu de contexto flutuante integrado ao sistema (vidro translúcido + blur KWin + ícones simbólicos Breeze).
Window {
    id: menuWin

    required property var dock

    property real ctxLogicalCenter: -1
    property string ctxCmd: ""
    property string ctxName: ""
    property string ctxIcon: ""
    property bool ctxIsSurfaceMenu: false
    property bool ctxIsLauncher: false
    property bool ctxIsSeparator: false
    property bool ctxIsSystem: false
    property bool ctxIsWidget: false
    property bool ctxIsDownloads: false
    property bool ctxIsFolderStack: false
    property bool ctxIsMinimizedWindow: false
    property string ctxMinimizedUuid: ""
    property real ctxSurfaceGlobalX: 0
    property real ctxSurfaceGlobalY: 0
    property real ctxClickRootX: -1
    property real ctxClickRootY: -1
    property bool ctxIsDynamic: false
    property bool ctxIsRunning: false
    property bool ctxIsFocused: false
    property int ctxItemIndex: -1
    property var ctxDelegate: null
    property var ctxCustomCommands: []
    property var ctxRecentItems: []
    property var ctxOpenWindows: []

    readonly property int ctxOpenWindowsRows: (ctxIsAppItem && ctxOpenWindows && ctxOpenWindows.length >= 2) ? ctxOpenWindows.length : 0

    readonly property int ctxRecentCount: {
        var n = 0
        for (var i = 0; i < ctxRecentItems.length; ++i) {
            var it = ctxRecentItems[i]
            if (!it) continue
            var u = String(it.url || "")
            var l = String(it.label || "").trim()
            if (u.length > 0 || l.length > 0) n++
        }
        return n
    }

    property Item _anchorItem: null

    readonly property bool ctxIsAppItem: !ctxIsSurfaceMenu && !ctxIsLauncher && !ctxIsSystem && !ctxIsSeparator && !ctxIsMinimizedWindow
    readonly property bool ctxIsTrash: ctxIsSystem && (ctxCmd.includes("trash:/") || ctxIcon === "user-trash" || ctxIcon === "user-trash-full")
    readonly property bool ctxIsGenericSystem: (ctxIsSystem || ctxIsLauncher) && !ctxIsTrash && !ctxIsSeparator && !ctxIsMinimizedWindow
    readonly property int topSafeMargin: (dock.liveTopBarEnabled && dock.liveDockEdge !== 1)
        ? Math.max(8, Math.round(dock.liveTopBarHeight + 8))
        : 8

    readonly property bool isLightTheme: dock.liveThemeMode === 1
    readonly property bool useFullScreenOverlay: Boolean(typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland)
    readonly property bool isLiquidGlassStyle: dock.liveBg3dStyle !== 0 && DockTheme.presetMaterial(dock.livePresetName).glassLensEnabled === true

    // Fundo de vidro translúcido para o blur nativo do KWin aparecer com nitidez.
    readonly property color panelBgColor: {
        if (isLiquidGlassStyle) {
            return isLightTheme ? Qt.rgba(0.96, 0.97, 0.99, 0.64) : Qt.rgba(0.08, 0.09, 0.12, 0.56)
        }
        return dock.themeMenuBg
    }
    readonly property color panelBorderColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.13) : Qt.rgba(1, 1, 1, 0.18)
    readonly property color panelInnerRimColor: isLightTheme ? Qt.rgba(1, 1, 1, 0.45) : Qt.rgba(1, 1, 1, 0.07)
    readonly property color separatorColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.11)
    readonly property color dangerColor: isLightTheme ? "#DC2626" : "#FF6B6B"
    readonly property color dangerHoverBg: isLightTheme ? Qt.rgba(0.86, 0.15, 0.15, 0.12) : Qt.rgba(1.0, 0.36, 0.36, 0.18)
    readonly property color subtlePillBg: isLightTheme ? Qt.rgba(0, 0, 0, 0.06) : Qt.rgba(1, 1, 1, 0.09)

    readonly property real menuPadW: Math.round(7 * dock.liveScaleFactor)
    readonly property real menuPadH: Math.round(7 * dock.liveScaleFactor)
    readonly property real menuShadowPad: Math.round(14 * dock.liveScaleFactor)
    readonly property real menuFloatGap: Math.round(12 * dock.liveScaleFactor)
    readonly property real menuSideGap: Math.round(12 * dock.liveScaleFactor)
    readonly property real rowHeight: Math.round(33 * dock.liveScaleFactor)
    readonly property real rowSpacing: 2

    readonly property real menuContentW: Math.round(256 * dock.liveScaleFactor)
    readonly property real menuContentH: Math.max(44, Math.round(column.implicitHeight + (menuPadH * 2)))
    readonly property int overlayScreenWidth: (menuWin.dock.screen || menuWin.screen) ? (menuWin.dock.screen || menuWin.screen).width : 1920
    readonly property int overlayScreenHeight: (menuWin.dock.screen || menuWin.screen) ? (menuWin.dock.screen || menuWin.screen).height : 1080
    property real overlayPanelX: 0
    property real overlayPanelY: 0
    property real inlineSubX: 0
    property real inlineSubY: 0

    width: useFullScreenOverlay ? overlayScreenWidth : Math.round(menuContentW + (menuPadW * 2) + (menuShadowPad * 2))
    height: useFullScreenOverlay ? overlayScreenHeight : Math.round(menuContentH + (menuShadowPad * 2))
    // Sem Qt.Popup e com transientParent: null: a janela já é posicionada como superfície LayerShell,
    // evitando que o QtWayland tente criar um xdg_popup anexado à doca ("Cannot attach popup of unknown type").
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
    color: "transparent"
    transientParent: null

    property real lastMenuScreenX: 0
    property real lastMenuScreenY: 0

    function applyMenuBlur() {
        if (!visible || typeof taskBackend === "undefined" || !taskBackend) {
            return
        }
        if (typeof menuPanel !== "undefined" && menuPanel && menuPanel.width > 10 && menuPanel.height > 10) {
            taskBackend.enableWindowBlur(
                menuWin, true,
                Math.round(menuPanel.x),
                Math.round(menuPanel.y),
                Math.round(menuPanel.width),
                Math.round(menuPanel.height),
                Math.round(menuPanel.radius)
            )
        }
    }

    Timer {
        id: menuBlurSettleTimer
        interval: 45
        repeat: false
        onTriggered: menuWin.applyMenuBlur()
    }

    Component.onCompleted: {
        taskBackend.initLayerShellPopup(menuWin, "agildodock-contextmenu")
    }

    onMenuContentHChanged: {
        if (visible) {
            scheduleReposition()
            applyMenuBlur()
            menuBlurSettleTimer.restart()
        }
    }

    onActiveChanged: {
        if (!active && visible && (useFullScreenOverlay || !recentSubmenuWin.active) && !menuOpenGraceTimer.running) {
            focusLossDismissTimer.restart()
        } else if (active) {
            focusLossDismissTimer.stop()
        }
    }

    Timer {
        id: focusLossDismissTimer
        interval: 60
        repeat: false
        onTriggered: {
            if (menuWin.visible && !menuWin.active && (menuWin.useFullScreenOverlay || !recentSubmenuWin.active) && !menuWin.dock.active) {
                menuWin.closeMenu()
            }
        }
    }

    function closeMenu() {
        recentSubmenuOpen = false
        recentSubmenuAllowed = false
        submenuHoverOpenTimer.stop()
        submenuCloseTimer.stop()
        menuOpenGraceTimer.stop()
        focusLossDismissTimer.stop()
        menuBlurSettleTimer.stop()
        ctxOpenWindows = []
        menuWin.visible = false
    }

    property bool recentSubmenuOpen: false
    property bool recentSubmenuAllowed: false
    property Item recentSubmenuAnchor: null
    property Item pendingSubmenuAnchor: null

    function openRecentSubmenu(anchorRow) {
        if (!recentSubmenuAllowed || !anchorRow || ctxRecentCount <= 0) {
            return
        }
        recentSubmenuAnchor = anchorRow
        recentSubmenuOpen = true
        submenuCloseTimer.stop()
        repositionRecentSubmenu()
    }

    function requestRecentSubmenu(anchorRow) {
        if (!recentSubmenuAllowed || !anchorRow || ctxRecentCount <= 0) {
            return
        }
        pendingSubmenuAnchor = anchorRow
        submenuHoverOpenTimer.restart()
    }

    function cancelRecentSubmenuHover() {
        submenuHoverOpenTimer.stop()
        pendingSubmenuAnchor = null
        scheduleRecentSubmenuClose()
    }

    function clampToScreen(sc, targetX, targetY, w, h) {
        if (!sc) return { x: targetX, y: targetY }
        var minX = sc.virtualX + 4
        var maxX = sc.virtualX + sc.width - w - 4
        var minY = sc.virtualY + menuWin.topSafeMargin
        var maxY = sc.virtualY + sc.height - h - 4
        return {
            x: Math.max(minX, Math.min(targetX, maxX)),
            y: Math.max(minY, Math.min(targetY, maxY))
        }
    }

    function repositionRecentSubmenu() {
        if (!recentSubmenuAnchor || !recentSubmenuOpen) {
            return
        }
        var subW = useFullScreenOverlay ? inlineRecentSubPanel.width : recentSubmenuWin.width
        var subH = useFullScreenOverlay ? inlineRecentSubPanel.height : recentSubmenuWin.height
        var gap = Math.round(6 * dock.liveScaleFactor)

        if (useFullScreenOverlay) {
            var rowInRoot = recentSubmenuAnchor.mapToItem(menuRoot, 0, 0)
            var tx = Math.round(menuPanel.x + menuPanel.width + gap)
            if (tx + subW > menuRoot.width - 8) {
                tx = Math.round(menuPanel.x - subW - gap)
            }
            tx = Math.max(8, Math.min(Math.max(8, menuRoot.width - subW - 8), tx))
            var ty = Math.round(rowInRoot.y - menuPadH)
            ty = Math.max(8, Math.min(Math.max(8, menuRoot.height - subH - 8), ty))
            menuWin.inlineSubX = tx
            menuWin.inlineSubY = ty
            return
        }

        var rowLocal = recentSubmenuAnchor.mapToItem(null, 0, 0)
        var targetX = Math.round(lastMenuScreenX + rowLocal.x + recentSubmenuAnchor.width + gap)
        var targetY = Math.round(lastMenuScreenY + rowLocal.y - menuShadowPad)

        var sc = recentSubmenuWin.screen || menuWin.screen || menuWin.dock.screen
        if (sc && targetX + subW > sc.virtualX + sc.width - 4) {
            targetX = Math.round(lastMenuScreenX - subW - gap)
        }
        var clamped = clampToScreen(sc, targetX, targetY, subW, subH)
        targetX = clamped.x
        targetY = clamped.y

        var localMarginX = sc ? Math.max(0, Math.round(targetX - sc.virtualX)) : Math.max(0, Math.round(targetX))
        var localMarginY = sc ? Math.max(0, Math.round(targetY - sc.virtualY)) : Math.max(0, Math.round(targetY))
        taskBackend.repositionLayerShellPopup(recentSubmenuWin, 1, localMarginX, localMarginY)

        recentSubmenuWin.x = targetX
        recentSubmenuWin.y = targetY
    }

    function scheduleRecentSubmenuClose() {
        submenuCloseTimer.restart()
    }

    function cancelRecentSubmenuClose() {
        submenuCloseTimer.stop()
    }

    function openRecentItem(url) {
        const u = String(url || "")
        if (u.length > 0) {
            Qt.openUrlExternally(u)
        }
        closeMenu()
    }

    function openForSurface(anchorItem, globalX, globalY) {
        ctxIsSurfaceMenu = true
        _anchorItem = anchorItem
        ctxSurfaceGlobalX = globalX
        ctxSurfaceGlobalY = globalY
        ctxClickRootX = -1
        ctxClickRootY = -1
        ctxCmd = ""
        ctxName = ""
        ctxIcon = ""
        ctxIsLauncher = false
        ctxIsSeparator = false
        ctxIsSystem = false
        ctxIsWidget = false
        ctxIsDownloads = false
        ctxIsFolderStack = false
        ctxIsMinimizedWindow = false
        ctxMinimizedUuid = ""
        ctxIsDynamic = false
        ctxIsRunning = false
        ctxIsFocused = false
        ctxItemIndex = -1
        ctxDelegate = null
        ctxLogicalCenter = -1
        ctxCustomCommands = []
        ctxRecentItems = []
        ctxOpenWindows = []

        repositionForSurface()
        menuWin.show()
        menuWin.requestActivate()
        scheduleReposition()
    }

    function openForIcon(anchorItem, data) {
        if (!data) return
        ctxIsSurfaceMenu = false
        _anchorItem = anchorItem
        ctxCmd = String(data.cmd || "")
        ctxName = String(data.name || "")
        ctxIcon = String(data.icon || "")
        ctxIsLauncher = data.isLauncher === true
        ctxIsSeparator = data.isSeparator === true
        ctxIsSystem = data.isSystem === true
        ctxIsWidget = data.isWidget === true
        ctxIsDownloads = data.isDownloads === true
        ctxIsFolderStack = data.isFolderStack === true
        ctxIsMinimizedWindow = false
        ctxMinimizedUuid = ""
        ctxIsDynamic = data.isDynamic === true
        ctxIsRunning = data.isRunning === true
        ctxIsFocused = data.isFocused === true
        ctxItemIndex = data.itemIndex !== undefined ? data.itemIndex : -1
        ctxDelegate = data.delegate || null
        ctxLogicalCenter = data.logicalCenter !== undefined ? data.logicalCenter : -1
        ctxClickRootX = (data.clickRootX !== undefined && !isNaN(data.clickRootX)) ? data.clickRootX : -1
        ctxClickRootY = (data.clickRootY !== undefined && !isNaN(data.clickRootY)) ? data.clickRootY : -1
        ctxCustomCommands = dock.customCommandsFor(ctxCmd)
        const rawRecent = taskBackend.recentItemsForCommand(ctxCmd, 5)
        const filteredRecent = []
        for (let i = 0; i < rawRecent.length; ++i) {
            const it = rawRecent[i]
            if (!it) continue
            const u = String(it.url || "")
            const l = String(it.label || "").trim()
            if (u.length === 0 && l.length === 0) continue
            filteredRecent.push(it)
        }
        ctxRecentItems = filteredRecent
        ctxOpenWindows = (ctxIsAppItem && ctxIsRunning && typeof taskBackend !== "undefined" && taskBackend)
            ? taskBackend.openWindowsForCommand(ctxCmd).slice(0, 6)
            : []
        recentSubmenuOpen = false
        recentSubmenuAllowed = false
        recentSubmenuAnchor = null
        pendingSubmenuAnchor = null
        submenuHoverOpenTimer.stop()

        repositionAboveIcon()
        menuWin.show()
        menuWin.requestActivate()
        scheduleReposition()
    }

    function openForMinimizedWindow(anchorItem, data) {
        if (!data || !data.uuid) return
        ctxIsSurfaceMenu = false
        ctxIsMinimizedWindow = true
        ctxMinimizedUuid = String(data.uuid || "")
        _anchorItem = anchorItem
        ctxCmd = ""
        ctxName = String(data.title || qsTr("Janela minimizada"))
        ctxIcon = String(data.icon || "preferences-system-windows")
        ctxIsLauncher = false
        ctxIsSeparator = false
        ctxIsSystem = false
        ctxIsWidget = false
        ctxIsDownloads = false
        ctxIsFolderStack = false
        ctxIsDynamic = false
        ctxIsRunning = false
        ctxIsFocused = false
        ctxItemIndex = -1
        ctxDelegate = null
        ctxLogicalCenter = data.logicalCenter !== undefined ? data.logicalCenter : -1
        ctxClickRootX = (data.clickRootX !== undefined && !isNaN(data.clickRootX)) ? data.clickRootX : -1
        ctxClickRootY = (data.clickRootY !== undefined && !isNaN(data.clickRootY)) ? data.clickRootY : -1
        ctxCustomCommands = []
        ctxRecentItems = []
        ctxOpenWindows = []
        recentSubmenuOpen = false
        recentSubmenuAllowed = false
        recentSubmenuAnchor = null
        pendingSubmenuAnchor = null
        submenuHoverOpenTimer.stop()

        repositionAboveIcon()
        menuWin.show()
        menuWin.requestActivate()
        scheduleReposition()
    }

    function scheduleReposition() {
        repositionTimer.restart()
    }

    function _repositionAtRootPoint(relX, relY) {
        var edge = menuWin.dock.liveDockEdge
        var sc = menuWin.dock.screen || menuWin.screen

        var screenVirtualX = sc ? sc.virtualX : 0
        var screenVirtualY = sc ? sc.virtualY : 0
        var screenWidth = sc ? sc.width : 1920
        var screenHeight = sc ? sc.height : 1080

        var dockLocalX = (edge === 0 || edge === 1)
            ? Math.max(0, Math.round((screenWidth - menuWin.dock.width) * 0.5))
            : (edge === 3 ? Math.max(0, screenWidth - menuWin.dock.width) : 0)
        var dockLocalY = (edge === 2 || edge === 3)
            ? Math.max(0, Math.round((screenHeight - menuWin.dock.height) * 0.5))
            : (edge === 0 ? Math.max(0, screenHeight - menuWin.dock.height) : 0)

        var clickLocalX = dockLocalX + relX
        var clickLocalY = dockLocalY + relY

        var barDepth = Math.round(menuWin.dock.effectiveBarThickness + (menuWin.dock.liveDockMargin * menuWin.dock.liveScaleFactor))
        var iconPeakExtra = Math.max(0, Math.round(menuWin.dock.dockIconTopOverflowPx))
        var dockClearance = barDepth + iconPeakExtra

        if (menuWin.useFullScreenOverlay) {
            var panelW = Math.round(menuWin.menuContentW + (menuWin.menuPadW * 2))
            var panelH = Math.round(menuWin.menuContentH)
            var minPy = menuWin.topSafeMargin
            var px = 0
            var py = 0
            if (edge === 2) {
                px = Math.max(8, Math.min(screenWidth - panelW - 8, Math.round(dockClearance + menuSideGap)))
                py = Math.max(minPy, Math.min(screenHeight - panelH - 8, Math.round(clickLocalY - panelH * 0.5)))
            } else if (edge === 3) {
                px = Math.max(8, Math.min(screenWidth - panelW - 8, Math.round(screenWidth - dockClearance - menuSideGap - panelW)))
                py = Math.max(minPy, Math.min(screenHeight - panelH - 8, Math.round(clickLocalY - panelH * 0.5)))
            } else if (edge === 1) {
                px = Math.max(8, Math.min(screenWidth - panelW - 8, Math.round(clickLocalX - panelW * 0.5)))
                py = Math.max(8, Math.min(screenHeight - panelH - 8, Math.round(dockClearance + menuFloatGap)))
            } else {
                px = Math.max(8, Math.min(screenWidth - panelW - 8, Math.round(clickLocalX - panelW * 0.5)))
                py = Math.max(minPy, Math.min(screenHeight - panelH - 8, Math.round(screenHeight - dockClearance - menuFloatGap - panelH)))
            }
            menuWin.overlayPanelX = px
            menuWin.overlayPanelY = py
            menuWin.lastMenuScreenX = screenVirtualX + px
            menuWin.lastMenuScreenY = screenVirtualY + py
            if (menuWin.recentSubmenuOpen) {
                Qt.callLater(menuWin.repositionRecentSubmenu)
            }
            return
        }

        var menuW = menuWin.width
        var menuH = menuWin.height
        var minMarginY = Math.max(4, menuWin.topSafeMargin - menuShadowPad)
        var marginX = 0
        var marginY = 0
        var clampedLocalX = 0
        var clampedLocalY = 0

        if (edge === 2) {
            marginX = Math.max(4, Math.round(dockClearance + menuSideGap - menuShadowPad))
            marginY = Math.max(minMarginY, Math.min(screenHeight - menuH - 4, Math.round(clickLocalY - menuH / 2)))
            clampedLocalX = Math.max(4, Math.min(screenWidth - menuW - 4, marginX))
            clampedLocalY = marginY
        } else if (edge === 3) {
            marginX = Math.max(4, Math.round(dockClearance + menuSideGap - menuShadowPad))
            marginY = Math.max(minMarginY, Math.min(screenHeight - menuH - 4, Math.round(clickLocalY - menuH / 2)))
            clampedLocalX = Math.max(4, Math.min(screenWidth - menuW - 4, screenWidth - menuW - marginX))
            clampedLocalY = marginY
        } else if (edge === 1) {
            marginX = Math.max(4, Math.min(screenWidth - menuW - 4, Math.round(clickLocalX - menuW / 2)))
            marginY = Math.max(4, Math.round(dockClearance + menuFloatGap - menuShadowPad))
            clampedLocalX = marginX
            clampedLocalY = Math.max(4, Math.min(screenHeight - menuH - 4, marginY))
        } else {
            marginX = Math.max(4, Math.min(screenWidth - menuW - 4, Math.round(clickLocalX - menuW / 2)))
            marginY = Math.max(4, Math.round(dockClearance + menuFloatGap - menuShadowPad))
            clampedLocalX = marginX
            clampedLocalY = Math.max(minMarginY, Math.min(screenHeight - menuH - 4, screenHeight - menuH - marginY))
        }

        taskBackend.repositionLayerShellPopup(menuWin, edge, marginX, marginY)

        menuWin.lastMenuScreenX = screenVirtualX + clampedLocalX
        menuWin.lastMenuScreenY = screenVirtualY + clampedLocalY
        menuWin.x = menuWin.lastMenuScreenX
        menuWin.y = menuWin.lastMenuScreenY
    }

    function repositionForSurface() {
        _repositionAtRootPoint(ctxSurfaceGlobalX, ctxSurfaceGlobalY)
    }

    function repositionAboveIcon() {
        if (ctxIsSurfaceMenu) {
            repositionForSurface()
            return
        }
        if (ctxClickRootX >= 0 && ctxClickRootY >= 0) {
            _repositionAtRootPoint(ctxClickRootX, ctxClickRootY)
            return
        }
        if (!_anchorItem) {
            return
        }
        var gRel = _anchorItem.mapToItem(null, _anchorItem.width / 2, _anchorItem.height / 2)
        _repositionAtRootPoint(gRel.x, gRel.y)
    }

    Timer {
        id: repositionTimer
        interval: 16
        repeat: false
        onTriggered: {
            menuWin.repositionAboveIcon()
            menuWin.applyMenuBlur()
        }
    }

    onVisibleChanged: {
        if (visible) {
            recentSubmenuOpen = false
            recentSubmenuAllowed = false
            submenuHoverOpenTimer.stop()
            menuOpenGraceTimer.restart()
            dock.lockDockForContextMenu(true, ctxIsSurfaceMenu ? -1 : ctxLogicalCenter)
            if (!useFullScreenOverlay) {
                taskBackend.applyLayerShellKeyboardMode(2)
            }
            scheduleReposition()
            applyMenuBlur()
            Qt.callLater(applyMenuBlur)
            menuBlurSettleTimer.restart()
        } else {
            if (typeof taskBackend !== "undefined" && taskBackend) {
                taskBackend.enableWindowBlur(menuWin, false)
            }
            dock.lockDockForContextMenu(false)
            if (!useFullScreenOverlay) {
                dock.applyLayerShellFromSettings()
            }
            recentSubmenuOpen = false
            recentSubmenuAllowed = false
            recentSubmenuAnchor = null
            pendingSubmenuAnchor = null
            submenuHoverOpenTimer.stop()
            menuOpenGraceTimer.stop()
            menuBlurSettleTimer.stop()
            ctxDelegate = null
            _anchorItem = null
            ctxIsSurfaceMenu = false
            ctxIsMinimizedWindow = false
            ctxMinimizedUuid = ""
        }
    }

    readonly property var desktopNameFilters: [
        qsTr("Atalhos de aplicação (*.desktop)"),
        qsTr("Todos os ficheiros (*)")
    ]

    Timer {
        id: menuOpenGraceTimer
        interval: DockConstants.dockSlideAnimDurationMs
        repeat: false
        onTriggered: menuWin.recentSubmenuAllowed = true
    }

    Timer {
        id: submenuHoverOpenTimer
        interval: 140
        repeat: false
        onTriggered: {
            if (menuWin.pendingSubmenuAnchor) {
                menuWin.openRecentSubmenu(menuWin.pendingSubmenuAnchor)
            }
        }
    }

    Timer {
        id: submenuCloseTimer
        interval: DockConstants.dockSlideAnimDurationMs
        repeat: false
        onTriggered: menuWin.recentSubmenuOpen = false
    }

    Connections {
        target: menuWin.dock
        function onActiveChanged() {
            if (!menuWin.useFullScreenOverlay && menuWin.visible && !menuWin.dock.active && !menuWin.active && !recentSubmenuWin.active && !menuOpenGraceTimer.running) {
                focusLossDismissTimer.restart()
            }
        }
    }

    Shortcut {
        sequences: [StandardKey.Cancel]
        onActivated: menuWin.closeMenu()
    }

    // Ocultar automaticamente quando o mouse sai de cima do menu de contexto (modo não-overlay)
    HoverHandler {
        id: contextMenuHover
        enabled: !menuWin.useFullScreenOverlay
        target: menuWin.contentItem
        onHoveredChanged: {
            if (!menuWin.useFullScreenOverlay && !hovered && menuWin.visible) {
                contextLeaveDismissTimer.restart()
            } else {
                contextLeaveDismissTimer.stop()
            }
        }
    }

    Timer {
        id: contextLeaveDismissTimer
        interval: 420
        repeat: false
        onTriggered: {
            if (!menuWin.useFullScreenOverlay && menuWin.visible && !contextMenuHover.hovered && !menuWin.recentSubmenuOpen) {
                menuWin.closeMenu()
            }
        }
    }

    Item {
        id: menuRoot
        anchors.fill: parent

        // Backdrop transparente clicável no Hyprland para fechar ao clicar fora sem roubar blur
        MouseArea {
            anchors.fill: parent
            visible: menuWin.useFullScreenOverlay
            enabled: menuWin.useFullScreenOverlay && menuWin.visible
            acceptedButtons: Qt.AllButtons
            z: 0
            onPressed: function(mouse) {
                mouse.accepted = true
                menuWin.closeMenu()
            }
        }

        // Painel Principal do Menu (Vidro translúcido integrado ao compositor)
        Rectangle {
            id: menuPanel
            x: menuWin.useFullScreenOverlay ? menuWin.overlayPanelX : menuWin.menuShadowPad
            y: menuWin.useFullScreenOverlay ? menuWin.overlayPanelY : menuWin.menuShadowPad
            width: Math.round(menuWin.menuContentW + (menuWin.menuPadW * 2))
            height: menuWin.menuContentH
            radius: Math.round(14 * menuWin.dock.liveScaleFactor)
            color: menuWin.panelBgColor
            border.color: menuWin.panelBorderColor
            border.width: 1
            clip: true
            z: 2

            // Impede que cliques em áreas livres dentro do painel caiam no backdrop
            MouseArea {
                anchors.fill: parent
                z: -1
                acceptedButtons: Qt.AllButtons
                hoverEnabled: true
                onPressed: function(mouse) {
                    mouse.accepted = true
                }
            }

            scale: menuWin.visible ? 1.0 : 0.95
            opacity: menuWin.visible ? 1.0 : 0.0
            transformOrigin: menuWin.dock.liveDockEdge === 1 ? Item.Top
                             : menuWin.dock.liveDockEdge === 2 ? Item.Left
                             : menuWin.dock.liveDockEdge === 3 ? Item.Right
                             : Item.Bottom

            Behavior on scale {
                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
            }
            Behavior on opacity {
                NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
            }

            // Realce vítreo sutil no topo do menu
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: Math.max(16, Math.round(parent.height * 0.28))
                radius: parent.radius
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: menuWin.isLightTheme ? Qt.rgba(1, 1, 1, 0.24) : Qt.rgba(1, 1, 1, 0.075) }
                    GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                }
            }

            // Borda interna especular de 1px
            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Math.max(0, parent.radius - 1)
                color: "transparent"
                border.color: menuWin.panelInnerRimColor
                border.width: 1
            }

            Column {
                id: column
                width: menuWin.menuContentW
                x: menuWin.menuPadW
                y: menuWin.menuPadH
                spacing: menuWin.rowSpacing

                // Cabeçalho com ícone real do app + nome + pill de estado
                Item {
                    visible: menuWin.ctxIsAppItem || menuWin.ctxIsTrash || menuWin.ctxIsGenericSystem || menuWin.ctxIsMinimizedWindow
                    width: column.width
                    height: visible ? Math.round(34 * menuWin.dock.liveScaleFactor) : 0

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 8

                        Kirigami.Icon {
                            visible: menuWin.ctxIcon.length > 0
                            source: menuWin.ctxIcon
                            implicitWidth: Math.round(20 * menuWin.dock.liveScaleFactor)
                            implicitHeight: Math.round(20 * menuWin.dock.liveScaleFactor)
                            smooth: true
                            Layout.alignment: Qt.AlignVCenter
                        }

                        Text {
                            text: menuWin.ctxName.length > 0 ? menuWin.ctxName : menuWin.ctxCmd
                            color: menuWin.dock.themeTextPrimary
                            font.pixelSize: 13.5 * menuWin.dock.liveScaleFactor
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                        }

                        Rectangle {
                            visible: menuWin.ctxIsRunning
                            radius: height / 2
                            color: Qt.rgba(menuWin.dock.accentFocus.r, menuWin.dock.accentFocus.g, menuWin.dock.accentFocus.b, 0.18)
                            border.color: Qt.rgba(menuWin.dock.accentFocus.r, menuWin.dock.accentFocus.g, menuWin.dock.accentFocus.b, 0.42)
                            border.width: 1
                            implicitWidth: statusPillRow.implicitWidth + 14
                            implicitHeight: Math.round(20 * menuWin.dock.liveScaleFactor)
                            Layout.alignment: Qt.AlignVCenter

                            Row {
                                id: statusPillRow
                                anchors.centerIn: parent
                                spacing: 4

                                Rectangle {
                                    width: Math.round(6 * menuWin.dock.liveScaleFactor)
                                    height: width
                                    radius: width / 2
                                    color: menuWin.dock.accentFocus
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Text {
                                    text: menuWin.ctxIsFocused ? qsTr("Ativo") : qsTr("Aberto")
                                    color: menuWin.isLightTheme ? menuWin.dock.themeTextPrimary : menuWin.dock.accentFocus
                                    font.pixelSize: 10.5 * menuWin.dock.liveScaleFactor
                                    font.weight: Font.DemiBold
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                        }
                    }
                }

                ContextMenuSeparator {
                    rowVisible: menuWin.ctxIsAppItem || menuWin.ctxIsTrash || menuWin.ctxIsGenericSystem || menuWin.ctxIsMinimizedWindow
                }

                // ---- Ações de Janela Minimizada ----
                ContextMenuRow {
                    iconName: "window-restore-pip"
                    iconColor: menuWin.dock.accentIdle
                    label: qsTr("Restaurar janela")
                    rowVisible: menuWin.ctxIsMinimizedWindow
                    onRowClicked: {
                        if (menuWin.ctxMinimizedUuid.length > 0) {
                            taskBackend.focusWindowById(menuWin.ctxMinimizedUuid)
                        }
                        menuWin.closeMenu()
                    }
                }

                ContextMenuSeparator {
                    rowVisible: menuWin.ctxIsMinimizedWindow
                }

                ContextMenuRow {
                    iconName: "window-close-symbolic"
                    label: qsTr("Fechar janela")
                    isDanger: true
                    labelBold: true
                    rowVisible: menuWin.ctxIsMinimizedWindow
                    onRowClicked: {
                        if (menuWin.ctxMinimizedUuid.length > 0) {
                            taskBackend.closeWindowById(menuWin.ctxMinimizedUuid)
                        }
                        menuWin.closeMenu()
                    }
                }

                // ---- Ações de Separador ----
                ContextMenuRow {
                    iconName: "list-remove-all-symbolic"
                    label: qsTr("Remover separador")
                    isDanger: true
                    rowVisible: menuWin.ctxIsSeparator
                    onRowClicked: {
                        menuWin.dock.removeAppOrWidget({ cmd: menuWin.ctxCmd, name: menuWin.ctxName, isSeparator: true })
                        menuWin.closeMenu()
                    }
                }

                ContextMenuRow {
                    iconName: "configure"
                    label: qsTr("Preferências da doca…")
                    rowVisible: menuWin.ctxIsSeparator
                    onRowClicked: {
                        menuWin.dock.openSettingsGlobal()
                        menuWin.closeMenu()
                    }
                }

                // Subtítulo da seção de janelas abertas (quando 2+ janelas)
                Item {
                    visible: menuWin.ctxOpenWindowsRows > 0
                    width: column.width
                    height: visible ? Math.round(18 * menuWin.dock.liveScaleFactor) : 0

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("JANELAS ABERTAS (%1)").arg(menuWin.ctxOpenWindowsRows)
                        color: menuWin.dock.themeTextSecondary
                        font.pixelSize: 9.5 * menuWin.dock.liveScaleFactor
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.6
                    }
                }

                // Lista direta de janelas abertas quando o app possui 2+ janelas.
                Repeater {
                    model: menuWin.ctxOpenWindowsRows > 0 ? menuWin.ctxOpenWindows : []
                    delegate: Rectangle {
                        required property var modelData
                        width: column.width
                        height: menuWin.rowHeight
                        radius: Math.round(8 * menuWin.dock.liveScaleFactor)
                        color: winRowMouse.containsMouse ? menuWin.dock.themeMenuHover : "transparent"
                        scale: winRowMouse.pressed ? 0.985 : 1.0

                        Behavior on color { ColorAnimation { duration: 90 } }
                        Behavior on scale { NumberAnimation { duration: 80 } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 6
                            spacing: 8

                            Rectangle {
                                width: Math.round(7 * menuWin.dock.liveScaleFactor)
                                height: width
                                radius: width / 2
                                color: modelData.isActive ? menuWin.dock.accentFocus
                                       : (modelData.isMinimized ? "transparent" : menuWin.dock.themeTextSecondary)
                                border.color: modelData.isMinimized ? menuWin.dock.themeTextSecondary : "transparent"
                                border.width: modelData.isMinimized ? 1.5 : 0
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Text {
                                Layout.fillWidth: true
                                text: String(modelData.title || menuWin.ctxName || qsTr("Janela"))
                                color: modelData.isMinimized ? menuWin.dock.themeTextSecondary : menuWin.dock.themeTextPrimary
                                font.pixelSize: 12.5 * menuWin.dock.liveScaleFactor
                                font.weight: modelData.isActive === true ? Font.DemiBold : Font.Normal
                                elide: Text.ElideRight
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Rectangle {
                                implicitWidth: Math.round(22 * menuWin.dock.liveScaleFactor)
                                implicitHeight: Math.round(22 * menuWin.dock.liveScaleFactor)
                                radius: Math.round(6 * menuWin.dock.liveScaleFactor)
                                color: winCloseMouse.containsMouse ? menuWin.dangerHoverBg : "transparent"
                                opacity: (winRowMouse.containsMouse || winCloseMouse.containsMouse) ? 1.0 : 0.55
                                Layout.alignment: Qt.AlignVCenter

                                Behavior on color { ColorAnimation { duration: 90 } }

                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    source: "window-close-symbolic"
                                    implicitWidth: Math.round(13 * menuWin.dock.liveScaleFactor)
                                    implicitHeight: Math.round(13 * menuWin.dock.liveScaleFactor)
                                    isMask: true
                                    color: winCloseMouse.containsMouse ? menuWin.dangerColor : menuWin.dock.themeTextSecondary
                                }

                                MouseArea {
                                    id: winCloseMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (modelData.uuid) {
                                            taskBackend.closeWindowById(String(modelData.uuid))
                                        }
                                        menuWin.closeMenu()
                                    }
                                }
                            }
                        }

                        MouseArea {
                            id: winRowMouse
                            anchors.fill: parent
                            anchors.rightMargin: Math.round(30 * menuWin.dock.liveScaleFactor)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (modelData.uuid) {
                                    taskBackend.focusWindowById(String(modelData.uuid))
                                }
                                menuWin.closeMenu()
                            }
                        }
                    }
                }

                ContextMenuSeparator {
                    rowVisible: menuWin.ctxOpenWindowsRows > 0
                }

                ContextMenuRow {
                    iconName: "window-new-symbolic"
                    label: qsTr("Nova janela")
                    iconColor: menuWin.dock.accentIdle
                    labelColor: menuWin.dock.themeTextPrimary
                    rowVisible: menuWin.ctxIsAppItem
                    onRowClicked: {
                        if (menuWin.ctxDelegate && !menuWin.ctxDelegate.isLaunching) {
                            taskBackend.forceLaunchApp(menuWin.ctxCmd)
                        }
                        menuWin.closeMenu()
                    }
                }

                ContextMenuSubmenuRow {
                    id: recentMenuRow
                    iconName: "document-open-recent-symbolic"
                    label: qsTr("Ficheiros recentes")
                    rowVisible: menuWin.ctxIsAppItem && menuWin.ctxRecentCount > 0
                    subMenuOpen: menuWin.recentSubmenuOpen
                    onRowEntered: menuWin.requestRecentSubmenu(recentMenuRow)
                    onRowExited: menuWin.cancelRecentSubmenuHover()
                }

                ContextMenuRow {
                    iconName: "media-playback-start-symbolic"
                    label: qsTr("Abrir")
                    rowVisible: menuWin.ctxIsAppItem && !menuWin.ctxIsRunning
                    onRowClicked: {
                        if (menuWin.ctxDelegate && typeof menuWin.ctxDelegate.startLaunchBounce === "function") {
                            menuWin.ctxDelegate.startLaunchBounce()
                        }
                        taskBackend.launchApp(menuWin.ctxCmd)
                        menuWin.closeMenu()
                    }
                }

                ContextMenuRow {
                    iconName: menuWin.ctxIsFocused ? "window-minimize-pip" : "window-restore-pip"
                    label: menuWin.ctxIsFocused ? qsTr("Minimizar") : qsTr("Restaurar")
                    rowVisible: menuWin.ctxIsAppItem && menuWin.ctxIsRunning
                    onRowClicked: {
                        if (menuWin.ctxIsFocused && menuWin._anchorItem) {
                            menuWin.dock.playMinimizeSuckAt(menuWin._anchorItem)
                        }
                        if (menuWin.ctxDelegate) {
                            menuWin.ctxDelegate.playFocusBounce()
                        }
                        taskBackend.launchApp(menuWin.ctxCmd)
                        menuWin.closeMenu()
                    }
                }

                ContextMenuRow {
                    iconName: menuWin.ctxIsDynamic ? "window-pin-symbolic" : "window-unpin-symbolic"
                    label: menuWin.ctxIsDynamic ? qsTr("Fixar na doca") : qsTr("Desafixar da doca")
                    rowVisible: menuWin.ctxIsAppItem && (menuWin.ctxIsDynamic || !(menuWin.dock.isPermanentPinnedIndex(menuWin.ctxItemIndex) || menuWin.dock.isPermanentPinnedCommand(menuWin.ctxCmd)))
                    onRowClicked: {
                        if (menuWin.ctxIsDynamic) {
                            menuWin.dock.appModel.append({
                                name: menuWin.ctxName,
                                icon: menuWin.ctxIcon,
                                cmd: menuWin.ctxCmd
                            })
                            menuWin.dock.saveApps()
                        } else if (menuWin.ctxItemIndex >= 0) {
                            menuWin.dock.unpinApp(menuWin.ctxItemIndex)
                        }
                        menuWin.closeMenu()
                    }
                }

                ContextMenuSeparator {
                    rowVisible: menuWin.ctxIsAppItem
                }

                ContextMenuRow {
                    iconName: "input-mouse-click-left-symbolic"
                    label: qsTr("Clique esquerdo")
                    badgeText: {
                        const names = [qsTr("Padrão"), qsTr("Menu"), qsTr("Nova janela")]
                        const idx = menuWin.dock.effectiveLeftClickAction(menuWin.ctxCmd)
                        return names[idx] || names[0]
                    }
                    rowVisible: menuWin.ctxIsAppItem
                    onRowClicked: {
                        const cur = menuWin.dock.effectiveLeftClickAction(menuWin.ctxCmd)
                        menuWin.dock.setAppClickRule(menuWin.ctxCmd, "leftClickAction", (cur + 1) % 3)
                        menuWin.closeMenu()
                    }
                }

                ContextMenuRow {
                    iconName: "configure-shortcuts-symbolic"
                    label: qsTr("Clique do meio")
                    badgeText: {
                        const names = [qsTr("Padrão"), qsTr("Fechar"), qsTr("Nova janela"), qsTr("Minimizar")]
                        const idx = menuWin.dock.effectiveMiddleClickAction(menuWin.ctxCmd)
                        return names[idx] || names[0]
                    }
                    rowVisible: menuWin.ctxIsAppItem
                    onRowClicked: {
                        const cur = menuWin.dock.effectiveMiddleClickAction(menuWin.ctxCmd)
                        menuWin.dock.setAppClickRule(menuWin.ctxCmd, "middleClickAction", (cur + 1) % 4)
                        menuWin.closeMenu()
                    }
                }

                ContextMenuRow {
                    iconName: "configure"
                    label: qsTr("Preferências da doca…")
                    rowVisible: menuWin.ctxIsAppItem
                    onRowClicked: {
                        menuWin.dock.openSettingsGlobal()
                        menuWin.closeMenu()
                    }
                }

                ContextMenuSeparator {
                    rowVisible: menuWin.ctxIsAppItem && menuWin.ctxIsRunning
                }

                ContextMenuRow {
                    iconName: "window-close-symbolic"
                    label: qsTr("Fechar programa")
                    isDanger: true
                    labelBold: true
                    rowVisible: menuWin.ctxIsAppItem && menuWin.ctxIsRunning
                    onRowClicked: {
                        taskBackend.closeApp(menuWin.ctxCmd)
                        if (menuWin.ctxDelegate) {
                            menuWin.ctxDelegate.isRunning = false
                            menuWin.ctxDelegate.isFocused = false
                        }
                        menuWin.closeMenu()
                    }
                }

                // ---- Ações de Lixeira ----
                ContextMenuRow {
                    iconName: "folder-open-recent-symbolic"
                    label: qsTr("Abrir Reciclagem")
                    rowVisible: menuWin.ctxIsTrash
                    onRowClicked: {
                        taskBackend.launchApp(menuWin.ctxCmd)
                        menuWin.closeMenu()
                    }
                }

                ContextMenuRow {
                    iconName: "trash-empty-symbolic"
                    label: taskBackend.trashIsEmpty ? qsTr("Reciclagem vazia") : qsTr("Esvaziar Reciclagem (%1 itens)").arg(taskBackend.trashCount)
                    isDanger: !taskBackend.trashIsEmpty
                    labelBold: !taskBackend.trashIsEmpty
                    rowVisible: menuWin.ctxIsTrash
                    onRowClicked: {
                        if (!taskBackend.trashIsEmpty) {
                            taskBackend.emptyTrash()
                        }
                        menuWin.closeMenu()
                    }
                }

                // ---- Ações de Sistema / Launcher ----
                ContextMenuRow {
                    iconName: "folder-open-recent-symbolic"
                    label: (menuWin.ctxIsFolderStack || menuWin.ctxIsDownloads) ? qsTr("Abrir pasta no Dolphin") : qsTr("Abrir")
                    rowVisible: menuWin.ctxIsGenericSystem
                    onRowClicked: {
                        taskBackend.launchApp(menuWin.ctxCmd)
                        menuWin.closeMenu()
                    }
                }

                ContextMenuRow {
                    iconName: "list-remove-all-symbolic"
                    label: menuWin.ctxIsFolderStack ? qsTr("Remover pasta da doca") : qsTr("Remover da doca")
                    isDanger: true
                    rowVisible: menuWin.ctxIsGenericSystem && (menuWin.ctxIsWidget || menuWin.ctxIsFolderStack)
                    onRowClicked: {
                        menuWin.dock.removeAppOrWidget({ cmd: menuWin.ctxCmd, name: menuWin.ctxName })
                        menuWin.closeMenu()
                    }
                }

                ContextMenuRow {
                    iconName: "configure"
                    label: qsTr("Preferências da doca…")
                    rowVisible: menuWin.ctxIsGenericSystem
                    onRowClicked: {
                        menuWin.dock.openSettingsGlobal()
                        menuWin.closeMenu()
                    }
                }

                // ---- Menu da Superfície da Doca ----
                ContextMenuRow {
                    iconName: "configure"
                    iconColor: menuWin.dock.accentIdle
                    label: qsTr("Preferências da doca…")
                    rowVisible: menuWin.ctxIsSurfaceMenu
                    onRowClicked: {
                        menuWin.dock.openSettingsGlobal()
                        menuWin.closeMenu()
                    }
                }

                ContextMenuSeparator {
                    rowVisible: menuWin.ctxIsSurfaceMenu
                }

                ContextMenuRow {
                    iconName: "preferences-desktop-plasma-theme"
                    label: qsTr("Adicionar Widgets & Atalhos…")
                    rowVisible: menuWin.ctxIsSurfaceMenu
                    onRowClicked: {
                        menuWin.closeMenu()
                        menuWin.dock.openWidgetPickerGlobal()
                    }
                }

                ContextMenuRow {
                    iconName: "list-add-font-symbolic"
                    label: qsTr("Adicionar aplicativo à doca…")
                    rowVisible: menuWin.ctxIsSurfaceMenu
                    onRowClicked: {
                        menuWin.closeMenu()
                        menuWin.dock.openPinnedAppPicker()
                    }
                }

                ContextMenuRow {
                    iconName: "folder-new-symbolic"
                    label: qsTr("Adicionar pilha de pasta…")
                    rowVisible: menuWin.ctxIsSurfaceMenu
                    onRowClicked: {
                        menuWin.closeMenu()
                        menuWin.dock.openFolderStackPicker()
                    }
                }

                ContextMenuRow {
                    iconName: "document-open-data-symbolic"
                    label: qsTr("Adicionar atalho do sistema…")
                    rowVisible: menuWin.ctxIsSurfaceMenu
                    onRowClicked: {
                        menuWin.closeMenu()
                        menuWin.dock.openSystemShortcutPicker()
                    }
                }

                ContextMenuSeparator {
                    rowVisible: menuWin.ctxIsSurfaceMenu
                }

                ContextMenuRow {
                    iconName: "view-refresh-symbolic"
                    label: qsTr("Atualizar lista de apps")
                    rowVisible: menuWin.ctxIsSurfaceMenu
                    onRowClicked: {
                        menuWin.dock.updateDynamicApps()
                        menuWin.closeMenu()
                    }
                }

                ContextMenuRow {
                    iconName: menuWin.dock.visible ? "view-hidden-symbolic" : "view-visible-off-symbolic"
                    label: menuWin.dock.visible ? qsTr("Ocultar doca") : qsTr("Mostrar doca")
                    rowVisible: menuWin.ctxIsSurfaceMenu
                    onRowClicked: {
                        menuWin.dock.toggleDockGlobal()
                        menuWin.closeMenu()
                    }
                }

                ContextMenuSeparator {
                    rowVisible: menuWin.ctxIsSurfaceMenu
                }

                ContextMenuRow {
                    iconName: "application-exit-symbolic"
                    label: qsTr("Sair da AgildoDock")
                    isDanger: true
                    labelBold: true
                    rowVisible: menuWin.ctxIsSurfaceMenu
                    onRowClicked: {
                        menuWin.closeMenu()
                        Qt.quit()
                    }
                }
            }
        }

        // Submenu inline no Hyprland (mantido dentro do overlay exclusivo sem disputar foco/z-order)
        Rectangle {
            id: inlineRecentSubPanel
            visible: menuWin.useFullScreenOverlay && menuWin.recentSubmenuOpen && menuWin.ctxRecentCount > 0
            x: menuWin.inlineSubX
            y: menuWin.inlineSubY
            width: Math.round(Math.round(248 * menuWin.dock.liveScaleFactor) + (menuWin.menuPadW * 2))
            height: Math.max(36, Math.round(inlineSubColumn.implicitHeight + (menuWin.menuPadH * 2)))
            radius: Math.round(14 * menuWin.dock.liveScaleFactor)
            color: menuWin.panelBgColor
            border.color: menuWin.panelBorderColor
            border.width: 1
            clip: true
            z: 3

            MouseArea {
                anchors.fill: parent
                z: -1
                acceptedButtons: Qt.AllButtons
                hoverEnabled: true
                onPressed: function(mouse) {
                    mouse.accepted = true
                }
            }

            HoverHandler {
                onHoveredChanged: {
                    if (hovered) {
                        menuWin.cancelRecentSubmenuClose()
                    } else {
                        menuWin.scheduleRecentSubmenuClose()
                    }
                }
            }

            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: Math.max(14, Math.round(parent.height * 0.28))
                radius: parent.radius
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: menuWin.isLightTheme ? Qt.rgba(1, 1, 1, 0.24) : Qt.rgba(1, 1, 1, 0.075) }
                    GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                }
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Math.max(0, parent.radius - 1)
                color: "transparent"
                border.color: menuWin.panelInnerRimColor
                border.width: 1
            }

            Column {
                id: inlineSubColumn
                width: Math.round(248 * menuWin.dock.liveScaleFactor)
                x: menuWin.menuPadW
                y: menuWin.menuPadH
                spacing: menuWin.rowSpacing

                Repeater {
                    model: menuWin.ctxRecentItems
                    delegate: Rectangle {
                        required property var modelData
                        width: parent.width
                        height: menuWin.rowHeight
                        radius: Math.round(8 * menuWin.dock.liveScaleFactor)
                        color: inlineItemMouse.containsMouse ? menuWin.dock.themeMenuHover : "transparent"

                        Behavior on color { ColorAnimation { duration: 90 } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 8

                            Kirigami.Icon {
                                source: "document-open-data-symbolic"
                                implicitWidth: Math.round(15 * menuWin.dock.liveScaleFactor)
                                implicitHeight: Math.round(15 * menuWin.dock.liveScaleFactor)
                                isMask: true
                                color: menuWin.dock.themeTextSecondary
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Text {
                                Layout.fillWidth: true
                                verticalAlignment: Text.AlignVCenter
                                text: String(modelData.label || modelData.url || "")
                                color: menuWin.dock.themeTextPrimary
                                font.pixelSize: 12.5 * menuWin.dock.liveScaleFactor
                                elide: Text.ElideMiddle
                            }
                        }

                        MouseArea {
                            id: inlineItemMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: menuWin.cancelRecentSubmenuClose()
                            onClicked: menuWin.openRecentItem(String(modelData.url || ""))
                        }
                    }
                }
            }
        }
    }

    // Submenu flutuante de recentes (vidro translúcido + blur KWin)
    Window {
        id: recentSubmenuWin

        readonly property real subPadW: menuWin.menuPadW
        readonly property real subPadH: menuWin.menuPadH
        readonly property real subContentW: Math.round(248 * menuWin.dock.liveScaleFactor)
        readonly property real subContentH: Math.max(36, Math.round(subColumn.implicitHeight + (subPadH * 2)))

        width: Math.round(subContentW + (subPadW * 2) + (menuWin.menuShadowPad * 2))
        height: Math.round(subContentH + (menuWin.menuShadowPad * 2))
        visible: !menuWin.useFullScreenOverlay && menuWin.recentSubmenuOpen
        flags: Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint | Qt.WindowDoesNotAcceptFocus
        color: "transparent"
        transientParent: null

        function applySubBlur() {
            if (!visible || typeof taskBackend === "undefined" || !taskBackend) {
                return
            }
            if (subPanel.width > 10 && subPanel.height > 10) {
                taskBackend.enableWindowBlur(
                    recentSubmenuWin, true,
                    Math.round(subPanel.x),
                    Math.round(subPanel.y),
                    Math.round(subPanel.width),
                    Math.round(subPanel.height),
                    Math.round(subPanel.radius)
                )
            }
        }

        Timer {
            id: subBlurSettleTimer
            interval: 45
            repeat: false
            onTriggered: recentSubmenuWin.applySubBlur()
        }

        Component.onCompleted: {
            taskBackend.initLayerShellPopup(recentSubmenuWin, "agildodock-contextmenu-sub")
        }

        onVisibleChanged: {
            if (visible) {
                menuWin.repositionRecentSubmenu()
                applySubBlur()
                Qt.callLater(applySubBlur)
                subBlurSettleTimer.restart()
            } else if (typeof taskBackend !== "undefined" && taskBackend) {
                subBlurSettleTimer.stop()
                taskBackend.enableWindowBlur(recentSubmenuWin, false)
            }
        }

        HoverHandler {
            onHoveredChanged: {
                if (hovered) {
                    menuWin.cancelRecentSubmenuClose()
                } else {
                    menuWin.scheduleRecentSubmenuClose()
                }
            }
        }

        Item {
            anchors.fill: parent

            Rectangle {
                id: subPanel
                x: menuWin.menuShadowPad
                y: menuWin.menuShadowPad
                width: Math.round(recentSubmenuWin.subContentW + (recentSubmenuWin.subPadW * 2))
                height: recentSubmenuWin.subContentH
                radius: Math.round(14 * menuWin.dock.liveScaleFactor)
                color: menuWin.panelBgColor
                border.color: menuWin.panelBorderColor
                border.width: 1
                clip: true

                scale: menuWin.recentSubmenuOpen ? 1.0 : 0.96
                opacity: menuWin.recentSubmenuOpen ? 1.0 : 0.0
                transformOrigin: Item.Left

                Behavior on scale {
                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                }
                Behavior on opacity {
                    NumberAnimation { duration: 100 }
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 1
                    radius: Math.max(0, parent.radius - 1)
                    color: "transparent"
                    border.color: menuWin.panelInnerRimColor
                    border.width: 1
                }

                Column {
                    id: subColumn
                    width: recentSubmenuWin.subContentW
                    x: recentSubmenuWin.subPadW
                    y: recentSubmenuWin.subPadH
                    spacing: menuWin.rowSpacing

                    Repeater {
                        model: menuWin.ctxRecentItems
                        delegate: Rectangle {
                            required property var modelData
                            width: parent.width
                            height: menuWin.rowHeight
                            radius: Math.round(8 * menuWin.dock.liveScaleFactor)
                            color: itemMouse.containsMouse ? menuWin.dock.themeMenuHover : "transparent"

                            Behavior on color { ColorAnimation { duration: 90 } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 8

                                Kirigami.Icon {
                                    source: "document-open-data-symbolic"
                                    implicitWidth: Math.round(15 * menuWin.dock.liveScaleFactor)
                                    implicitHeight: Math.round(15 * menuWin.dock.liveScaleFactor)
                                    isMask: true
                                    color: menuWin.dock.themeTextSecondary
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                Text {
                                    Layout.fillWidth: true
                                    verticalAlignment: Text.AlignVCenter
                                    text: String(modelData.label || modelData.url || "")
                                    color: menuWin.dock.themeTextPrimary
                                    font.pixelSize: 12.5 * menuWin.dock.liveScaleFactor
                                    elide: Text.ElideMiddle
                                }
                            }

                            MouseArea {
                                id: itemMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: menuWin.cancelRecentSubmenuClose()
                                onClicked: menuWin.openRecentItem(String(modelData.url || ""))
                            }
                        }
                    }
                }
            }
        }
    }

    component ContextMenuSubmenuRow: Rectangle {
        id: subRow
        required property string label
        property string iconName: "document-open-recent-symbolic"
        property bool rowVisible: true
        property bool subMenuOpen: false
        signal rowEntered()
        signal rowExited()

        width: column.width
        height: rowVisible ? menuWin.rowHeight : 0
        visible: rowVisible
        opacity: rowVisible ? 1 : 0
        color: (subRowMouse.containsMouse || subMenuOpen) ? menuWin.dock.themeMenuHover : "transparent"
        radius: Math.round(8 * menuWin.dock.liveScaleFactor)

        Behavior on color { ColorAnimation { duration: 90 } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 8
            spacing: 9

            Kirigami.Icon {
                source: subRow.iconName
                implicitWidth: Math.round(16 * menuWin.dock.liveScaleFactor)
                implicitHeight: Math.round(16 * menuWin.dock.liveScaleFactor)
                isMask: true
                color: menuWin.dock.themeTextSecondary
                Layout.alignment: Qt.AlignVCenter
            }

            Text {
                Layout.fillWidth: true
                text: subRow.label
                color: menuWin.dock.themeTextPrimary
                font.pixelSize: 13 * menuWin.dock.liveScaleFactor
                elide: Text.ElideRight
                Layout.alignment: Qt.AlignVCenter
            }

            Kirigami.Icon {
                source: "go-next-context-symbolic"
                implicitWidth: Math.round(13 * menuWin.dock.liveScaleFactor)
                implicitHeight: Math.round(13 * menuWin.dock.liveScaleFactor)
                isMask: true
                color: menuWin.dock.themeTextSecondary
                Layout.alignment: Qt.AlignVCenter
            }
        }

        MouseArea {
            id: subRowMouse
            anchors.fill: parent
            enabled: subRow.rowVisible
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: subRow.rowEntered()
            onExited: subRow.rowExited()
        }
    }

    component ContextMenuSeparator: Item {
        property bool rowVisible: true
        width: column.width
        height: rowVisible ? Math.round(9 * menuWin.dock.liveScaleFactor) : 0
        visible: rowVisible
        opacity: rowVisible ? 1 : 0

        Rectangle {
            anchors.centerIn: parent
            width: parent.width - 14
            height: 1
            color: menuWin.separatorColor
        }
    }

    component ContextMenuRow: Rectangle {
        id: row
        required property string label
        property string iconName: ""
        property color iconColor: isDanger ? menuWin.dangerColor : menuWin.dock.themeTextSecondary
        property color labelColor: isDanger ? menuWin.dangerColor : menuWin.dock.themeTextPrimary
        property string badgeText: ""
        property bool isDanger: false
        property bool labelBold: false
        property bool rowVisible: true
        signal rowClicked()

        width: column.width
        height: rowVisible ? menuWin.rowHeight : 0
        visible: rowVisible
        opacity: rowVisible ? 1 : 0
        color: rowMouse.containsMouse
               ? (row.isDanger ? menuWin.dangerHoverBg : menuWin.dock.themeMenuHover)
               : "transparent"
        radius: Math.round(8 * menuWin.dock.liveScaleFactor)
        scale: rowMouse.pressed ? 0.985 : 1.0

        Behavior on color { ColorAnimation { duration: 90 } }
        Behavior on scale { NumberAnimation { duration: 80 } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 9

            Kirigami.Icon {
                visible: row.iconName.length > 0
                source: row.iconName
                implicitWidth: Math.round(16 * menuWin.dock.liveScaleFactor)
                implicitHeight: Math.round(16 * menuWin.dock.liveScaleFactor)
                isMask: true
                color: rowMouse.containsMouse && !row.isDanger ? menuWin.dock.themeTextPrimary : row.iconColor
                Layout.alignment: Qt.AlignVCenter
            }

            Text {
                id: rowLabel
                Layout.fillWidth: true
                text: row.label
                color: row.labelColor
                font.pixelSize: 13 * menuWin.dock.liveScaleFactor
                font.weight: row.labelBold ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
                Layout.alignment: Qt.AlignVCenter
            }

            Rectangle {
                visible: row.badgeText.length > 0
                radius: Math.round(5 * menuWin.dock.liveScaleFactor)
                color: menuWin.subtlePillBg
                implicitWidth: badgeTextItem.implicitWidth + 12
                implicitHeight: Math.round(19 * menuWin.dock.liveScaleFactor)
                Layout.alignment: Qt.AlignVCenter

                Text {
                    id: badgeTextItem
                    anchors.centerIn: parent
                    text: row.badgeText
                    color: menuWin.dock.themeTextSecondary
                    font.pixelSize: 10.5 * menuWin.dock.liveScaleFactor
                    font.weight: Font.Medium
                }
            }
        }

        MouseArea {
            id: rowMouse
            anchors.fill: parent
            enabled: row.rowVisible
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: row.rowClicked()
        }
    }
}
