import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Grade de 7 colunas com faixa de sugeridos e rolagem inercial macOS Tahoe.
GridView {
    id: macAppsGrid

    required property var appMenuWin
    required property var dock
    required property var filteredModel
    required property Item panelItem
    anchors.leftMargin: Math.round(12 * dock.liveScaleFactor)
    anchors.rightMargin: Math.round(14 * dock.liveScaleFactor)
    anchors.bottomMargin: Math.round(4 * dock.liveScaleFactor)
    visible: appMenuWin.viewMode === "grid"

    // Exatamente 7 colunas fixas como no macOS 26 Tahoe, respeitando liveAppMenuIconSize
    readonly property int dynamicCols: 7
    cellWidth: Math.floor(width / dynamicCols)
    readonly property int iconPx: Math.max(32, Math.min(Math.floor(cellWidth - Math.round(12 * dock.liveScaleFactor)), appMenuWin.requestedGridIconPx))
    cellHeight: iconPx + Math.round(32 * dock.liveScaleFactor)
    model: macAppsGrid.filteredModel

    // 1ª fila de 7 sugeridos + divisória fina dentro da rolagem (idêntico à foto do macOS Tahoe!)
    header: Item {
        width: macAppsGrid.width
        height: appMenuWin.showSuggestedHeaderRow
                ? (macAppsGrid.cellHeight + Math.round(10 * dock.liveScaleFactor))
                : 0
        visible: appMenuWin.showSuggestedHeaderRow

        Row {
            id: suggestedTopRow
            width: macAppsGrid.cellWidth * macAppsGrid.dynamicCols
            height: macAppsGrid.cellHeight

            Repeater {
                model: appMenuWin.suggestedApps.slice(0, macAppsGrid.dynamicCols)

                delegate: Item {
                    id: sugDelegate
                    required property var modelData
                    width: macAppsGrid.cellWidth
                    height: macAppsGrid.cellHeight

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 3
                        radius: Math.round(13 * dock.liveScaleFactor)
                        color: sugMa.containsMouse ? appMenuWin.menuPillBg : "transparent"
                        Behavior on color { ColorAnimation { duration: 110 } }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.topMargin: Math.round(4 * dock.liveScaleFactor)
                        anchors.bottomMargin: Math.round(4 * dock.liveScaleFactor)
                        anchors.leftMargin: Math.round(4 * dock.liveScaleFactor)
                        anchors.rightMargin: Math.round(4 * dock.liveScaleFactor)
                        spacing: Math.round(4 * dock.liveScaleFactor)

                        Kirigami.Icon {
                            source: sugDelegate.modelData.icon || "application-x-executable"
                            Layout.alignment: Qt.AlignHCenter
                            implicitWidth: macAppsGrid.iconPx
                            implicitHeight: macAppsGrid.iconPx
                            roundToIconSize: false
                            smooth: true
                            scale: sugMa.containsMouse ? 1.06 : 1.0
                            Behavior on scale {
                                NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                            }
                        }

                        Text {
                            text: String(sugDelegate.modelData.name || "")
                            color: appMenuWin.menuTextPrimary
                            font.pixelSize: Math.round(11 * dock.liveScaleFactor)
                            font.weight: Font.Medium
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            Layout.fillWidth: true
                        }
                    }

                    MouseArea {
                        id: sugMa
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: (mouse) => {
                            if (mouse.button === Qt.RightButton) {
                                var gp = mapToItem(macAppsGrid.panelItem, mouse.x, mouse.y)
                                appMenuWin.openAppContextMenu(gp.x, gp.y, {
                                    name: sugDelegate.modelData.name,
                                    icon: sugDelegate.modelData.icon,
                                    cmd: sugDelegate.modelData.cmd,
                                    comment: sugDelegate.modelData.comment || "",
                                    isHidden: false
                                })
                            } else {
                                taskBackend.launchApp(String(sugDelegate.modelData.cmd || ""))
                                appMenuWin.closeMenu()
                            }
                        }
                    }
                }
            }
        }

        // Linha divisória horizontal sutil logo abaixo dos 7 sugeridos (igual ao Tahoe)
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Math.round(6 * dock.liveScaleFactor)
            anchors.rightMargin: Math.round(6 * dock.liveScaleFactor)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Math.round(4 * dock.liveScaleFactor)
            height: 1
            color: appMenuWin.menuDivider
        }
    }

    // Física de rolagem inercial estilo trackpad macOS (60fps VSync, 0% CPU parada)
    cacheBuffer: Math.round(cellHeight * 1.5)
    reuseItems: true
    flickDeceleration: 1500
    maximumFlickVelocity: 16000
    boundsBehavior: Flickable.DragAndOvershootBounds
    boundsMovement: Flickable.FollowBoundsBehavior
    highlightMoveDuration: 0
    pixelAligned: false

    property real scrollVelocity: 0
    property double lastWheelTimeMs: 0
    property real wheelBoost: 1.0
    property bool wheelScrolling: false
    readonly property bool isScrolling: moving || flicking || Math.abs(scrollVelocity) > 6 || wheelScrolling

    Timer {
        id: wheelScrollCooldown
        interval: 120
        repeat: false
        onTriggered: macAppsGrid.wheelScrolling = false
    }

    FrameAnimation {
        id: macInertialScrollClock
        running: appMenuWin.visible && macAppsGrid.visible && Math.abs(macAppsGrid.scrollVelocity) > 6
        onTriggered: {
            var dt = Math.min(0.05, Math.max(0.001, frameTime))
            var minY = macAppsGrid.originY
            var lim = macAppsGrid.maxContentY()
            if (lim <= minY) {
                macAppsGrid.scrollVelocity = 0
                return
            }
            var nextY = macAppsGrid.contentY + macAppsGrid.scrollVelocity * dt
            if (nextY <= minY) {
                macAppsGrid.contentY = minY
                macAppsGrid.scrollVelocity = 0
                return
            }
            if (nextY >= lim) {
                macAppsGrid.contentY = lim
                macAppsGrid.scrollVelocity = 0
                return
            }
            macAppsGrid.contentY = nextY
            macAppsGrid.scrollVelocity *= Math.exp(-5.4 * dt)
            if (Math.abs(macAppsGrid.scrollVelocity) <= 6) {
                macAppsGrid.scrollVelocity = 0
            }
        }
    }

    function maxContentY() {
        return Math.max(originY, originY + contentHeight - height)
    }

    function cancelSmoothScroll() {
        scrollVelocity = 0
        wheelBoost = 1.0
        wheelScrolling = false
    }

    function applyTouchMomentum(stepPx, isDiscreteWheel) {
        var minY = originY
        var lim = maxContentY()
        if (lim <= minY || stepPx === 0) return
        var now = Date.now()
        var dtMs = now - lastWheelTimeMs
        lastWheelTimeMs = now

        if ((scrollVelocity > 0 && stepPx < 0) || (scrollVelocity < 0 && stepPx > 0)) {
            scrollVelocity = 0
            wheelBoost = 1.0
        }

        wheelScrolling = true
        wheelScrollCooldown.restart()

        if (isDiscreteWheel) {
            if (dtMs > 0 && dtMs < 140) {
                wheelBoost = Math.min(2.6, wheelBoost + 0.35)
            } else if (dtMs > 240) {
                wheelBoost = 1.0
            }
            var impulse = stepPx * 6.8 * wheelBoost
            scrollVelocity = Math.max(-5600, Math.min(5600, scrollVelocity * 0.55 + impulse))
        } else {
            var instantMove = stepPx * 0.65
            contentY = Math.max(minY, Math.min(lim, contentY + instantMove))
            var dtSec = Math.max(0.012, Math.min(0.12, dtMs > 0 ? (dtMs / 1000.0) : 0.032))
            var instVel = (stepPx * 1.45) / dtSec
            var clampedVel = Math.max(-4800, Math.min(4800, instVel))
            scrollVelocity = scrollVelocity * 0.45 + clampedVel * 0.55
        }
    }

    onDragStarted: cancelSmoothScroll()
    onContentHeightChanged: {
        var lim = maxContentY()
        if (contentY > lim) contentY = lim
    }

    WheelHandler {
        id: gridWheelHandler
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: function(evento) {
            if (macAppsGrid.maxContentY() <= macAppsGrid.originY) return
            var pixels = evento.pixelDelta.y !== 0 ? evento.pixelDelta.y : evento.pixelDelta.x
            if (pixels !== 0) {
                macAppsGrid.applyTouchMomentum(-pixels * 1.65, false)
                evento.accepted = true
                return
            }
            var graus = evento.angleDelta.y !== 0 ? evento.angleDelta.y : evento.angleDelta.x
            if (graus === 0) return
            var cliques = graus / 120.0
            if (Math.abs(graus) < 120) {
                macAppsGrid.applyTouchMomentum(-cliques * macAppsGrid.cellHeight * 2.15, false)
                evento.accepted = true
                return
            }
            macAppsGrid.applyTouchMomentum(-cliques * macAppsGrid.cellHeight, true)
            evento.accepted = true
        }
    }

    // Barra de rolagem fina translúcida estilo macOS Tahoe
    ScrollBar.vertical: ScrollBar {
        policy: ScrollBar.AsNeeded
        width: Math.round(6 * dock.liveScaleFactor)
        x: macAppsGrid.width + Math.round(3 * dock.liveScaleFactor)

        contentItem: Rectangle {
            implicitWidth: Math.round(6 * dock.liveScaleFactor)
            radius: width / 2
            color: appMenuWin.isLightTheme
                   ? Qt.rgba(0, 0, 0, parent.parent.active ? 0.45 : 0.28)
                   : Qt.rgba(1, 1, 1, parent.parent.active ? 0.65 : 0.46)
            Behavior on color { ColorAnimation { duration: 150 } }
        }
    }

    delegate: Item {
        id: appDelegate
        width: macAppsGrid.cellWidth
        height: macAppsGrid.cellHeight

        readonly property bool isHidden: appMenuWin.isAppHiddenFields(model.name, model.cmd)
        readonly property bool isKeyboardSelected: appMenuWin.keyboardIndex === index
        readonly property bool itemHovered: (hoverHandler.hovered || actionHover.hovered) && !macAppsGrid.isScrolling
        readonly property bool itemHighlighted: itemHovered || isKeyboardSelected

        Rectangle {
            id: delegateBg
            anchors.fill: parent
            anchors.margins: 3
            radius: Math.round(13 * dock.liveScaleFactor)
            color: appDelegate.isKeyboardSelected
                   ? Qt.rgba(dock.accentIdle.r, dock.accentIdle.g, dock.accentIdle.b, appMenuWin.isLightTheme ? 0.20 : 0.26)
                   : (appDelegate.itemHovered ? appMenuWin.menuPillBg : "transparent")
            border.color: appDelegate.isKeyboardSelected
                   ? dock.accentFocus
                   : "transparent"
            border.width: 1
            Behavior on color { ColorAnimation { duration: 110 } }
        }

        HoverHandler { id: hoverHandler }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor

            onClicked: function(mouse) {
                if (mouse.button === Qt.RightButton) {
                    var globalPos = mapToItem(macAppsGrid.panelItem, mouse.x, mouse.y)
                    appMenuWin.openAppContextMenu(globalPos.x, globalPos.y, {
                        name: model.name,
                        icon: model.icon,
                        cmd: model.cmd,
                        comment: model.comment || "",
                        isHidden: appDelegate.isHidden
                    })
                } else if (mouse.button === Qt.LeftButton) {
                    taskBackend.launchApp(model.cmd)
                    appMenuWin.closeMenu()
                }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.topMargin: Math.round(4 * dock.liveScaleFactor)
            anchors.bottomMargin: Math.round(4 * dock.liveScaleFactor)
            anchors.leftMargin: Math.round(4 * dock.liveScaleFactor)
            anchors.rightMargin: Math.round(4 * dock.liveScaleFactor)
            spacing: Math.round(4 * dock.liveScaleFactor)

            Item {
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: macAppsGrid.iconPx
                implicitHeight: macAppsGrid.iconPx

                Kirigami.Icon {
                    id: appIcon
                    source: model.icon
                    anchors.centerIn: parent
                    implicitWidth: macAppsGrid.iconPx
                    implicitHeight: macAppsGrid.iconPx
                    roundToIconSize: false
                    smooth: true
                    scale: appDelegate.itemHighlighted ? 1.06 : 1.0
                    Behavior on scale {
                        NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                    }
                }
            }

            Text {
                text: model.name
                color: appMenuWin.menuTextPrimary
                font.pixelSize: Math.round(11 * dock.liveScaleFactor)
                font.weight: Font.Medium
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                maximumLineCount: 1
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignHCenter
            }
        }

        // Botão rápido discreto de ocultar / restaurar ao passar o mouse
        Rectangle {
            width: Math.round(18 * dock.liveScaleFactor)
            height: width
            radius: width / 2
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: Math.round(4 * dock.liveScaleFactor)
            anchors.rightMargin: Math.round(4 * dock.liveScaleFactor)
            z: 20
            visible: appDelegate.itemHovered
            scale: actionHover.hovered ? 1.12 : 1.0

            color: appDelegate.isHidden
                   ? (actionHover.hovered ? Qt.rgba(0.2, 0.8, 0.4, 0.9) : Qt.rgba(0.2, 0.7, 0.4, 0.6))
                   : (actionHover.hovered ? Qt.rgba(0.9, 0.25, 0.25, 0.9) : Qt.rgba(1, 1, 1, 0.22))

            Behavior on scale { NumberAnimation { duration: 120 } }

            Kirigami.Icon {
                anchors.centerIn: parent
                implicitWidth: Math.round(10 * dock.liveScaleFactor)
                implicitHeight: implicitWidth
                source: appDelegate.isHidden ? "view-refresh" : "edit-delete"
                color: "#FFFFFF"
            }

            HoverHandler { id: actionHover }

            TapHandler {
                onTapped: {
                    if (appDelegate.isHidden) {
                        appMenuWin.unhideApp({ name: model.name, cmd: model.cmd })
                    } else {
                        appMenuWin.hideApp({ name: model.name, cmd: model.cmd })
                    }
                }
            }
        }
    }
}
