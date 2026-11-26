import QtQuick
import QtQuick.Controls
import org.kde.kirigami as Kirigami
import org.kde.pipewire as PipeWire

// Miniatura de janela minimizada estilo macOS (card vítreo + snapshot leve + badge do ícone do app).
Item {
    id: minRoot

    required property var dock
    required property int index
    required property var model

    property int itemIndex: index
    property int localThumbRev: model.thumbRev || 0
    property bool captureArmed: true

    readonly property bool isValid: Boolean(model && model.uuid && String(model.uuid).length > 0)
    readonly property bool hasThumb: localThumbRev > 0
    readonly property bool isLightTheme: dock.liveThemeMode === 1

    // Posição lógica sincronizada com a física da onda da dock (esquerda ou direita).
    property real myLogicalX: {
        if (dock.liveMinimizedWindowsPosition === 1) {
            return itemIndex * dock.baseStride
        }
        return dock.leftMinOffsetPx
            + ((dock.launcherModel.count + dock.appModel.count + dock.dynamicModel.count) * dock.baseStride)
            + ((dock.div1Count + dock.rightMinDivCount) * dock.dividerWidth)
            + (itemIndex * dock.baseStride)
    }
    property real myLogicalCenter: myLogicalX + (dock.baseItemWidth / 2)

    property real targetIconSize: {
        var minSize = dock.baseMinSize
        var maxSize = Math.max(dock.liveMinIconSize, dock.liveMaxIconSize) * dock.liveScaleFactor
        var effAmp = Math.max(0.0, Math.min(1.0, dock.waveAmplitude * dock.liveWaveIntensity))
        if (effAmp === 0.0 || maxSize <= minSize) {
            return minSize
        }
        var dist = Math.abs(dock.logicalMouseX - myLogicalCenter)
        var wRadius = dock.baseStride * dock.dockWaveRadiusStrideFactor
        if (dist >= wRadius) {
            return minSize
        }
        var curveT = Math.max(0, Math.min(1, dist / wRadius))
        var falloff = (dock.liveWaveInertia === 0) ? 2.0 : Math.max(0.2, dock.liveWaveFalloff)
        var factor = Math.pow(Math.cos(curveT * (Math.PI / 2)), falloff)
        return minSize + ((maxSize - minSize) * factor * effAmp)
    }

    width: isValid ? (dock.dockLayoutVertical ? Math.round(dock.dockBarHeightPx * dock.liveScaleFactor) : (targetIconSize + Math.round(15 * dock.liveScaleFactor))) : 0
    height: isValid ? (dock.dockLayoutVertical ? (targetIconSize + Math.round(15 * dock.liveScaleFactor)) : Math.round(dock.dockBarHeightPx * dock.liveScaleFactor)) : 0
    implicitWidth: width
    implicitHeight: height
    visible: isValid

    function syncGeometryToCompositor() {
        if (!isValid || dock.waveBlurAnimating || typeof taskBackend === "undefined" || !taskBackend) {
            return
        }
        var pt = cardFrame.mapToItem(null, 0, 0)
        taskBackend.reportWindowGeometryById(
            String(model.uuid),
            Math.round(pt.x),
            Math.round(pt.y),
            Math.max(16, Math.round(cardFrame.width * cardFrame.scale)),
            Math.max(16, Math.round(cardFrame.height * cardFrame.scale))
        )
    }

    Component.onCompleted: {
        if (isValid && typeof taskBackend !== "undefined" && taskBackend) {
            const rev = taskBackend.thumbnailRevision(String(model.uuid))
            if (rev > 0) {
                localThumbRev = rev
                captureArmed = false
            }
        }
        Qt.callLater(syncGeometryToCompositor)
        entryAnim.start()
    }

    Connections {
        target: taskBackend
        function onWindowThumbnailCached(uuid, revision) {
            if (isValid && uuid === String(model.uuid)) {
                minRoot.localThumbRev = revision
                minRoot.captureArmed = false
            }
        }
    }

    Connections {
        target: dock
        function onWaveBlurAnimatingChanged() {
            if (!dock.waveBlurAnimating) {
                Qt.callLater(minRoot.syncGeometryToCompositor)
            }
        }
    }

    onXChanged: {
        if (!dock.waveBlurAnimating) geomSyncTimer.restart()
    }
    onYChanged: {
        if (!dock.waveBlurAnimating) geomSyncTimer.restart()
    }

    Timer {
        id: geomSyncTimer
        interval: 120
        repeat: false
        onTriggered: minRoot.syncGeometryToCompositor()
    }

    // Timeout rígido: fecha e descarrega a captura one-shot caso o compositor não envie frame em 900ms.
    Timer {
        id: captureTimeoutTimer
        interval: 900
        running: minRoot.captureArmed && !minRoot.hasThumb && taskBackend.screencastAvailable
        repeat: false
        onTriggered: minRoot.captureArmed = false
    }

    // Captura ONE-SHOT ultraleve: abre 1 stream PipeWire só se não existir snapshot em cache,
    // grava 1 frame (~180x120) na RAM e fecha o stream + descarrega este Loader imediatamente.
    Loader {
        id: oneShotCaptureLoader
        active: minRoot.isValid && minRoot.captureArmed && !minRoot.hasThumb && taskBackend.screencastAvailable
        width: 180
        height: 120
        opacity: 0.001
        z: -5
        sourceComponent: Item {
            id: grabHost
            width: 180
            height: 120
            property int pwNodeId: 0
            property real pwObjectSerial: 0
            property bool grabbed: false
            readonly property string targetUuid: String(minRoot.model.uuid)

            Component.onCompleted: {
                const info = taskBackend.windowStreamInfo(targetUuid)
                if (info && info.ready) {
                    pwNodeId = Number(info.nodeId || 0)
                    pwObjectSerial = Number(info.objectSerial || 0)
                }
                taskBackend.acquireWindowStream(targetUuid)
            }
            Component.onDestruction: {
                taskBackend.releaseWindowStream(targetUuid)
            }

            Connections {
                target: taskBackend
                function onWindowStreamReady(uuid, nodeId, objectSerial) {
                    if (uuid === grabHost.targetUuid) {
                        grabHost.pwNodeId = nodeId
                        grabHost.pwObjectSerial = objectSerial
                    }
                }
                function onWindowStreamClosed(uuid) {
                    if (uuid === grabHost.targetUuid && !grabHost.grabbed) {
                        minRoot.captureArmed = false
                    }
                }
            }

            PipeWire.PipeWireSourceItem {
                id: grabPw
                anchors.fill: parent
                allowDmaBuf: true
                objectSerial: grabHost.pwObjectSerial > 0 ? grabHost.pwObjectSerial : 0
                nodeId: (grabHost.pwObjectSerial <= 0 && grabHost.pwNodeId > 0) ? grabHost.pwNodeId : 0

                onReadyChanged: {
                    if (ready && !grabHost.grabbed) {
                        grabDelayTimer.restart()
                    }
                }
            }

            Timer {
                id: grabDelayTimer
                interval: 45
                repeat: false
                onTriggered: {
                    if (grabHost.grabbed || !grabPw.ready) return
                    grabHost.grabbed = true
                    grabPw.grabToImage(function(res) {
                        if (res && res.image) {
                            taskBackend.cacheWindowThumbnail(grabHost.targetUuid, res.image)
                        }
                        minRoot.captureArmed = false
                    }, Qt.size(180, 120))
                }
            }
        }
    }

    Item {
        id: visualItem
        anchors.fill: parent
        scale: 0.0
        opacity: 0.0

        ParallelAnimation {
            id: entryAnim
            NumberAnimation {
                target: visualItem
                property: "scale"
                from: 0.25
                to: 1.0
                duration: 280
                easing.type: Easing.OutBack
                easing.overshoot: 1.15
            }
            NumberAnimation {
                target: visualItem
                property: "opacity"
                from: 0.0
                to: 1.0
                duration: 200
                easing.type: Easing.OutCubic
            }
        }

        // Card de miniatura estilo macOS (proporção janela + borda vítrea + canto com ícone do app)
        Item {
            id: cardFrame
            readonly property real maxVisualSize: Math.round(
                Math.max(dock.liveMinIconSize, dock.liveMaxIconSize) * dock.liveScaleFactor)
            width: maxVisualSize
            height: Math.round(maxVisualSize * 0.84)
            scale: (minRoot.targetIconSize / maxVisualSize) * (minMouse.pressed ? 0.92 : 1.0)
            transformOrigin: dock.liveDockEdge === 1 ? Item.Top
                             : dock.liveDockEdge === 2 ? Item.Left
                             : dock.liveDockEdge === 3 ? Item.Right
                             : Item.Bottom
            x: dock.dockLayoutVertical
               ? (dock.liveDockEdge === 2 ? Math.round(10 * dock.liveScaleFactor) : Math.round(parent.width - width - 10 * dock.liveScaleFactor))
               : Math.round((parent.width - width) / 2)
            y: dock.dockLayoutVertical
               ? Math.round((parent.height - height) / 2)
               : (dock.liveDockEdge === 1 ? Math.round(12 * dock.liveScaleFactor) : Math.round(parent.height - height - 11 * dock.liveScaleFactor))

            Behavior on scale {
                enabled: minMouse.pressed
                NumberAnimation { duration: 80 }
            }

            // Sombra suave sob o card
            Rectangle {
                anchors.fill: parent
                anchors.topMargin: 2
                radius: Math.round(9 * dock.liveScaleFactor)
                color: Qt.rgba(0, 0, 0, 0.32)
                z: -1
            }

            // Corpo da mini-janela
            Rectangle {
                id: windowBody
                anchors.fill: parent
                radius: Math.round(8 * dock.liveScaleFactor)
                color: minRoot.isLightTheme ? Qt.rgba(0.95, 0.96, 0.98, 0.92) : Qt.rgba(0.11, 0.13, 0.18, 0.92)
                border.color: minMouse.containsMouse
                              ? dock.accentFocus
                              : (minRoot.isLightTheme ? Qt.rgba(0, 0, 0, 0.20) : Qt.rgba(1, 1, 1, 0.24))
                border.width: minMouse.containsMouse ? 1.5 : 1
                clip: true

                Behavior on border.color { ColorAnimation { duration: 120 } }

                // Snapshot real da janela (quando disponível em cache)
                Image {
                    id: thumbImg
                    anchors.fill: parent
                    anchors.margins: 1
                    fillMode: Image.PreserveAspectCrop
                    smooth: true
                    mipmap: true
                    asynchronous: true
                    cache: false
                    source: minRoot.hasThumb ? ("image://windowthumb/" + String(model.uuid) + "?v=" + minRoot.localThumbRev) : ""
                    visible: minRoot.hasThumb && status === Image.Ready
                }

                // Fallback elegante estilo mini-janela macOS (quando sem snapshot)
                Item {
                    anchors.fill: parent
                    visible: !thumbImg.visible

                    // Mini barra de título com 3 pontinhos discretos
                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: Math.max(8, Math.round(parent.height * 0.20))
                        color: minRoot.isLightTheme ? Qt.rgba(0, 0, 0, 0.07) : Qt.rgba(1, 1, 1, 0.08)

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: Math.max(4, Math.round(5 * dock.liveScaleFactor))
                            spacing: Math.max(2, Math.round(3 * dock.liveScaleFactor))

                            Rectangle { width: Math.max(3, Math.round(4 * dock.liveScaleFactor)); height: width; radius: width / 2; color: "#EF4444"; opacity: 0.78 }
                            Rectangle { width: Math.max(3, Math.round(4 * dock.liveScaleFactor)); height: width; radius: width / 2; color: "#F59E0B"; opacity: 0.78 }
                            Rectangle { width: Math.max(3, Math.round(4 * dock.liveScaleFactor)); height: width; radius: width / 2; color: "#22C55E"; opacity: 0.78 }
                        }
                    }

                    Kirigami.Icon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: Math.round(parent.height * 0.08)
                        source: model.icon || "preferences-system-windows"
                        width: Math.round(parent.height * 0.50)
                        height: width
                        smooth: true
                    }
                }

                // Brilho especular vítreo sutil no topo do card
                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: Math.max(6, Math.round(parent.height * 0.28))
                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, minRoot.isLightTheme ? 0.28 : 0.14) }
                        GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                    }
                }
            }

            // Badge clássico do macOS: mini-ícone do aplicativo no canto inferior direito
            Rectangle {
                id: appBadgeBg
                readonly property real badgeSz: Math.round(cardFrame.height * 0.48)
                width: badgeSz
                height: badgeSz
                radius: Math.round(badgeSz * 0.26)
                anchors.right: cardFrame.right
                anchors.bottom: cardFrame.bottom
                anchors.rightMargin: -Math.round(3 * dock.liveScaleFactor)
                anchors.bottomMargin: -Math.round(3 * dock.liveScaleFactor)
                color: minRoot.isLightTheme ? Qt.rgba(1, 1, 1, 0.85) : Qt.rgba(0.08, 0.10, 0.14, 0.85)
                border.color: minRoot.isLightTheme ? Qt.rgba(0, 0, 0, 0.16) : Qt.rgba(1, 1, 1, 0.22)
                border.width: 1
                z: 4

                Kirigami.Icon {
                    anchors.centerIn: parent
                    width: Math.round(parent.width * 0.82)
                    height: width
                    source: model.icon || "preferences-system-windows"
                    roundToIconSize: false
                    smooth: true
                }
            }
        }
    }

    MouseArea {
        id: minMouse
        z: 100
        anchors.fill: parent
        anchors.topMargin: -Math.max(0, minRoot.targetIconSize - minRoot.height + (10 * dock.liveScaleFactor))
        anchors.bottomMargin: -40
        anchors.leftMargin: -dock.baseSpacing / 2
        anchors.rightMargin: -dock.baseSpacing / 2
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor

        function updateLogicalMouse(mx, my) {
            if (dock.dockHovered || dock.waveAmplitude > 0.02) {
                return
            }
            var logicalStart = minRoot.myLogicalX - (dock.baseSpacing / 2)
            var logicalWidth = dock.baseItemWidth + dock.baseSpacing
            if (dock.dockLayoutVertical) {
                dock.setWaveAnchorLogicalX(logicalStart + ((my / height) * logicalWidth))
            } else {
                dock.setWaveAnchorLogicalX(logicalStart + ((mx / width) * logicalWidth))
            }
        }

        onEntered: {
            updateLogicalMouse(mouseX, mouseY)
            minHoverTipTimer.restart()
        }

        onPositionChanged: (mouse) => {
            updateLogicalMouse(mouse.x, mouse.y)
        }

        onExited: {
            minHoverTipTimer.stop()
            dock.hideDockIconTip()
        }

        onClicked: (mouse) => {
            minHoverTipTimer.stop()
            dock.hideDockIconTip()
            dock.hideWindowPreviewImmediate()
            if (mouse.button === Qt.MiddleButton) {
                taskBackend.closeWindowById(String(model.uuid))
                return
            }
            if (mouse.button === Qt.RightButton) {
                taskBackend.closeWindowById(String(model.uuid))
                return
            }
            minRoot.syncGeometryToCompositor()
            taskBackend.focusWindowById(String(model.uuid))
        }
    }

    Timer {
        id: minHoverTipTimer
        interval: 160
        repeat: false
        onTriggered: {
            if (!minMouse.containsMouse || dock.dockContextMenuOpen) return
            dock.showDockIconTip(
                cardFrame,
                String(model.title || model.name),
                "● " + qsTr("Minimizada"),
                dock.accentIdle,
                qsTr("Clique para restaurar · Botão direito fecha")
            )
        }
    }
}
