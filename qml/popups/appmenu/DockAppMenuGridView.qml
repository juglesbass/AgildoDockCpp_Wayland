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
    readonly property real iconDpr: Math.round(Math.max(1.0, (appMenuWin && appMenuWin.screen) ? appMenuWin.screen.devicePixelRatio : 1.0) * 100) / 100
    readonly property int iconReqPx: Math.max(32, Math.min(256, Math.ceil(iconPx * iconDpr)))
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

                        Item {
                            Layout.alignment: Qt.AlignHCenter
                            implicitWidth: macAppsGrid.iconPx
                            implicitHeight: macAppsGrid.iconPx

                            Image {
                                readonly property string rawIcon: String(sugDelegate.modelData.icon || "application-x-executable")
                                source: "image://dockicon/" + encodeURIComponent(rawIcon)
                                        + "?v=" + taskBackend.iconThemeRevision
                                        + "&dpr=" + macAppsGrid.iconDpr
                                anchors.centerIn: parent
                                width: macAppsGrid.iconPx
                                height: macAppsGrid.iconPx
                                sourceSize: Qt.size(macAppsGrid.iconReqPx, macAppsGrid.iconReqPx)
                                fillMode: Image.PreserveAspectFit
                                mipmap: false
                                smooth: true
                                antialiasing: true
                                cache: true
                                scale: sugMa.containsMouse ? 1.06 : 1.0
                                Behavior on scale {
                                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                                }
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
                                appMenuWin._suggestedDirty = true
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

    // Rolagem nativa em C++ via Kirigami.WheelHandler + cacheBuffer amplo (0% CPU parado)
    cacheBuffer: Math.max(height * 2, Math.round(cellHeight * 8))
    reuseItems: true
    boundsBehavior: Flickable.StopAtBounds
    maximumFlickVelocity: 6000
    flickDeceleration: 2400
    highlightMoveDuration: 0

    Timer {
        id: wheelScrollCooldown
        interval: 90
        repeat: false
    }
    onContentYChanged: {
        if (visible && appMenuWin.visible) {
            wheelScrollCooldown.restart()
        }
    }

    readonly property bool isScrolling: moving || flicking || wheelScrollCooldown.running

    Kirigami.WheelHandler {
        id: gridWheelHandler
        target: macAppsGrid
        verticalStepSize: Math.max(84, Math.round(macAppsGrid.cellHeight * 1.15))
        filterMouseEvents: true
        keyNavigationEnabled: false
        scrollFlickableTarget: true
        blockTargetWheel: true
    }

    function cancelSmoothScroll() {
        wheelScrollCooldown.stop()
        returnToBounds()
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

        readonly property string itemName: String(model.name || "")
        readonly property string itemCmd: String(model.cmd || "")
        readonly property bool isHidden: appMenuWin.isAppHiddenFields(itemName, itemCmd)
        readonly property bool isKeyboardSelected: appMenuWin.keyboardIndex === index
        readonly property bool itemHovered: hoverHandler.hovered && !macAppsGrid.isScrolling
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
            Behavior on color { enabled: !macAppsGrid.isScrolling; ColorAnimation { duration: 110 } }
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
                    appMenuWin._suggestedDirty = true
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

                Image {
                    id: appIcon
                    readonly property string rawIcon: String(model.icon || "application-x-executable")
                    source: "image://dockicon/" + encodeURIComponent(rawIcon)
                            + "?v=" + taskBackend.iconThemeRevision
                            + "&dpr=" + macAppsGrid.iconDpr
                    anchors.centerIn: parent
                    width: macAppsGrid.iconPx
                    height: macAppsGrid.iconPx
                    sourceSize: Qt.size(macAppsGrid.iconReqPx, macAppsGrid.iconReqPx)
                    fillMode: Image.PreserveAspectFit
                    mipmap: false
                    smooth: true
                    antialiasing: true
                    cache: true
                    scale: appDelegate.itemHighlighted ? 1.06 : 1.0
                    Behavior on scale {
                        enabled: !macAppsGrid.isScrolling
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

        // Botão rápido discreto de ocultar / restaurar carregado sob demanda apenas no hover
        Loader {
            active: appDelegate.itemHovered
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: Math.round(4 * dock.liveScaleFactor)
            anchors.rightMargin: Math.round(4 * dock.liveScaleFactor)
            z: 20

            sourceComponent: Rectangle {
                width: Math.round(18 * dock.liveScaleFactor)
                height: width
                radius: width / 2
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
                            appMenuWin.unhideApp({ name: appDelegate.itemName, cmd: appDelegate.itemCmd })
                        } else {
                            appMenuWin.hideApp({ name: appDelegate.itemName, cmd: appDelegate.itemCmd })
                        }
                    }
                }
            }
        }
    }
}
