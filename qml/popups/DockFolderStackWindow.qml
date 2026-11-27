import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami

// Stacks estilo macOS para a pasta Downloads (carregado sob demanda via Loader + auto-unload).
Window {
    id: stackWin

    required property var dock

    property string folderTitle: qsTr("Downloads")
    property string folderCmd: "dolphin ~/Downloads"
    property string folderIcon: "folder-downloads"
    property var folderItems: []
    property Item _anchorItem: null

    readonly property bool isLightTheme: dock.liveThemeMode === 1
    readonly property bool isLiquidGlassStyle: dock.liveBg3dStyle !== 0 && dock.livePresetName === "Liquid Glass"

    readonly property color panelBgColor: {
        if (isLiquidGlassStyle) {
            return isLightTheme ? Qt.rgba(0.96, 0.97, 0.99, 0.64) : Qt.rgba(0.08, 0.09, 0.12, 0.56)
        }
        return dock.themeMenuBg
    }
    readonly property color panelBorderColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.13) : Qt.rgba(1, 1, 1, 0.18)
    readonly property color panelInnerRimColor: isLightTheme ? Qt.rgba(1, 1, 1, 0.45) : Qt.rgba(1, 1, 1, 0.07)
    readonly property color separatorColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.11)
    readonly property color subtlePillBg: isLightTheme ? Qt.rgba(0, 0, 0, 0.06) : Qt.rgba(1, 1, 1, 0.09)

    readonly property real padW: Math.round(8 * dock.liveScaleFactor)
    readonly property real padH: Math.round(8 * dock.liveScaleFactor)
    readonly property real shadowPad: Math.round(14 * dock.liveScaleFactor)
    readonly property real floatGap: Math.round(10 * dock.liveScaleFactor)
    readonly property real rowH: Math.round(44 * dock.liveScaleFactor)

    readonly property real contentW: Math.round(310 * dock.liveScaleFactor)
    readonly property real listMaxH: Math.round(350 * dock.liveScaleFactor)
    readonly property real listActualH: folderItems.length > 0
                                        ? Math.min(listMaxH, folderItems.length * (rowH + 3))
                                        : Math.round(76 * dock.liveScaleFactor)
    readonly property real contentH: Math.round(padH * 2 + (36 * dock.liveScaleFactor) + 12 + listActualH + 12 + (34 * dock.liveScaleFactor))

    width: Math.round(contentW + (padW * 2) + (shadowPad * 2))
    height: Math.round(contentH + (shadowPad * 2))
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
    color: "transparent"
    transientParent: null

    function applyStackBlur() {
        if (!visible || typeof taskBackend === "undefined" || !taskBackend) {
            return
        }
        if (stackPanel.width > 10 && stackPanel.height > 10) {
            taskBackend.enableWindowBlur(
                stackWin, true,
                Math.round(stackPanel.x),
                Math.round(stackPanel.y),
                Math.round(stackPanel.width),
                Math.round(stackPanel.height),
                Math.round(stackPanel.radius)
            )
        }
    }

    Timer {
        id: stackBlurSettleTimer
        interval: 45
        repeat: false
        onTriggered: stackWin.applyStackBlur()
    }

    Timer {
        id: stackOpenGraceTimer
        interval: 220
        repeat: false
    }

    Timer {
        id: stackFocusDismissTimer
        interval: 60
        repeat: false
        onTriggered: {
            if (stackWin.visible && !stackWin.active && !stackWin.dock.active) {
                stackWin.closeStack()
            }
        }
    }

    Component.onCompleted: {
        taskBackend.initLayerShellPopup(stackWin, "agildodock-stack")
    }

    onActiveChanged: {
        if (!active && visible && !stackOpenGraceTimer.running) {
            stackFocusDismissTimer.restart()
        } else if (active) {
            stackFocusDismissTimer.stop()
        }
    }

    onVisibleChanged: {
        if (visible) {
            stackOpenGraceTimer.restart()
            applyStackBlur()
            Qt.callLater(applyStackBlur)
            stackBlurSettleTimer.restart()
        } else {
            stackBlurSettleTimer.stop()
            stackFocusDismissTimer.stop()
            if (typeof taskBackend !== "undefined" && taskBackend) {
                taskBackend.enableWindowBlur(stackWin, false)
            }
        }
    }

    Shortcut {
        sequences: [StandardKey.Cancel]
        onActivated: stackWin.closeStack()
    }

    function openForIcon(anchorItem, title, cmd, iconName) {
        _anchorItem = anchorItem
        folderTitle = (title && title.length > 0) ? title : qsTr("Downloads")
        folderCmd = (cmd && cmd.length > 0) ? cmd : "dolphin ~/Downloads"
        folderIcon = (iconName && iconName.length > 0) ? iconName : "folder-downloads"
        folderItems = taskBackend.listRecentFolderItems(folderCmd, 15)
        repositionAboveIcon()
        stackWin.show()
        stackWin.requestActivate()
        Qt.callLater(function() {
            repositionAboveIcon()
            applyStackBlur()
        })
    }

    function closeStack() {
        stackFocusDismissTimer.stop()
        stackBlurSettleTimer.stop()
        stackWin.visible = false
        stackWin.folderItems = []
    }

    function repositionAboveIcon() {
        var menuW = stackWin.width
        var menuH = stackWin.height
        var edge = dock.liveDockEdge
        var sc = stackWin.screen || dock.screen
        var screenVirtualX = sc ? sc.virtualX : 0
        var screenVirtualY = sc ? sc.virtualY : 0
        var screenWidth = sc ? sc.width : 1920
        var screenHeight = sc ? sc.height : 1080

        var dockGlobalX = (dock.x > 0) ? dock.x : (screenVirtualX + Math.max(0, (screenWidth - dock.width) / 2))
        var dockGlobalY = (dock.y > 0) ? dock.y : (screenVirtualY + Math.max(0, screenHeight - dock.height))

        var centerX = dockGlobalX + dock.width / 2
        var centerY = dockGlobalY + dock.height / 2
        if (_anchorItem) {
            var rel = _anchorItem.mapToItem(null, _anchorItem.width / 2, _anchorItem.height / 2)
            centerX = dockGlobalX + rel.x
            centerY = dockGlobalY + rel.y
        }

        var targetX = Math.round(centerX - menuW / 2)
        var targetY = Math.round(dockGlobalY - menuH - floatGap)
        if (edge === 1) {
            targetY = Math.round(screenVirtualY + dock.height + floatGap)
        } else if (edge === 2) {
            targetX = Math.round(screenVirtualX + dock.width + floatGap)
            targetY = Math.round(centerY - menuH / 2)
        } else if (edge === 3) {
            targetX = Math.round(screenVirtualX + screenWidth - dock.width - menuW - floatGap)
            targetY = Math.round(centerY - menuH / 2)
        }

        var clampedX = Math.max(screenVirtualX + 6, Math.min(targetX, screenVirtualX + screenWidth - menuW - 6))
        var clampedY = Math.max(screenVirtualY + 6, Math.min(targetY, screenVirtualY + screenHeight - menuH - 6))

        var marginX = Math.round(clampedX - screenVirtualX)
        var marginY = Math.round((dock.dockBarHeightPx * dock.liveScaleFactor) + floatGap)
        if (edge === 2 || edge === 3) {
            marginY = Math.round(clampedY - screenVirtualY)
            marginX = Math.round((dock.dockBarHeightPx * dock.liveScaleFactor) + floatGap)
        }
        taskBackend.repositionLayerShellPopup(stackWin, edge, marginX, marginY)
        stackWin.x = clampedX
        stackWin.y = clampedY
    }

    Item {
        anchors.fill: parent

        Rectangle {
            id: stackPanel
            x: stackWin.shadowPad
            y: stackWin.shadowPad
            width: Math.round(stackWin.contentW + (stackWin.padW * 2))
            height: stackWin.contentH
            radius: Math.round(16 * dock.liveScaleFactor)
            color: stackWin.panelBgColor
            border.color: stackWin.panelBorderColor
            border.width: 1
            clip: true

            scale: stackWin.visible ? 1.0 : 0.94
            opacity: stackWin.visible ? 1.0 : 0.0
            transformOrigin: Item.Bottom

            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

            // Realce vítreo superior
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: Math.max(20, Math.round(parent.height * 0.22))
                radius: parent.radius
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: stackWin.isLightTheme ? Qt.rgba(1, 1, 1, 0.25) : Qt.rgba(1, 1, 1, 0.075) }
                    GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                }
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Math.max(0, parent.radius - 1)
                color: "transparent"
                border.color: stackWin.panelInnerRimColor
                border.width: 1
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: stackWin.padW
                anchors.rightMargin: stackWin.padW
                anchors.topMargin: stackWin.padH
                anchors.bottomMargin: stackWin.padH
                spacing: 6

                // Cabeçalho da Pilha
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.round(32 * dock.liveScaleFactor)
                    Layout.leftMargin: 6
                    Layout.rightMargin: 6
                    spacing: 8

                    Kirigami.Icon {
                        source: stackWin.folderIcon
                        implicitWidth: Math.round(20 * dock.liveScaleFactor)
                        implicitHeight: Math.round(20 * dock.liveScaleFactor)
                        Layout.alignment: Qt.AlignVCenter
                    }

                    Text {
                        text: stackWin.folderTitle
                        color: dock.themeTextPrimary
                        font.pixelSize: 14 * dock.liveScaleFactor
                        font.weight: Font.DemiBold
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        Layout.alignment: Qt.AlignVCenter
                    }

                    Rectangle {
                        radius: height / 2
                        color: stackWin.subtlePillBg
                        implicitWidth: countTxt.implicitWidth + 14
                        implicitHeight: Math.round(20 * dock.liveScaleFactor)
                        Layout.alignment: Qt.AlignVCenter

                        Text {
                            id: countTxt
                            anchors.centerIn: parent
                            text: qsTr("%1 recentes").arg(stackWin.folderItems.length)
                            color: dock.themeTextSecondary
                            font.pixelSize: 10.5 * dock.liveScaleFactor
                            font.weight: Font.Medium
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 6
                    Layout.rightMargin: 6
                    height: 1
                    color: stackWin.separatorColor
                }

                // Lista rolável de arquivos recentes
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: stackWin.listActualH
                    clip: true

                    Text {
                        anchors.centerIn: parent
                        visible: stackWin.folderItems.length === 0
                        text: qsTr("Pasta vazia")
                        color: dock.themeTextSecondary
                        font.pixelSize: 13 * dock.liveScaleFactor
                    }

                    ListView {
                        id: stackList
                        anchors.fill: parent
                        visible: stackWin.folderItems.length > 0
                        model: stackWin.folderItems
                        spacing: 3
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: function(evento) {
                                var lim = Math.max(0, stackList.contentHeight - stackList.height)
                                if (lim <= 0) return
                                var delta = evento.pixelDelta.y !== 0
                                            ? -evento.pixelDelta.y
                                            : -(evento.angleDelta.y / 120) * 64
                                if (delta === 0) return
                                stackList.contentY = Math.max(0, Math.min(lim, stackList.contentY + delta))
                                evento.accepted = true
                            }
                        }

                        delegate: Rectangle {
                            required property var modelData
                            width: stackList.width
                            height: stackWin.rowH
                            radius: Math.round(9 * dock.liveScaleFactor)
                            color: itemMouse.containsMouse ? dock.themeMenuHover : "transparent"
                            scale: itemMouse.pressed ? 0.985 : 1.0

                            Behavior on color { ColorAnimation { duration: 90 } }
                            Behavior on scale { NumberAnimation { duration: 80 } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 10

                                // Miniatura leve (64x64 máx) para imagens ou ícone MIME nativo
                                Item {
                                    implicitWidth: Math.round(30 * dock.liveScaleFactor)
                                    implicitHeight: Math.round(30 * dock.liveScaleFactor)
                                    Layout.alignment: Qt.AlignVCenter

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: Math.round(6 * dock.liveScaleFactor)
                                        color: stackWin.subtlePillBg
                                        clip: true
                                        visible: modelData.isImage === true && thumbImg.status === Image.Ready

                                        Image {
                                            id: thumbImg
                                            anchors.fill: parent
                                            source: modelData.isImage === true ? modelData.url : ""
                                            sourceSize: Qt.size(64, 64)
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            cache: false
                                            smooth: true
                                        }
                                    }

                                    Kirigami.Icon {
                                        anchors.centerIn: parent
                                        visible: !(modelData.isImage === true && thumbImg.status === Image.Ready)
                                        source: modelData.iconName || "application-octet-stream"
                                        implicitWidth: Math.round(26 * dock.liveScaleFactor)
                                        implicitHeight: Math.round(26 * dock.liveScaleFactor)
                                        smooth: true
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Layout.alignment: Qt.AlignVCenter

                                    Text {
                                        Layout.fillWidth: true
                                        text: String(modelData.name || "")
                                        color: dock.themeTextPrimary
                                        font.pixelSize: 12.5 * dock.liveScaleFactor
                                        font.weight: Font.Medium
                                        elide: Text.ElideMiddle
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: String(modelData.sizeText || "") + (modelData.modifiedText ? (" · " + modelData.modifiedText) : "")
                                        color: dock.themeTextSecondary
                                        font.pixelSize: 10.5 * dock.liveScaleFactor
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            MouseArea {
                                id: itemMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (modelData.url) {
                                        Qt.openUrlExternally(String(modelData.url))
                                    }
                                    stackWin.closeStack()
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.leftMargin: 6
                    Layout.rightMargin: 6
                    height: 1
                    color: stackWin.separatorColor
                }

                // Rodapé: abrir pasta completa no Dolphin
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.round(32 * dock.liveScaleFactor)
                    radius: Math.round(8 * dock.liveScaleFactor)
                    color: openFolderMouse.containsMouse ? dock.themeMenuHover : "transparent"

                    Behavior on color { ColorAnimation { duration: 90 } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        Kirigami.Icon {
                            source: "folder-open-recent-symbolic"
                            implicitWidth: Math.round(16 * dock.liveScaleFactor)
                            implicitHeight: Math.round(16 * dock.liveScaleFactor)
                            isMask: true
                            color: dock.accentIdle
                            Layout.alignment: Qt.AlignVCenter
                        }

                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Abrir pasta no Dolphin")
                            color: dock.themeTextPrimary
                            font.pixelSize: 12.5 * dock.liveScaleFactor
                            font.weight: Font.Medium
                            Layout.alignment: Qt.AlignVCenter
                        }

                        Kirigami.Icon {
                            source: "go-next-context-symbolic"
                            implicitWidth: Math.round(13 * dock.liveScaleFactor)
                            implicitHeight: Math.round(13 * dock.liveScaleFactor)
                            isMask: true
                            color: dock.themeTextSecondary
                            Layout.alignment: Qt.AlignVCenter
                        }
                    }

                    MouseArea {
                        id: openFolderMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            taskBackend.launchApp(stackWin.folderCmd)
                            stackWin.closeStack()
                        }
                    }
                }
            }
        }
    }
}
