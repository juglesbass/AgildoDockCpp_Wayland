pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami

// Popup compacto com os ícones extras da Bandeja do Sistema (SNI) no modo Barra de Tarefas (Windows 11).
Item {
    id: trayPopup

    required property var dock
    required property var host
    required property var backend

    readonly property int startIndex: 2
    readonly property real popupWidth: Math.max(trayPopup.host.sp(156), trayGrid.implicitWidth + trayPopup.host.sp(24))
    readonly property real popupHeight: Math.max(trayPopup.host.sp(72), mainCol.implicitHeight + trayPopup.host.sp(24))

    property bool _awaitingMenu: false
    property string hoveredTitle: ""

    ListModel {
        id: hiddenTrayModel
    }

    function syncHiddenTrayModel() {
        const raw = (trayPopup.backend && trayPopup.backend.trayItems) ? trayPopup.backend.trayItems : []
        const sliced = []
        for (let s = trayPopup.startIndex; s < raw.length; ++s) {
            if (raw[s] && raw[s].key) {
                sliced.push(raw[s])
            }
        }

        for (let i = hiddenTrayModel.count - 1; i >= 0; --i) {
            const curKey = hiddenTrayModel.get(i).key
            let stillThere = false
            for (let j = 0; j < sliced.length; ++j) {
                if (String(sliced[j].key) === curKey) {
                    stillThere = true
                    break
                }
            }
            if (!stillThere) {
                hiddenTrayModel.remove(i)
            }
        }

        for (let k = 0; k < sliced.length; ++k) {
            const r = sliced[k]
            const rKey = String(r.key)
            let foundIdx = -1
            for (let m = 0; m < hiddenTrayModel.count; ++m) {
                if (hiddenTrayModel.get(m).key === rKey) {
                    foundIdx = m
                    break
                }
            }
            const rTitle = String(r.title || "")
            const rIcon = String(r.iconName || "application-x-executable")
            const rHasPix = r.hasPixmap === true
            const rPixRev = Number(r.pixmapRev || 0)
            const rAtt = r.attention === true
            const rItemIsMenu = r.itemIsMenu === true
            if (foundIdx >= 0) {
                const row = hiddenTrayModel.get(foundIdx)
                if (row.title !== rTitle) hiddenTrayModel.setProperty(foundIdx, "title", rTitle)
                if (row.iconName !== rIcon) hiddenTrayModel.setProperty(foundIdx, "iconName", rIcon)
                if (row.hasPixmap !== rHasPix) hiddenTrayModel.setProperty(foundIdx, "hasPixmap", rHasPix)
                if (row.pixmapRev !== rPixRev) hiddenTrayModel.setProperty(foundIdx, "pixmapRev", rPixRev)
                if (row.attention !== rAtt) hiddenTrayModel.setProperty(foundIdx, "attention", rAtt)
                if (row.itemIsMenu !== rItemIsMenu) hiddenTrayModel.setProperty(foundIdx, "itemIsMenu", rItemIsMenu)
            } else {
                hiddenTrayModel.append({
                    key: rKey,
                    service: String(r.service || ""),
                    path: String(r.path || ""),
                    title: rTitle,
                    iconName: rIcon,
                    hasPixmap: rHasPix,
                    pixmapRev: rPixRev,
                    attention: rAtt,
                    itemIsMenu: rItemIsMenu
                })
            }
        }

        if (hiddenTrayModel.count === 0 && trayPopup.host && trayPopup.host.visible && trayPopup.host.activeView === "trayOverflow") {
            trayPopup.host.closeHost()
        }
    }

    function onReopened() {
        trayPopup._awaitingMenu = false
        trayPopup.hoveredTitle = ""
        trayPopup.syncHiddenTrayModel()
    }

    Component.onCompleted: trayPopup.syncHiddenTrayModel()

    Timer {
        id: menuTimeoutTimer
        interval: 2000
        repeat: false
        onTriggered: trayPopup._awaitingMenu = false
    }

    Connections {
        target: trayPopup.backend
        function onTrayItemsChanged() {
            trayPopup.syncHiddenTrayModel()
        }
        function onTrayMenuReady() {
            if (!trayPopup._awaitingMenu) {
                return
            }
            trayPopup._awaitingMenu = false
            menuTimeoutTimer.stop()
            trayPopup.host.openView("menu", {
                menuMode: "dbusmenu",
                marginLeft: 0,
                marginTop: trayPopup.host.anchorMarginTop + trayPopup.host.shadowPad,
                anchorRight: trayPopup.host.anchorToRight,
                anchorBottom: trayPopup.host.anchorToBottom,
                marginRight: trayPopup.host.anchorMarginRight + trayPopup.host.shadowPad,
                menuId: -2
            })
        }
    }

    ColumnLayout {
        id: mainCol
        anchors.centerIn: parent
        spacing: 8

        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: trayPopup.hoveredTitle.length > 0 ? trayPopup.hoveredTitle : qsTr("Ícones ocultos")
            color: trayPopup.hoveredTitle.length > 0 ? trayPopup.dock.themeTextPrimary : trayPopup.dock.themeTextSecondary
            font.pixelSize: trayPopup.host.sp(11)
            font.weight: Font.DemiBold
        }

        Grid {
            id: trayGrid
            Layout.alignment: Qt.AlignHCenter
            columns: Math.min(4, Math.max(1, hiddenTrayModel.count))
            spacing: trayPopup.host.sp(6)

            Repeater {
                model: hiddenTrayModel
                delegate: Rectangle {
                    id: tile
                    required property int index
                    required property string key
                    required property string service
                    required property string path
                    required property string title
                    required property string iconName
                    required property bool hasPixmap
                    required property int pixmapRev
                    required property bool attention
                    required property bool itemIsMenu

                    width: trayPopup.host.sp(36)
                    height: trayPopup.host.sp(36)
                    radius: trayPopup.host.sp(8)
                    color: tileMa.containsMouse ? trayPopup.host.tileHoverColor : trayPopup.host.tileBgColor
                    Behavior on color { ColorAnimation { duration: 90 } }

                    Item {
                        anchors.centerIn: parent
                        width: trayPopup.host.sp(20)
                        height: trayPopup.host.sp(20)

                        Image {
                            id: sniPix
                            anchors.fill: parent
                            visible: tile.hasPixmap && status === Image.Ready
                            source: tile.hasPixmap
                                    ? ("image://sniicon/" + encodeURIComponent(tile.key) + "?r=" + tile.pixmapRev)
                                    : ""
                            sourceSize: Qt.size(Math.round(trayPopup.host.sp(20) * Screen.devicePixelRatio),
                                                Math.round(trayPopup.host.sp(20) * Screen.devicePixelRatio))
                            fillMode: Image.PreserveAspectFit
                            asynchronous: false
                            smooth: true
                            cache: false
                        }

                        Kirigami.Icon {
                            anchors.fill: parent
                            visible: !(tile.hasPixmap && sniPix.status === Image.Ready)
                            source: tile.iconName || "application-x-executable"
                            smooth: true
                        }

                        Rectangle {
                            visible: tile.attention
                            anchors.right: parent.right
                            anchors.top: parent.top
                            width: 6
                            height: 6
                            radius: 3
                            color: trayPopup.host.dangerColor
                        }
                    }

                    MouseArea {
                        id: tileMa
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onWheel: (wheel) => {
                            const dy = wheel.angleDelta.y
                            const dx = wheel.angleDelta.x
                            if (dy !== 0) {
                                trayPopup.backend.scrollTrayItem(tile.service, tile.path, dy, "vertical")
                                wheel.accepted = true
                            } else if (dx !== 0) {
                                trayPopup.backend.scrollTrayItem(tile.service, tile.path, dx, "horizontal")
                                wheel.accepted = true
                            }
                        }
                        onContainsMouseChanged: {
                            if (containsMouse) {
                                trayPopup.hoveredTitle = tile.title
                            } else if (trayPopup.hoveredTitle === tile.title) {
                                trayPopup.hoveredTitle = ""
                            }
                        }
                        onClicked: (mouse) => {
                            const pt = tile.mapToItem(null, tile.width / 2, tile.height / 2)
                            const sc = trayPopup.dock ? trayPopup.dock.screen : null
                            const gx = Math.round((sc ? sc.virtualX : 0) + (trayPopup.host ? trayPopup.host.x : 0) + pt.x)
                            const gy = Math.round((sc ? sc.virtualY : 0) + (trayPopup.host ? trayPopup.host.y : 0) + pt.y)
                            if (mouse.button === Qt.RightButton) {
                                trayPopup._awaitingMenu = true
                                menuTimeoutTimer.restart()
                                trayPopup.backend.openTrayContextMenu(tile.service, tile.path, gx, gy)
                            } else if (mouse.button === Qt.MiddleButton) {
                                trayPopup.backend.secondaryActivateTrayItem(tile.service, tile.path, gx, gy)
                                trayPopup.host.closeHost()
                            } else if (tile.itemIsMenu) {
                                trayPopup._awaitingMenu = true
                                menuTimeoutTimer.restart()
                                trayPopup.backend.activateTrayItem(tile.service, tile.path, gx, gy)
                            } else {
                                trayPopup.backend.activateTrayItem(tile.service, tile.path, gx, gy)
                                trayPopup.host.closeHost()
                            }
                        }
                    }
                }
            }
        }
    }
}
