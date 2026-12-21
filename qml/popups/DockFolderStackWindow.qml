import QtQuick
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
    property bool gridMode: Boolean(dock && dock.appSettings && dock.appSettings.folderStackGridMode === true)

    function toggleGridMode() {
        gridMode = !gridMode
        if (dock && dock.appSettings) {
            dock.appSettings.folderStackGridMode = gridMode
            if (typeof dock.appSettings.sync === "function") dock.appSettings.sync()
        }
        Qt.callLater(function() {
            repositionAboveIcon()
            applyStackBlur()
        })
    }

    function refreshFolderItems() {
        folderItems = taskBackend.listRecentFolderItems(folderCmd, 18)
    }

    property string inlineHintText: ""
    readonly property bool isLightTheme: dock.liveThemeMode === 1
    readonly property bool isLiquidGlassStyle: dock.liveBg3dStyle !== 0
        && dock.liveBg3dStyle !== 4 && dock.liveBg3dStyle !== 5
        && Boolean(DockTheme.presetMaterial(dock.livePresetName).glassLensEnabled === true)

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
    readonly property real gridCellW: Math.round(112 * dock.liveScaleFactor)
    readonly property real gridCellH: Math.round(98 * dock.liveScaleFactor)
    readonly property int gridRows: Math.max(1, Math.ceil(folderItems.length / 3))

    readonly property real contentW: Math.round((gridMode ? 344 : 318) * dock.liveScaleFactor)
    readonly property real listMaxH: Math.round(356 * dock.liveScaleFactor)
    readonly property real listActualH: folderItems.length > 0
                                        ? Math.min(listMaxH, gridMode ? (gridRows * gridCellH) : (folderItems.length * (rowH + 3)))
                                        : Math.round(76 * dock.liveScaleFactor)
    readonly property real contentH: Math.round(padH * 2 + (36 * dock.liveScaleFactor) + 12 + listActualH + 12 + (34 * dock.liveScaleFactor))

    readonly property bool fullScreenBackdrop: Boolean(typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland)
    property real panelPosX: shadowPad
    property real panelPosY: shadowPad

    width: fullScreenBackdrop
           ? ((stackWin.screen || dock.screen) ? (stackWin.screen || dock.screen).width : 1920)
           : Math.round(contentW + (padW * 2) + (shadowPad * 2))
    height: fullScreenBackdrop
            ? ((stackWin.screen || dock.screen) ? (stackWin.screen || dock.screen).height : 1080)
            : Math.round(contentH + (shadowPad * 2))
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
        folderItems = taskBackend.listRecentFolderItems(folderCmd, 18)
        gridMode = Boolean(dock && dock.appSettings && dock.appSettings.folderStackGridMode === true)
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
        inlineHintText = ""
        stackWin.visible = false
        stackWin.folderItems = []
    }

    function repositionAboveIcon() {
        var panelW = Math.round(stackWin.contentW + (stackWin.padW * 2))
        var panelH = stackWin.contentH
        var menuW = fullScreenBackdrop ? panelW : stackWin.width
        var menuH = fullScreenBackdrop ? panelH : stackWin.height
        var edge = dock.liveDockEdge
        var sc = stackWin.screen || dock.screen
        var screenVirtualX = sc ? sc.virtualX : 0
        var screenVirtualY = sc ? sc.virtualY : 0
        var screenWidth = sc ? sc.width : 1920
        var screenHeight = sc ? sc.height : 1080
        var topSafe = (dock.liveTopBarEnabled && edge !== 1) ? (dock.liveTopBarHeight + 8) : 6

        var dockGlobalX
        var dockGlobalY
        if (edge === 2) {
            dockGlobalX = screenVirtualX
            dockGlobalY = screenVirtualY + Math.max(0, Math.round((screenHeight - dock.height) * 0.5)) + Math.round(dock.liveDockOffsetY)
        } else if (edge === 3) {
            dockGlobalX = screenVirtualX + Math.max(0, screenWidth - dock.width)
            dockGlobalY = screenVirtualY + Math.max(0, Math.round((screenHeight - dock.height) * 0.5)) + Math.round(dock.liveDockOffsetY)
        } else if (edge === 1) {
            dockGlobalX = screenVirtualX + Math.max(0, Math.round((screenWidth - dock.width) * 0.5)) + Math.round(dock.liveDockOffsetX)
            dockGlobalY = screenVirtualY
        } else {
            dockGlobalX = screenVirtualX + Math.max(0, Math.round((screenWidth - dock.width) * 0.5)) + Math.round(dock.liveDockOffsetX)
            dockGlobalY = screenVirtualY + Math.max(0, screenHeight - dock.height)
        }

        var centerX = dockGlobalX + dock.width / 2
        var centerY = dockGlobalY + dock.height / 2
        if (_anchorItem) {
            var rel = _anchorItem.mapToItem(null, _anchorItem.width / 2, _anchorItem.height / 2)
            centerX = dockGlobalX + rel.x
            centerY = dockGlobalY + rel.y
        }

        var dockVisDepth = Math.round(dock.effectiveBarThickness + (dock.liveDockMargin * dock.liveScaleFactor))
        var targetX = Math.round(centerX - menuW / 2)
        var targetY = Math.round(screenVirtualY + screenHeight - dockVisDepth - menuH - floatGap)
        if (edge === 1) {
            targetY = Math.round(screenVirtualY + dockVisDepth + floatGap)
        } else if (edge === 2) {
            targetX = Math.round(screenVirtualX + dockVisDepth + floatGap)
            targetY = Math.round(centerY - menuH / 2)
        } else if (edge === 3) {
            targetX = Math.round(screenVirtualX + screenWidth - dockVisDepth - menuW - floatGap)
            targetY = Math.round(centerY - menuH / 2)
        }

        var clampedX = Math.max(screenVirtualX + 6, Math.min(targetX, screenVirtualX + screenWidth - menuW - 6))
        var clampedY = Math.max(screenVirtualY + topSafe, Math.min(targetY, screenVirtualY + screenHeight - menuH - 6))

        if (fullScreenBackdrop) {
            panelPosX = Math.round(clampedX - screenVirtualX)
            panelPosY = Math.round(clampedY - screenVirtualY)
            taskBackend.repositionLayerShellPopup(stackWin, 5, 0, 0)
            stackWin.x = Math.round(screenVirtualX)
            stackWin.y = Math.round(screenVirtualY)
        } else {
            panelPosX = stackWin.shadowPad
            panelPosY = stackWin.shadowPad
            var marginX = Math.round(clampedX - screenVirtualX)
            var marginY = Math.round(dockVisDepth + floatGap)
            if (edge === 2 || edge === 3) {
                marginY = Math.round(clampedY - screenVirtualY)
                marginX = Math.round(dockVisDepth + floatGap)
            }
            taskBackend.repositionLayerShellPopup(stackWin, edge, marginX, marginY)
            stackWin.x = clampedX
            stackWin.y = clampedY
        }
    }

    Item {
        anchors.fill: parent

        // No Hyprland, backdrop transparente em tela cheia fecha ao clicar fora (inclusive no wallpaper).
        MouseArea {
            anchors.fill: parent
            enabled: stackWin.fullScreenBackdrop && stackWin.visible
            visible: enabled
            acceptedButtons: Qt.AllButtons
            onPressed: stackWin.closeStack()
        }

        Rectangle {
            id: stackPanel
            x: stackWin.panelPosX
            y: stackWin.panelPosY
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

                    // Alternar Lista / Grade (estilo macOS Stacks)
                    Rectangle {
                        implicitWidth: Math.round(24 * dock.liveScaleFactor)
                        implicitHeight: Math.round(22 * dock.liveScaleFactor)
                        radius: Math.round(6 * dock.liveScaleFactor)
                        color: viewModeMa.containsMouse ? dock.themeMenuHover : stackWin.subtlePillBg
                        Layout.alignment: Qt.AlignVCenter

                        Kirigami.Icon {
                            anchors.centerIn: parent
                            source: stackWin.gridMode ? "view-list-details-symbolic" : "view-grid-symbolic"
                            implicitWidth: Math.round(13 * dock.liveScaleFactor)
                            implicitHeight: Math.round(13 * dock.liveScaleFactor)
                            isMask: true
                            color: dock.themeTextPrimary
                        }

                        MouseArea {
                            id: viewModeMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onContainsMouseChanged: stackWin.inlineHintText = containsMouse
                                ? (stackWin.gridMode ? qsTr("Alternar para Lista") : qsTr("Alternar para Grade"))
                                : ""
                            onClicked: stackWin.toggleGridMode()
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
                        visible: !stackWin.gridMode && stackWin.folderItems.length > 0
                        model: !stackWin.gridMode ? stackWin.folderItems : []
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
                            id: listRowDelegate
                            required property var modelData
                            readonly property bool rowHovered: itemMouse.containsMouse || copyActMa.containsMouse || openDirActMa.containsMouse || trashActMa.containsMouse
                            width: stackList.width
                            height: stackWin.rowH
                            radius: Math.round(9 * dock.liveScaleFactor)
                            color: rowHovered ? dock.themeMenuHover : "transparent"
                            scale: itemMouse.pressed ? 0.985 : 1.0

                            Behavior on color { ColorAnimation { duration: 90 } }
                            Behavior on scale { NumberAnimation { duration: 80 } }

                            MouseArea {
                                id: itemMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (listRowDelegate.modelData.url) {
                                        Qt.openUrlExternally(String(listRowDelegate.modelData.url))
                                    }
                                    stackWin.closeStack()
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 6
                                spacing: 8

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
                                        visible: listRowDelegate.modelData.isImage === true && thumbImg.status === Image.Ready

                                        Image {
                                            id: thumbImg
                                            anchors.fill: parent
                                            source: listRowDelegate.modelData.isImage === true ? listRowDelegate.modelData.url : ""
                                            sourceSize: Qt.size(64, 64)
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            cache: false
                                            smooth: true
                                        }
                                    }

                                    Kirigami.Icon {
                                        anchors.centerIn: parent
                                        visible: !(listRowDelegate.modelData.isImage === true && thumbImg.status === Image.Ready)
                                        source: listRowDelegate.modelData.iconName || "application-octet-stream"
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
                                        text: String(listRowDelegate.modelData.name || "")
                                        color: dock.themeTextPrimary
                                        font.pixelSize: 12.5 * dock.liveScaleFactor
                                        font.weight: Font.Medium
                                        elide: Text.ElideMiddle
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: String(listRowDelegate.modelData.sizeText || "") + (listRowDelegate.modelData.modifiedText ? (" · " + listRowDelegate.modelData.modifiedText) : "")
                                        color: dock.themeTextSecondary
                                        font.pixelSize: 10.5 * dock.liveScaleFactor
                                        elide: Text.ElideRight
                                    }
                                }

                                // Ações rápidas ao passar o mouse (Copiar caminho, Abrir pasta, Lixeira)
                                Row {
                                    visible: listRowDelegate.rowHovered
                                    spacing: 3
                                    Layout.alignment: Qt.AlignVCenter

                                    Rectangle {
                                        width: Math.round(22 * dock.liveScaleFactor)
                                        height: width
                                        radius: Math.round(6 * dock.liveScaleFactor)
                                        color: copyActMa.containsMouse ? stackWin.subtlePillBg : "transparent"
                                        Kirigami.Icon {
                                            anchors.centerIn: parent
                                            source: "edit-copy-symbolic"
                                            implicitWidth: Math.round(12 * dock.liveScaleFactor)
                                            implicitHeight: implicitWidth
                                            isMask: true
                                            color: dock.themeTextSecondary
                                        }
                                        MouseArea {
                                            id: copyActMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onContainsMouseChanged: stackWin.inlineHintText = containsMouse ? qsTr("Copiar caminho") : ""
                                            onClicked: (m) => {
                                                m.accepted = true
                                                taskBackend.copyTextToClipboard(String(listRowDelegate.modelData.path || listRowDelegate.modelData.url || ""))
                                                if (typeof topBarBackend !== "undefined" && topBarBackend) {
                                                    topBarBackend.triggerOsd("edit-copy-symbolic", qsTr("Caminho copiado"), 100, String(listRowDelegate.modelData.name || ""), false)
                                                }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        width: Math.round(22 * dock.liveScaleFactor)
                                        height: width
                                        radius: Math.round(6 * dock.liveScaleFactor)
                                        color: openDirActMa.containsMouse ? stackWin.subtlePillBg : "transparent"
                                        Kirigami.Icon {
                                            anchors.centerIn: parent
                                            source: "folder-open-symbolic"
                                            implicitWidth: Math.round(12 * dock.liveScaleFactor)
                                            implicitHeight: implicitWidth
                                            isMask: true
                                            color: dock.themeTextSecondary
                                        }
                                        MouseArea {
                                            id: openDirActMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onContainsMouseChanged: stackWin.inlineHintText = containsMouse ? qsTr("Mostrar na pasta") : ""
                                            onClicked: (m) => {
                                                m.accepted = true
                                                taskBackend.openContainingFolder(String(listRowDelegate.modelData.path || listRowDelegate.modelData.url || ""))
                                                stackWin.closeStack()
                                            }
                                        }
                                    }

                                    Rectangle {
                                        width: Math.round(22 * dock.liveScaleFactor)
                                        height: width
                                        radius: Math.round(6 * dock.liveScaleFactor)
                                        color: trashActMa.containsMouse ? Qt.rgba(0.95, 0.25, 0.25, 0.22) : "transparent"
                                        Kirigami.Icon {
                                            anchors.centerIn: parent
                                            source: "user-trash-symbolic"
                                            implicitWidth: Math.round(12 * dock.liveScaleFactor)
                                            implicitHeight: implicitWidth
                                            isMask: true
                                            color: trashActMa.containsMouse ? "#EF4444" : dock.themeTextSecondary
                                        }
                                        MouseArea {
                                            id: trashActMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onContainsMouseChanged: stackWin.inlineHintText = containsMouse ? qsTr("Mover para a Lixeira") : ""
                                            onClicked: (m) => {
                                                m.accepted = true
                                                const p = String(listRowDelegate.modelData.path || listRowDelegate.modelData.url || "")
                                                if (p.length > 0) {
                                                    taskBackend.moveToTrash([p])
                                                    stackRefreshTimer.restart()
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Modo Grade estilo macOS (3 colunas com miniaturas de imagens)
                    GridView {
                        id: stackGrid
                        anchors.fill: parent
                        visible: stackWin.gridMode && stackWin.folderItems.length > 0
                        model: stackWin.gridMode ? stackWin.folderItems : []
                        cellWidth: Math.floor(width / 3)
                        cellHeight: stackWin.gridCellH
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: function(evento) {
                                var lim = Math.max(0, stackGrid.contentHeight - stackGrid.height)
                                if (lim <= 0) return
                                var delta = evento.pixelDelta.y !== 0
                                            ? -evento.pixelDelta.y
                                            : -(evento.angleDelta.y / 120) * 72
                                if (delta === 0) return
                                stackGrid.contentY = Math.max(0, Math.min(lim, stackGrid.contentY + delta))
                                evento.accepted = true
                            }
                        }

                        delegate: Item {
                            id: gridCellDelegate
                            required property var modelData
                            width: stackGrid.cellWidth
                            height: stackGrid.cellHeight

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 3
                                radius: Math.round(10 * dock.liveScaleFactor)
                                color: (gridItemMa.containsMouse || gridTrashMa.containsMouse) ? dock.themeMenuHover : "transparent"
                                scale: gridItemMa.pressed ? 0.96 : 1.0
                                Behavior on color { ColorAnimation { duration: 90 } }
                                Behavior on scale { NumberAnimation { duration: 80 } }

                                MouseArea {
                                    id: gridItemMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: (m) => {
                                        if (m.button === Qt.RightButton) {
                                            taskBackend.openContainingFolder(String(gridCellDelegate.modelData.path || gridCellDelegate.modelData.url || ""))
                                            stackWin.closeStack()
                                            return
                                        }
                                        if (gridCellDelegate.modelData.url) {
                                            Qt.openUrlExternally(String(gridCellDelegate.modelData.url))
                                        }
                                        stackWin.closeStack()
                                    }
                                }

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 5
                                    spacing: 4

                                    Item {
                                        Layout.alignment: Qt.AlignHCenter
                                        implicitWidth: Math.round(54 * dock.liveScaleFactor)
                                        implicitHeight: Math.round(54 * dock.liveScaleFactor)

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: Math.round(8 * dock.liveScaleFactor)
                                            color: stackWin.subtlePillBg
                                            clip: true
                                            visible: gridCellDelegate.modelData.isImage === true && gridThumbImg.status === Image.Ready

                                            Image {
                                                id: gridThumbImg
                                                anchors.fill: parent
                                                source: gridCellDelegate.modelData.isImage === true ? gridCellDelegate.modelData.url : ""
                                                sourceSize: Qt.size(96, 96)
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                                cache: false
                                                smooth: true
                                            }
                                        }

                                        Kirigami.Icon {
                                            anchors.centerIn: parent
                                            visible: !(gridCellDelegate.modelData.isImage === true && gridThumbImg.status === Image.Ready)
                                            source: gridCellDelegate.modelData.iconName || "application-octet-stream"
                                            implicitWidth: Math.round(44 * dock.liveScaleFactor)
                                            implicitHeight: Math.round(44 * dock.liveScaleFactor)
                                            smooth: true
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: String(gridCellDelegate.modelData.name || "")
                                        color: dock.themeTextPrimary
                                        font.pixelSize: 10.5 * dock.liveScaleFactor
                                        font.weight: Font.Medium
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.WrapAnywhere
                                        elide: Text.ElideRight
                                        maximumLineCount: 2
                                    }
                                }

                                // Botão discreto de Lixeira no hover da célula
                                Rectangle {
                                    visible: gridItemMa.containsMouse || gridTrashMa.containsMouse
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.margins: 4
                                    width: Math.round(20 * dock.liveScaleFactor)
                                    height: width
                                    radius: width / 2
                                    color: gridTrashMa.containsMouse ? "#EF4444" : Qt.rgba(0, 0, 0, 0.52)

                                    Kirigami.Icon {
                                        anchors.centerIn: parent
                                        source: "user-trash-symbolic"
                                        implicitWidth: Math.round(11 * dock.liveScaleFactor)
                                        implicitHeight: implicitWidth
                                        isMask: true
                                        color: "#FFFFFF"
                                    }

                                    MouseArea {
                                        id: gridTrashMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: (m) => {
                                            m.accepted = true
                                            const p = String(gridCellDelegate.modelData.path || gridCellDelegate.modelData.url || "")
                                            if (p.length > 0) {
                                                taskBackend.moveToTrash([p])
                                                stackRefreshTimer.restart()
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Timer {
                        id: stackRefreshTimer
                        interval: 380
                        repeat: false
                        onTriggered: stackWin.refreshFolderItems()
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
                            text: stackWin.inlineHintText.length > 0 ? stackWin.inlineHintText : qsTr("Abrir pasta no Dolphin")
                            color: stackWin.inlineHintText.length > 0 ? dock.accentIdle : dock.themeTextPrimary
                            font.pixelSize: 12.5 * dock.liveScaleFactor
                            font.weight: Font.Medium
                            elide: Text.ElideRight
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
