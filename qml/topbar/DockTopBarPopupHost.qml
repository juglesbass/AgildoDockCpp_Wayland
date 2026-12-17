pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window

// Host único compartilhado para TODOS os popups interativos da Barra Superior
// (Menu da Distro / Global / App / Barra, Centro de Controle, Calendário, Notificações e Mídia).
//
// Arquitetura de 1 único contexto OpenGL/Mesa: alternar entre popups da barra reutiliza a mesma
// QQuickWindow e o mesmo QSGRenderThread; após 6s fechado, o Loader descarrega o host inteiro.
Window {
    id: hostWin

    required property var dock
    required property var topBar
    required property var backend
    required property var task

    property string activeView: "" // "menu" | "controlCenter" | "calendar" | "notifications" | "media" | "hardware" | "trayOverflow"
    property string menuMode: "system"
    property int openTopMenuId: -1

    property real anchorMarginLeft: 8
    property real anchorMarginTop: 30
    property bool anchorToRight: false
    property bool anchorToBottom: false
    property real anchorMarginRight: 8
    property real rawMarginLeft: 8
    property real rawMarginTop: 30
    property real rawMarginRight: 8

    // No Hyprland, usa overlay cobrindo a área abaixo da barra com backdrop transparente clicável:
    // clicar no papel de parede/janelas fecha o popup imediatamente, enquanto a barra superior segue
    // clicável para alternar entre Monitor de Hardware, Calendário, Centro de Controle, etc. em 1 clique.
    readonly property bool fullScreenBackdrop: Boolean(hostWin.task && hostWin.task.isHyprland)
    readonly property int backdropTopInset: {
        if (hostWin.anchorToBottom) return 0
        if (hostWin.topBar) {
            return Math.max(0, Math.round((hostWin.topBar.isFloating ? hostWin.topBar.floatingTopMargin : 0) + hostWin.topBar.effectiveBarHeight))
        }
        if (hostWin.dock && hostWin.dock.liveDockEdge === 1) {
            return Math.max(0, Math.round(hostWin.dock.effectiveBarThickness + (hostWin.dock.liveDockMargin * hostWin.dock.liveScaleFactor)))
        }
        return 0
    }
    readonly property int backdropBottomInset: (hostWin.anchorToBottom && hostWin.dock)
        ? Math.max(0, Math.round(hostWin.dock.effectiveBarThickness + (hostWin.dock.liveDockMargin * hostWin.dock.liveScaleFactor)))
        : 0

    readonly property bool customBarThemeActive: Boolean(hostWin.topBar && hostWin.topBar.customBarThemeActive)
    readonly property var activeBarTheme: customBarThemeActive ? hostWin.topBar.activeBarTheme : null
    readonly property bool isLightTheme: customBarThemeActive ? (activeBarTheme.light === true) : (hostWin.dock.liveThemeMode === 1)
    readonly property bool isLiquidGlassStyle: hostWin.dock.liveBg3dStyle !== 0
        && DockTheme.presetMaterial(hostWin.dock.livePresetName).glassLensEnabled === true

    readonly property color panelBgColor: {
        if (hostWin.customBarThemeActive && hostWin.activeBarTheme) {
            const c = Qt.color(hostWin.activeBarTheme.popupBg)
            return Qt.rgba(c.r, c.g, c.b, Number(hostWin.activeBarTheme.popupAlpha || 0.76))
        }
        if (hostWin.isLiquidGlassStyle) {
            return hostWin.isLightTheme ? Qt.rgba(0.95, 0.96, 0.99, 0.74) : Qt.rgba(0.08, 0.09, 0.13, 0.66)
        }
        return hostWin.dock.themeMenuBg
    }
    readonly property color tileBgColor: hostWin.isLightTheme ? Qt.rgba(0, 0, 0, 0.055) : Qt.rgba(1, 1, 1, 0.08)
    readonly property color tileHoverColor: hostWin.isLightTheme ? Qt.rgba(0, 0, 0, 0.095) : Qt.rgba(1, 1, 1, 0.13)
    readonly property color panelBorderColor: {
        if (hostWin.customBarThemeActive && hostWin.activeBarTheme) {
            const b = Qt.color(hostWin.activeBarTheme.borderColor)
            return Qt.rgba(b.r, b.g, b.b, Math.min(0.45, Math.max(0.16, Number(hostWin.activeBarTheme.borderAlpha || 0.22) * 0.85)))
        }
        return hostWin.isLightTheme ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.18)
    }
    readonly property color panelInnerRimColor: hostWin.isLightTheme ? Qt.rgba(1, 1, 1, 0.45) : Qt.rgba(1, 1, 1, 0.08)
    readonly property color trackBgColor: hostWin.isLightTheme ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.16)
    readonly property color separatorColor: hostWin.isLightTheme ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.11)
    readonly property color dangerColor: hostWin.isLightTheme ? "#DC2626" : "#FF6B6B"
    readonly property color dangerHoverBg: hostWin.isLightTheme ? Qt.rgba(0.86, 0.15, 0.15, 0.12) : Qt.rgba(1.0, 0.36, 0.36, 0.18)

    readonly property real popupScale: {
        var barS = (hostWin.topBar && hostWin.topBar.barScale) ? hostWin.topBar.barScale : 1.0
        return Math.max(1.18, Math.min(1.55, barS * 1.15))
    }
    function sp(px) { return Math.round(px * popupScale) }

    readonly property int maxAllowedW: Math.max(240, ((hostWin.screen || hostWin.dock.screen) ? (hostWin.screen || hostWin.dock.screen).width : 1920) - 24)
    readonly property int maxAllowedH: Math.max(160, ((hostWin.screen || hostWin.dock.screen) ? (hostWin.screen || hostWin.dock.screen).height : 1080) - hostWin.backdropTopInset - hostWin.backdropBottomInset - 24)

    readonly property real shadowPad: 10
    readonly property real panelRadius: hostWin.sp(hostWin.activeView === "menu" ? 13 : 18)
    readonly property var currentView: viewLoader.item
    readonly property real panelW: Math.min(hostWin.maxAllowedW, (hostWin.currentView && hostWin.currentView.popupWidth > 0)
        ? Math.round(hostWin.currentView.popupWidth)
        : hostWin.sp(336))
    readonly property real panelH: Math.min(hostWin.maxAllowedH, (hostWin.currentView && hostWin.currentView.popupHeight > 0)
        ? Math.max(48, Math.round(hostWin.currentView.popupHeight))
        : hostWin.sp(160))

    width: hostWin.fullScreenBackdrop
           ? ((hostWin.screen || hostWin.dock.screen) ? (hostWin.screen || hostWin.dock.screen).width : 1920)
           : Math.round(hostWin.panelW + hostWin.shadowPad * 2)
    height: hostWin.fullScreenBackdrop
            ? Math.max(100, ((hostWin.screen || hostWin.dock.screen) ? (hostWin.screen || hostWin.dock.screen).height : 1080) - hostWin.backdropTopInset - hostWin.backdropBottomInset)
            : Math.round(hostWin.panelH + hostWin.shadowPad * 2)
    minimumWidth: hostWin.fullScreenBackdrop ? 0 : width
    minimumHeight: hostWin.fullScreenBackdrop ? 0 : height
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
    color: "transparent"
    transientParent: null

    function applyHostBlur() {
        if (!hostWin.visible || !hostWin.backend) {
            return
        }
        if (hostPanel.width > 10 && hostPanel.height > 10) {
            hostWin.backend.setTopBarBlur(
                hostWin, true,
                Math.round(hostPanel.x), Math.round(hostPanel.y),
                Math.round(hostPanel.width), Math.round(hostPanel.height),
                Math.round(hostPanel.radius)
            )
        }
    }

    function syncPositionNow() {
        if (!hostWin.backend) {
            return
        }
        if (hostWin.fullScreenBackdrop) {
            hostWin.backend.positionTopBarPopupOverlay(hostWin, hostWin.backdropTopInset, hostWin.backdropBottomInset)
            return
        }
        const targetW = Math.max(60, Math.round(hostWin.panelW + hostWin.shadowPad * 2))
        const targetH = Math.max(60, Math.round(hostWin.panelH + hostWin.shadowPad * 2))
        hostWin.backend.positionTopBarPopup(
            hostWin,
            hostWin.anchorMarginLeft,
            hostWin.anchorMarginTop,
            hostWin.anchorToRight,
            hostWin.anchorMarginRight,
            targetW,
            targetH,
            hostWin.anchorToBottom
        )
    }

    function showAndPosition() {
        if (hostWin.activeView === "") {
            return
        }
        hostWin.syncPositionNow()
        graceTimer.restart()
        focusDismissTimer.stop()
        if (!hostWin.visible) {
            hostWin.show()
        }
        hostWin.requestActivate()
        hostWin.applyHostBlur()
        Qt.callLater(hostWin.applyHostBlur)
        blurSettleTimer.restart()
    }

    function openView(viewName, opts) {
        const o = opts || ({})
        const prevView = hostWin.activeView
        if (prevView === "menu" && viewName !== "menu" && hostWin.backend) {
            hostWin.backend.closeActivePopupMenu()
        }

        hostWin.activeView = viewName
        if (viewName === "menu") {
            hostWin.menuMode = String(o.menuMode || "system")
            hostWin.openTopMenuId = (o.menuId !== undefined) ? Number(o.menuId) : -1
        } else {
            hostWin.openTopMenuId = -1
        }

        hostWin.rawMarginLeft = Math.max(0, Math.round(o.marginLeft || 0))
        hostWin.rawMarginTop = Math.max(0, Math.round(o.marginTop || 30))
        hostWin.rawMarginRight = Math.max(0, Math.round(o.marginRight || 0))
        hostWin.anchorMarginLeft = Math.max(0, Math.round((o.marginLeft || 0) - hostWin.shadowPad))
        hostWin.anchorMarginTop = Math.max(0, Math.round((o.marginTop || 30) - hostWin.shadowPad))
        hostWin.anchorToRight = o.anchorRight === true
        hostWin.anchorToBottom = o.anchorBottom === true
        hostWin.anchorMarginRight = Math.max(0, Math.round((o.marginRight || 0) - hostWin.shadowPad))

        const targetComp = hostWin.componentForView(viewName)
        if (viewLoader.sourceComponent !== targetComp) {
            viewLoader.sourceComponent = targetComp
        } else if (hostWin.currentView && typeof hostWin.currentView.onReopened === "function") {
            hostWin.currentView.onReopened(o)
        }

        Qt.callLater(hostWin.showAndPosition)
    }

    function closeHost() {
        focusDismissTimer.stop()
        blurSettleTimer.stop()
        if (hostWin.activeView === "menu" && hostWin.backend) {
            hostWin.backend.closeActivePopupMenu()
        }
        hostWin.openTopMenuId = -1
        hostWin.visible = false
    }

    function componentForView(name) {
        if (name === "menu") return menuViewComp
        if (name === "controlCenter") return controlCenterViewComp
        if (name === "calendar") return calendarViewComp
        if (name === "notifications") return notificationsViewComp
        if (name === "media") return mediaViewComp
        if (name === "hardware") return hardwareViewComp
        if (name === "trayOverflow") return trayOverflowViewComp
        return null
    }

    Timer {
        id: blurSettleTimer
        interval: 45
        repeat: false
        onTriggered: hostWin.applyHostBlur()
    }

    Timer {
        id: graceTimer
        interval: 180
        repeat: false
    }

    Timer {
        id: focusDismissTimer
        interval: 80
        repeat: false
        onTriggered: {
            if (hostWin.visible && !hostWin.active) {
                hostWin.closeHost()
            }
        }
    }

    Component.onCompleted: {
        if (hostWin.backend) {
            hostWin.backend.initTopBarPopup(hostWin, "agildodock-topbar-popup")
        }
    }

    onPanelWChanged: {
        if (hostWin.visible) {
            hostWin.syncPositionNow()
            hostWin.applyHostBlur()
            blurSettleTimer.restart()
        }
    }

    onPanelHChanged: {
        if (hostWin.visible) {
            hostWin.syncPositionNow()
            hostWin.applyHostBlur()
            blurSettleTimer.restart()
        }
    }

    onActiveChanged: {
        if (!hostWin.active && hostWin.visible && !graceTimer.running) {
            focusDismissTimer.restart()
        } else if (hostWin.active) {
            focusDismissTimer.stop()
        }
    }

    onActiveViewChanged: {
        if (hostWin.backend) {
            hostWin.backend.setControlCenterOpen(hostWin.visible && hostWin.activeView === "controlCenter")
        }
    }

    onVisibleChanged: {
        if (hostWin.backend) {
            hostWin.backend.setControlCenterOpen(hostWin.visible && hostWin.activeView === "controlCenter")
        }
        if (hostWin.visible) {
            graceTimer.restart()
            hostWin.applyHostBlur()
            Qt.callLater(hostWin.applyHostBlur)
            blurSettleTimer.restart()
        } else {
            blurSettleTimer.stop()
            focusDismissTimer.stop()
            if (hostWin.backend) {
                hostWin.backend.setTopBarBlur(hostWin, false)
            }
        }
    }

    Shortcut {
        sequences: [StandardKey.Cancel]
        onActivated: hostWin.closeHost()
    }

    Item {
        id: backdropRoot
        anchors.fill: parent

        // Backdrop transparente clicável (Hyprland): fecha o popup ao clicar na área de trabalho ou fora do painel.
        MouseArea {
            anchors.fill: parent
            z: 0
            visible: hostWin.fullScreenBackdrop
            enabled: hostWin.fullScreenBackdrop && hostWin.visible
            acceptedButtons: Qt.AllButtons
            onPressed: hostWin.closeHost()
        }

        Rectangle {
            id: hostPanel
            z: 1
            x: {
                if (!hostWin.fullScreenBackdrop) {
                    return hostWin.shadowPad
                }
                const targetX = hostWin.anchorToRight
                    ? Math.round(backdropRoot.width - hostWin.panelW - hostWin.rawMarginRight)
                    : Math.round(hostWin.rawMarginLeft)
                return Math.max(4, Math.min(Math.max(4, backdropRoot.width - hostWin.panelW - 4), targetX))
            }
            y: {
                if (!hostWin.fullScreenBackdrop) {
                    return hostWin.shadowPad
                }
                if (hostWin.anchorToBottom) {
                    const bottomGap = Math.max(4, Math.round(hostWin.rawMarginTop - hostWin.backdropBottomInset))
                    return Math.max(4, Math.round(backdropRoot.height - hostWin.panelH - bottomGap))
                }
                return Math.max(2, Math.round(hostWin.rawMarginTop - hostWin.backdropTopInset))
            }
            width: hostWin.panelW
            height: hostWin.panelH
            radius: hostWin.panelRadius
            color: hostWin.panelBgColor
            border.color: hostWin.panelBorderColor
            border.width: 1
            clip: true

            // Absorve cliques em áreas vazias dentro do painel para não fechá-lo pelo backdrop.
            MouseArea {
                anchors.fill: parent
                z: -1
                visible: hostWin.fullScreenBackdrop
                enabled: hostWin.fullScreenBackdrop
                acceptedButtons: Qt.AllButtons
                onPressed: (mouse) => { mouse.accepted = true }
            }

            scale: hostWin.visible ? 1.0 : 0.95
            opacity: hostWin.visible ? 1.0 : 0.0
            transformOrigin: hostWin.anchorToBottom
                             ? (hostWin.anchorToRight ? Item.BottomRight : Item.BottomLeft)
                             : (hostWin.anchorToRight ? Item.TopRight : Item.TopLeft)

            Behavior on scale { NumberAnimation { duration: 145; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 105; easing.type: Easing.OutCubic } }

            // Reflexo especular vítreo superior (Liquid Glass)
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: Math.max(18, Math.round(parent.height * 0.20))
                radius: parent.radius
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: hostWin.isLightTheme ? Qt.rgba(1, 1, 1, 0.25) : Qt.rgba(1, 1, 1, 0.08) }
                    GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                }
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Math.max(0, parent.radius - 1)
                color: "transparent"
                border.color: hostWin.panelInnerRimColor
                border.width: 1
            }

            Loader {
                id: viewLoader
                anchors.fill: parent
                onLoaded: {
                    if (hostWin.visible) {
                        hostWin.syncPositionNow()
                        hostWin.applyHostBlur()
                        blurSettleTimer.restart()
                    }
                }
            }
        }
    }

    Component {
        id: menuViewComp
        DockTopBarMenuPopup {
            dock: hostWin.dock
            host: hostWin
            backend: hostWin.backend
            task: hostWin.task
        }
    }

    Component {
        id: controlCenterViewComp
        DockTopBarControlCenter {
            dock: hostWin.dock
            host: hostWin
            backend: hostWin.backend
        }
    }

    Component {
        id: calendarViewComp
        DockTopBarCalendarPopup {
            dock: hostWin.dock
            host: hostWin
            backend: hostWin.backend
        }
    }

    Component {
        id: notificationsViewComp
        DockTopBarNotificationsPopup {
            dock: hostWin.dock
            host: hostWin
            backend: hostWin.backend
        }
    }

    Component {
        id: mediaViewComp
        DockTopBarMediaPopup {
            dock: hostWin.dock
            host: hostWin
            backend: hostWin.backend
        }
    }

    Component {
        id: hardwareViewComp
        DockTopBarHardwarePopup {
            dock: hostWin.dock
            host: hostWin
            backend: hostWin.backend
        }
    }

    Component {
        id: trayOverflowViewComp
        DockTopBarTrayPopup {
            dock: hostWin.dock
            host: hostWin
            backend: hostWin.backend
        }
    }
}
