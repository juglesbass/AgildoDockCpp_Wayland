import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.pipewire as PipeWire

// Popup LayerShell de miniaturas ao vivo de janelas abertas (sob demanda via Loader + auto-unload).
// Os streams PipeWire (zkde_screencast_unstable_v1) existem SOMENTE enquanto este popup está visível.
Window {
    id: previewWin

    required property var dock

    property string appCmd: ""
    property string appName: ""
    property string appIcon: ""
    property var openWindows: []
    property Item _anchorItem: null
    readonly property bool popupHovered: rootHover.hovered

    readonly property bool isLightTheme: dock.liveThemeMode === 1
    readonly property bool isLiquidGlassStyle: dock.liveBg3dStyle !== 0 && dock.livePresetName === "Liquid Glass"

    readonly property color panelBgColor: {
        if (isLiquidGlassStyle) {
            return isLightTheme ? Qt.rgba(0.96, 0.97, 0.99, 0.68) : Qt.rgba(0.08, 0.09, 0.12, 0.60)
        }
        return dock.themeMenuBg
    }
    readonly property color panelBorderColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.19)
    readonly property color panelInnerRimColor: isLightTheme ? Qt.rgba(1, 1, 1, 0.45) : Qt.rgba(1, 1, 1, 0.08)
    readonly property color cardBgColor: isLightTheme ? Qt.rgba(1, 1, 1, 0.52) : Qt.rgba(0.05, 0.06, 0.09, 0.56)
    readonly property color cardBorderColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.12)

    readonly property real scf: dock.liveScaleFactor
    readonly property real cardW: Math.round(218 * scf)
    readonly property real cardH: Math.round(150 * scf)
    readonly property real cardSpacing: Math.round(8 * scf)
    readonly property real pad: Math.round(8 * scf)
    readonly property real shadowPad: Math.round(14 * scf)
    readonly property real floatGap: Math.round(10 * scf)

    readonly property int visibleCount: Math.max(1, Math.min(5, openWindows.length))
    readonly property real contentW: (visibleCount * cardW) + (Math.max(0, visibleCount - 1) * cardSpacing)
    readonly property real contentH: cardH

    width: Math.round(contentW + (pad * 2) + (shadowPad * 2))
    height: Math.round(contentH + (pad * 2) + (shadowPad * 2))
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
    color: "transparent"
    transientParent: null

    function applyPreviewBlur() {
        if (!visible || typeof taskBackend === "undefined" || !taskBackend) {
            return
        }
        if (previewPanel.width > 10 && previewPanel.height > 10) {
            taskBackend.enableWindowBlur(
                previewWin, true,
                Math.round(previewPanel.x),
                Math.round(previewPanel.y),
                Math.round(previewPanel.width),
                Math.round(previewPanel.height),
                Math.round(previewPanel.radius)
            )
        }
    }

    Timer {
        id: blurSettleTimer
        interval: 45
        repeat: false
        onTriggered: previewWin.applyPreviewBlur()
    }

    Component.onCompleted: {
        taskBackend.initLayerShellPopup(previewWin, "agildodock-preview")
    }

    Component.onDestruction: {
        if (typeof taskBackend !== "undefined" && taskBackend) {
            taskBackend.releaseAllWindowStreams()
        }
    }

    onVisibleChanged: {
        if (visible) {
            applyPreviewBlur()
            Qt.callLater(applyPreviewBlur)
            blurSettleTimer.restart()
        } else {
            blurSettleTimer.stop()
            if (typeof taskBackend !== "undefined" && taskBackend) {
                taskBackend.enableWindowBlur(previewWin, false)
            }
        }
    }

    function openForApp(anchorItem, cmd, name, icon) {
        if (!cmd || typeof taskBackend === "undefined" || !taskBackend) {
            closePreview()
            return
        }
        const wins = taskBackend.openWindowsForCommand(cmd) || []
        if (wins.length === 0) {
            closePreview()
            return
        }
        _anchorItem = anchorItem
        appCmd = cmd
        appName = name || ""
        appIcon = icon || "preferences-system-windows"
        openWindows = wins.slice(0, 5)
        repositionAboveIcon()
        if (!previewWin.visible) {
            previewWin.show()
        }
        Qt.callLater(function() {
            repositionAboveIcon()
            applyPreviewBlur()
        })
    }

    function refreshOpenWindows() {
        if (!visible || !appCmd) return
        const wins = taskBackend.openWindowsForCommand(appCmd) || []
        if (wins.length === 0) {
            closePreview()
            return
        }
        openWindows = wins.slice(0, 5)
        Qt.callLater(function() {
            repositionAboveIcon()
            applyPreviewBlur()
        })
    }

    function closePreview() {
        blurSettleTimer.stop()
        openWindows = []
        appCmd = ""
        _anchorItem = null
        previewWin.visible = false
        if (typeof taskBackend !== "undefined" && taskBackend) {
            taskBackend.releaseAllWindowStreams()
        }
    }

    function repositionAboveIcon() {
        var menuW = previewWin.width
        var menuH = previewWin.height
        var edge = dock.liveDockEdge
        var sc = previewWin.screen || dock.screen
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
        taskBackend.repositionLayerShellPopup(previewWin, edge, marginX, marginY)
        previewWin.x = clampedX
        previewWin.y = clampedY
    }

    Connections {
        target: taskBackend
        function onWindowsUpdated() {
            if (previewWin.visible) {
                previewWin.refreshOpenWindows()
            }
        }
    }

    Item {
        anchors.fill: parent

        HoverHandler {
            id: rootHover
            onHoveredChanged: {
                if (hovered) {
                    dock.cancelWindowPreviewHide()
                } else {
                    dock.scheduleWindowPreviewHide()
                }
            }
        }

        Rectangle {
            id: previewPanel
            x: previewWin.shadowPad
            y: previewWin.shadowPad
            width: Math.round(previewWin.contentW + (previewWin.pad * 2))
            height: Math.round(previewWin.contentH + (previewWin.pad * 2))
            radius: Math.round(15 * previewWin.scf)
            color: previewWin.panelBgColor
            border.color: previewWin.panelBorderColor
            border.width: 1
            clip: true

            scale: previewWin.visible ? 1.0 : 0.94
            opacity: previewWin.visible ? 1.0 : 0.0
            transformOrigin: Item.Bottom

            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

            // Realce vítreo superior
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: Math.max(18, Math.round(parent.height * 0.25))
                radius: parent.radius
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: previewWin.isLightTheme ? Qt.rgba(1, 1, 1, 0.26) : Qt.rgba(1, 1, 1, 0.08) }
                    GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                }
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Math.max(0, parent.radius - 1)
                color: "transparent"
                border.color: previewWin.panelInnerRimColor
                border.width: 1
            }

            Row {
                anchors.centerIn: parent
                spacing: previewWin.cardSpacing

                Repeater {
                    model: previewWin.openWindows

                    delegate: Rectangle {
                        id: winCard
                        required property var modelData
                        readonly property string winUuid: String(modelData.uuid || "")
                        readonly property bool winActive: modelData.isActive === true
                        readonly property bool winMinimized: modelData.isMinimized === true

                        property int pwNodeId: 0
                        property real pwObjectSerial: 0
                        property int cachedRev: 0
                        property bool snapshotSaved: false

                        width: previewWin.cardW
                        height: previewWin.cardH
                        radius: Math.round(10 * previewWin.scf)
                        color: previewWin.cardBgColor
                        border.color: cardMouse.containsMouse
                                      ? dock.accentFocus
                                      : (winActive ? dock.accentIdle : previewWin.cardBorderColor)
                        border.width: (cardMouse.containsMouse || winActive) ? 1.5 : 1
                        clip: true

                        Behavior on border.color { ColorAnimation { duration: 110 } }

                        Component.onCompleted: {
                            if (winUuid.length > 0 && typeof taskBackend !== "undefined" && taskBackend) {
                                cachedRev = taskBackend.thumbnailRevision(winUuid)
                                if (taskBackend.screencastAvailable) {
                                    const info = taskBackend.windowStreamInfo(winUuid)
                                    if (info && info.ready) {
                                        pwNodeId = Number(info.nodeId || 0)
                                        pwObjectSerial = Number(info.objectSerial || 0)
                                    }
                                    taskBackend.acquireWindowStream(winUuid)
                                }
                            }
                        }

                        Component.onDestruction: {
                            if (winUuid.length > 0 && typeof taskBackend !== "undefined" && taskBackend) {
                                taskBackend.releaseWindowStream(winUuid)
                            }
                        }

                        Connections {
                            target: taskBackend
                            function onWindowStreamReady(uuid, nodeId, objectSerial) {
                                if (uuid === winCard.winUuid) {
                                    winCard.pwNodeId = nodeId
                                    winCard.pwObjectSerial = objectSerial
                                }
                            }
                            function onWindowThumbnailCached(uuid, rev) {
                                if (uuid === winCard.winUuid) {
                                    winCard.cachedRev = rev
                                }
                            }
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: Math.round(6 * previewWin.scf)
                            spacing: Math.round(5 * previewWin.scf)

                            // Cabeçalho do card da janela
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 5

                                Kirigami.Icon {
                                    source: previewWin.appIcon
                                    implicitWidth: Math.round(14 * previewWin.scf)
                                    implicitHeight: Math.round(14 * previewWin.scf)
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: String(modelData.title || previewWin.appName)
                                    color: dock.themeTextPrimary
                                    font.pixelSize: 11 * previewWin.scf
                                    font.weight: winCard.winActive ? Font.DemiBold : Font.Medium
                                    elide: Text.ElideRight
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                Rectangle {
                                    id: closeWinBtn
                                    implicitWidth: Math.round(18 * previewWin.scf)
                                    implicitHeight: Math.round(18 * previewWin.scf)
                                    radius: width / 2
                                    color: closeMouse.containsMouse
                                           ? "#E53935"
                                           : (previewWin.isLightTheme ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(1, 1, 1, 0.11))
                                    Layout.alignment: Qt.AlignVCenter

                                    Behavior on color { ColorAnimation { duration: 100 } }

                                    Kirigami.Icon {
                                        anchors.centerIn: parent
                                        source: "window-close-symbolic"
                                        implicitWidth: Math.round(10 * previewWin.scf)
                                        implicitHeight: Math.round(10 * previewWin.scf)
                                        isMask: true
                                        color: closeMouse.containsMouse ? "#FFFFFF" : dock.themeTextSecondary
                                    }

                                    MouseArea {
                                        id: closeMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        z: 20
                                        onClicked: {
                                            if (winCard.winUuid.length > 0) {
                                                taskBackend.closeWindowById(winCard.winUuid)
                                            }
                                        }
                                    }
                                }
                            }

                            // Área da miniatura ao vivo (PipeWire GPU) + fallback cache/ícone
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: Math.round(7 * previewWin.scf)
                                color: previewWin.isLightTheme ? Qt.rgba(0, 0, 0, 0.06) : Qt.rgba(0.03, 0.04, 0.07, 0.82)
                                border.color: previewWin.isLightTheme ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(1, 1, 1, 0.09)
                                border.width: 1
                                clip: true

                                // Snapshot em cache exibido imediatamente enquanto o stream aquece ou quando minimizada
                                Image {
                                    id: cachedThumb
                                    anchors.fill: parent
                                    anchors.margins: 1
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    mipmap: true
                                    asynchronous: true
                                    cache: false
                                    source: winCard.cachedRev > 0
                                            ? ("image://windowthumb/" + winCard.winUuid + "?v=" + winCard.cachedRev)
                                            : ""
                                    visible: !livePwItem.visible && winCard.cachedRev > 0 && status === Image.Ready
                                }

                                // Stream PipeWire em tempo real acelerado por GPU (DMA-BUF)
                                PipeWire.PipeWireSourceItem {
                                    id: livePwItem
                                    anchors.fill: parent
                                    anchors.margins: 1
                                    allowDmaBuf: true
                                    objectSerial: winCard.pwObjectSerial > 0 ? winCard.pwObjectSerial : 0
                                    nodeId: (winCard.pwObjectSerial <= 0 && winCard.pwNodeId > 0) ? winCard.pwNodeId : 0
                                    visible: ready && (objectSerial > 0 || nodeId > 0)

                                    onReadyChanged: {
                                        if (ready && !winCard.snapshotSaved) {
                                            snapCacheTimer.restart()
                                        }
                                    }
                                }

                                // Captura 1 snapshot leve para cache (usado se o usuário minimizar a janela depois)
                                Timer {
                                    id: snapCacheTimer
                                    interval: 120
                                    repeat: false
                                    onTriggered: {
                                        if (winCard.snapshotSaved || !livePwItem.ready || !previewWin.visible) return
                                        winCard.snapshotSaved = true
                                        livePwItem.grabToImage(function(res) {
                                            if (res && res.image && winCard.winUuid.length > 0) {
                                                taskBackend.cacheWindowThumbnail(winCard.winUuid, res.image)
                                            }
                                        }, Qt.size(180, 120))
                                    }
                                }

                                // Fallback elegante caso não haja stream nem cache ainda
                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 6
                                    visible: !livePwItem.visible && !cachedThumb.visible

                                    Kirigami.Icon {
                                        Layout.alignment: Qt.AlignHCenter
                                        source: previewWin.appIcon
                                        implicitWidth: Math.round(32 * previewWin.scf)
                                        implicitHeight: Math.round(32 * previewWin.scf)
                                    }

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: winCard.winMinimized ? qsTr("Janela minimizada") : qsTr("Clique para focar")
                                        color: dock.themeTextSecondary
                                        font.pixelSize: 10 * previewWin.scf
                                    }
                                }

                                // Pill discreta quando a janela está minimizada
                                Rectangle {
                                    visible: winCard.winMinimized
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 5
                                    radius: height / 2
                                    color: Qt.rgba(0.06, 0.08, 0.12, 0.78)
                                    border.color: Qt.rgba(1, 1, 1, 0.22)
                                    border.width: 1
                                    implicitWidth: minPillTxt.implicitWidth + 12
                                    implicitHeight: Math.round(17 * previewWin.scf)

                                    Text {
                                        id: minPillTxt
                                        anchors.centerIn: parent
                                        text: qsTr("Minimizada")
                                        color: "#F3F4F6"
                                        font.pixelSize: 9.5 * previewWin.scf
                                        font.weight: Font.Medium
                                    }
                                }
                            }
                        }

                        MouseArea {
                            id: cardMouse
                            anchors.fill: parent
                            anchors.topMargin: Math.round(24 * previewWin.scf)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (winCard.winUuid.length > 0) {
                                    taskBackend.focusWindowById(winCard.winUuid)
                                }
                                previewWin.closePreview()
                            }
                        }
                    }
                }
            }
        }
    }
}
