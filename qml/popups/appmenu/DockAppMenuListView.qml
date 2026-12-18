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
    reuseItems: true
    clip: true
    boundsBehavior: Flickable.DragAndOvershootBounds

    function cancelSmoothScroll() {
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

        readonly property bool isHidden: appMenuWin.isAppHiddenFields(model.name, model.cmd)
        readonly property bool isKeyboardSelected: appMenuWin.keyboardIndex === index
        readonly property bool rowHovered: listRowHover.hovered || listHideHover.hovered

        color: isKeyboardSelected
               ? Qt.rgba(dock.accentIdle.r, dock.accentIdle.g, dock.accentIdle.b, appMenuWin.isLightTheme ? 0.20 : 0.26)
               : (rowHovered ? appMenuWin.menuPillBg : "transparent")
        Behavior on color { ColorAnimation { duration: 110 } }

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
                    mipmap: true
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

            Rectangle {
                width: Math.round(20 * dock.liveScaleFactor)
                height: width
                radius: width / 2
                visible: listRow.rowHovered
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
                            appMenuWin.unhideApp({ name: model.name, cmd: model.cmd })
                        } else {
                            appMenuWin.hideApp({ name: model.name, cmd: model.cmd })
                        }
                    }
                }
            }
        }
    }
}
