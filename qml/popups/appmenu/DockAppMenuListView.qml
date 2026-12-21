import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Visualização em lista de aplicativos do lançador.
ListView {
    id: tahoeAppsList

    required property var appMenuWin
    required property var dock
    required property var filteredModel
    required property Item panelItem
    anchors.leftMargin: Math.round(14 * dock.liveScaleFactor)
    anchors.rightMargin: Math.round(16 * dock.liveScaleFactor)
    anchors.bottomMargin: Math.round(6 * dock.liveScaleFactor)
    visible: appMenuWin.viewMode === "list"
    readonly property real iconDpr: Math.round(Math.max(1.0, (appMenuWin && appMenuWin.screen) ? appMenuWin.screen.devicePixelRatio : 1.0) * 100) / 100
    model: tahoeAppsList.filteredModel
    spacing: Math.round(2 * dock.liveScaleFactor)
    cacheBuffer: Math.max(height * 2, Math.round(900 * dock.liveScaleFactor))
    reuseItems: true
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    maximumFlickVelocity: 6000
    flickDeceleration: 2400

    Timer {
        id: listWheelCooldown
        interval: 90
        repeat: false
    }
    onContentYChanged: {
        if (visible && appMenuWin.visible) {
            listWheelCooldown.restart()
        }
    }

    readonly property bool isScrolling: moving || flicking || listWheelCooldown.running

    Kirigami.WheelHandler {
        id: listWheelHandler
        target: tahoeAppsList
        verticalStepSize: Math.max(88, Math.round(128 * dock.liveScaleFactor))
        filterMouseEvents: true
        keyNavigationEnabled: false
        scrollFlickableTarget: true
        blockTargetWheel: true
    }

    function cancelSmoothScroll() {
        listWheelCooldown.stop()
        returnToBounds()
    }

    ScrollBar.vertical: ScrollBar {
        policy: ScrollBar.AsNeeded
        width: Math.round(6 * dock.liveScaleFactor)
        contentItem: Rectangle {
            implicitWidth: Math.round(6 * dock.liveScaleFactor)
            radius: width / 2
            color: appMenuWin.isLightTheme
                   ? Qt.rgba(0, 0, 0, parent.parent.active ? 0.45 : 0.28)
                   : Qt.rgba(1, 1, 1, parent.parent.active ? 0.65 : 0.46)
        }
    }

    delegate: Rectangle {
        id: listRow
        readonly property int listIconPx: Math.max(24, Math.min(54, Math.round(dock.liveAppMenuIconSize * 0.42 * dock.liveScaleFactor)))
        width: tahoeAppsList.width - Math.round(8 * dock.liveScaleFactor)
        height: listIconPx + Math.round(14 * dock.liveScaleFactor)
        radius: Math.round(11 * dock.liveScaleFactor)

        readonly property string itemName: String(model.name || "")
        readonly property string itemCmd: String(model.cmd || "")
        readonly property bool isHidden: appMenuWin.isAppHiddenFields(itemName, itemCmd)
        readonly property bool isKeyboardSelected: appMenuWin.keyboardIndex === index
        readonly property bool rowHovered: listRowHover.hovered && !tahoeAppsList.isScrolling

        color: isKeyboardSelected
               ? Qt.rgba(dock.accentIdle.r, dock.accentIdle.g, dock.accentIdle.b, appMenuWin.isLightTheme ? 0.20 : 0.26)
               : (rowHovered ? appMenuWin.menuPillBg : "transparent")
        Behavior on color { enabled: !tahoeAppsList.isScrolling; ColorAnimation { duration: 110 } }

        HoverHandler { id: listRowHover }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: (mouse) => {
                if (mouse.button === Qt.RightButton) {
                    var gp = mapToItem(tahoeAppsList.panelItem, mouse.x, mouse.y)
                    appMenuWin.openAppContextMenu(gp.x, gp.y, {
                        name: model.name,
                        icon: model.icon,
                        cmd: model.cmd,
                        comment: model.comment || "",
                        isHidden: listRow.isHidden
                    })
                } else {
                    appMenuWin._suggestedDirty = true
                    taskBackend.launchApp(model.cmd)
                    appMenuWin.closeMenu()
                }
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10 * dock.liveScaleFactor
            anchors.rightMargin: 10 * dock.liveScaleFactor
            spacing: 11 * dock.liveScaleFactor

            Item {
                implicitWidth: listRow.listIconPx
                implicitHeight: listRow.listIconPx

                Image {
                    readonly property string rawIcon: String(model.icon || "application-x-executable")
                    readonly property int reqPx: Math.max(32, Math.min(256, Math.ceil(listRow.listIconPx * tahoeAppsList.iconDpr)))
                    source: "image://dockicon/" + encodeURIComponent(rawIcon)
                            + "?v=" + taskBackend.iconThemeRevision
                            + "&dpr=" + tahoeAppsList.iconDpr
                    anchors.centerIn: parent
                    width: listRow.listIconPx
                    height: listRow.listIconPx
                    sourceSize: Qt.size(reqPx, reqPx)
                    fillMode: Image.PreserveAspectFit
                    mipmap: false
                    smooth: true
                    antialiasing: true
                    cache: true
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                Text {
                    text: model.name
                    color: appMenuWin.menuTextPrimary
                    font.pixelSize: 13 * dock.liveScaleFactor
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                Text {
                    text: model.comment || ""
                    visible: text.length > 0
                    color: appMenuWin.menuTextSecondary
                    font.pixelSize: 10.5 * dock.liveScaleFactor
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            Loader {
                active: listRow.rowHovered
                Layout.preferredWidth: Math.round(20 * dock.liveScaleFactor)
                Layout.preferredHeight: Layout.preferredWidth

                sourceComponent: Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: listRow.isHidden
                           ? (listHideHover.hovered ? Qt.rgba(0.2, 0.8, 0.4, 0.85) : Qt.rgba(0.2, 0.7, 0.4, 0.55))
                           : (listHideHover.hovered ? Qt.rgba(0.9, 0.25, 0.25, 0.85) : appMenuWin.menuPillBg)

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        implicitWidth: Math.round(11 * dock.liveScaleFactor)
                        implicitHeight: implicitWidth
                        source: listRow.isHidden ? "view-refresh" : "edit-delete"
                        color: "#FFFFFF"
                    }

                    HoverHandler { id: listHideHover }
                    TapHandler {
                        onTapped: {
                            if (listRow.isHidden) {
                                appMenuWin.unhideApp({ name: listRow.itemName, cmd: listRow.itemCmd })
                            } else {
                                appMenuWin.hideApp({ name: listRow.itemName, cmd: listRow.itemCmd })
                            }
                        }
                    }
                }
            }
        }
    }
}
