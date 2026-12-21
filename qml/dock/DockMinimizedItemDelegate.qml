import QtQuick
import QtQuick.Controls
import QtQuick.Window

// Miniatura de janela minimizada estilo macOS (card vítreo + snapshot leve via C++ PipeWire + badge do ícone do app).
Item {
    id: minRoot

    required property var dock
    required property int index
    required property var model
    property int minimizedSide: 2

    property int itemIndex: index
    property int localThumbRev: model.thumbRev || 0
    property bool scheduledRemove: model.removing === true
    property real slotProgress: 0.0
    property bool _animCounted: false

    readonly property bool isValid: Boolean(model && model.uuid && String(model.uuid).length > 0)
    readonly property bool hasThumb: localThumbRev > 0
    readonly property bool isLightTheme: dock.liveThemeMode === 1
    readonly property real entryLiftStartPx: {
        var dist = Math.round(16 * dock.liveScaleFactor)
        return (dock.liveDockEdge === 1 || dock.liveDockEdge === 2) ? dist : -dist
    }
    readonly property bool slotAnimatingNow: entryAnim.running || exitAnim.running

    onSlotAnimatingNowChanged: {
        if (slotAnimatingNow && !_animCounted) {
            _animCounted = true
            dock.beginMinimizedSlotAnim()
        } else if (!slotAnimatingNow && _animCounted) {
            _animCounted = false
            dock.endMinimizedSlotAnim()
        }
    }

    Component.onDestruction: {
        if (_animCounted && dock) {
            _animCounted = false
            dock.endMinimizedSlotAnim()
        }
    }

    // Posição lógica sincronizada com a física da onda da dock (esquerda ou direita).
    property real myLogicalX: {
        if (dock.liveMinimizedWindowsPosition === 1) {
            return itemIndex * dock.baseStride
        }
        return dock.leftMinOffsetPx
            + ((dock.launcherModel.count + dock.appModel.count + dock.animatedDynamicCount) * dock.baseStride)
            + ((dock.animatedDiv1Count + dock.div2Count + dock.animatedRightMinDivCount) * dock.dividerStride)
            + ((dock.systemPreMinCount + itemIndex) * dock.baseStride)
    }
    property real myLogicalCenter: myLogicalX + (dock.baseItemWidth / 2)

    property real targetIconSize: {
        var minSize = dock.baseMinSize
        var maxSize = Math.max(dock.liveMinIconSize, dock.liveMaxIconSize) * dock.liveScaleFactor * dock.axisFitFactor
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
        var c = Math.cos(curveT * (Math.PI / 2))
        var baseHann = c * c
        var factor = (dock.liveWaveInertia === 0 || Math.abs(dock.liveWaveFalloff - 1.0) < 0.001)
            ? baseHann
            : Math.pow(baseHann, Math.max(0.75, dock.liveWaveFalloff))
        return minSize + ((maxSize - minSize) * factor * effAmp)
    }

    readonly property real fullSpanPx: targetIconSize + dock.baseItemPadding
    // Congela a largura ampliada sob o cursor no instante em que o espaço começa a fechar,
    // evitando um salto seco de -30 px no frame 0 quando a onda sai da miniatura ao clicar.
    property real exitFrozenSpanPx: 0
    property bool useExitFrozenSpan: false
    readonly property real activeSpanPx: useExitFrozenSpan ? exitFrozenSpanPx : fullSpanPx
    readonly property real slotGapPx: dock.baseSpacing * slotProgress
    readonly property real slotContentPx: activeSpanPx * slotProgress
    readonly property real fullSlotSpanPx: slotContentPx + slotGapPx
    width: isValid ? (dock.dockLayoutVertical ? dock.effectiveBarThickness : fullSlotSpanPx) : 0
    height: isValid ? (dock.dockLayoutVertical ? fullSlotSpanPx : dock.effectiveBarThickness) : 0
    implicitWidth: width
    implicitHeight: height
    visible: isValid && slotProgress > 0.001

    function requestWindowSnapshotIfNeeded() {
        if (!minRoot.isValid || minRoot.scheduledRemove || typeof taskBackend === "undefined" || !taskBackend) {
            return
        }
        const uuid = String(model.uuid)
        const rev = taskBackend.thumbnailRevision(uuid)
        if (rev > 0) {
            minRoot.localThumbRev = rev
        }
        // Sempre solicita atualização do snapshot após abrir o slot (o C++ evita captura duplicada
        // se o snapshot acabou de ser gravado < 900 ms atrás, mas recaptura sempre que a janela foi usada).
        if (taskBackend.windowThumbnailsAvailable) {
            taskBackend.captureWindowSnapshot(uuid, false)
        }
    }

    function startEntryNow() {
        if (!isValid || scheduledRemove) return
        exitAnim.stop()
        useExitFrozenSpan = false
        if (dock.liveAnimationProfile === 3) {
            slotProgress = 1.0
            visualItem.scale = 1.0
            visualItem.opacity = 1.0
            visualItem.entryLift = 0.0
            Qt.callLater(minRoot.syncGeometryToCompositor)
            return
        }
        entryAnim.start()
    }

    function startExitNow() {
        entryAnim.stop()
        exitFrozenSpanPx = fullSpanPx
        useExitFrozenSpan = true
        if (dock.liveAnimationProfile === 3) {
            slotProgress = 0.0
            visualItem.scale = 0.42
            visualItem.opacity = 0.0
            if (minRoot.scheduledRemove && minRoot.isValid) {
                dock.finalizeMinimizedRemove(String(model.uuid))
            }
            return
        }
        exitAnim.start()
    }

    onScheduledRemoveChanged: {
        if (scheduledRemove) {
            startExitNow()
        } else {
            startEntryNow()
        }
    }

    function syncGeometryToCompositor() {
        if (!isValid || scheduledRemove || slotProgress < 0.99 || entryAnim.running || exitAnim.running
                || dock.waveBlurAnimating || dock.rowSpanAnimating
                || dock.dockRetracted || dock.dockSurfaceRetracted || dock.dockSlideAnimating
                || typeof taskBackend === "undefined" || !taskBackend) {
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
            }
        }
        visualItem.entryLift = entryLiftStartPx
        // Inicia captura na thread dedicada imediatamente (sem esperar os 360 ms) e anima abertura desde 0.0 px.
        Qt.callLater(minRoot.requestWindowSnapshotIfNeeded)
        Qt.callLater(minRoot.startEntryNow)
    }

    Connections {
        target: taskBackend
        function onWindowThumbnailCached(uuid, revision) {
            if (isValid && uuid === String(model.uuid)) {
                minRoot.localThumbRev = revision
            }
        }
    }

    Connections {
        target: dock
        function onWaveBlurAnimatingChanged() {
            if (!dock.waveBlurAnimating && !dock.rowSpanAnimating) {
                geomSyncTimer.restart()
            }
        }
    }

    onXChanged: {
        if (!dock.waveBlurAnimating && !dock.rowSpanAnimating && !entryAnim.running && !exitAnim.running) {
            geomSyncTimer.restart()
        }
    }
    onYChanged: {
        if (!dock.waveBlurAnimating && !dock.rowSpanAnimating && !entryAnim.running && !exitAnim.running) {
            geomSyncTimer.restart()
        }
    }

    Timer {
        id: geomSyncTimer
        interval: 380
        repeat: false
        onTriggered: minRoot.syncGeometryToCompositor()
    }

    Item {
        id: visualItem
        x: (!dock.dockLayoutVertical && minRoot.minimizedSide === 2) ? minRoot.slotGapPx : 0
        y: (dock.dockLayoutVertical && minRoot.minimizedSide === 2) ? minRoot.slotGapPx : 0
        width: dock.dockLayoutVertical ? parent.width : minRoot.slotContentPx
        height: dock.dockLayoutVertical ? minRoot.slotContentPx : parent.height
        scale: 0.42
        opacity: 0.0
        property real entryLift: 0.0

        transform: Translate {
            x: dock.dockLayoutVertical ? visualItem.entryLift : 0
            y: dock.dockLayoutVertical ? 0 : visualItem.entryLift
        }

        ParallelAnimation {
            id: entryAnim
            NumberAnimation {
                target: minRoot
                property: "slotProgress"
                to: 1.0
                duration: dock.animationDuration(DockConstants.dockSlotOpenDurationMs)
                easing.type: Easing.Bezier
                easing.bezierCurve: DockConstants.dockSlotOpenBezier
            }
            SequentialAnimation {
                PauseAnimation { duration: Math.round(dock.animationDuration(45)) }
                ParallelAnimation {
                    NumberAnimation {
                        target: visualItem
                        property: "scale"
                        to: 1.0
                        duration: dock.animationDuration(315)
                        easing.type: Easing.Bezier
                        easing.bezierCurve: DockConstants.dockSlotOpenBezier
                    }
                    NumberAnimation {
                        target: visualItem
                        property: "entryLift"
                        to: 0.0
                        duration: dock.animationDuration(315)
                        easing.type: Easing.Bezier
                        easing.bezierCurve: DockConstants.dockSlotOpenBezier
                    }
                    NumberAnimation {
                        target: visualItem
                        property: "opacity"
                        to: 1.0
                        duration: dock.animationDuration(240)
                        easing.type: Easing.OutCubic
                    }
                }
            }
            onFinished: {
                Qt.callLater(minRoot.syncGeometryToCompositor)
            }
        }

        ParallelAnimation {
            id: exitAnim
            NumberAnimation {
                target: minRoot
                property: "slotProgress"
                to: 0.0
                duration: dock.animationDuration(DockConstants.dockSlotCloseDurationMs)
                easing.type: Easing.Bezier
                easing.bezierCurve: DockConstants.dockSlotCloseBezier
            }
            NumberAnimation {
                target: visualItem
                property: "scale"
                to: 0.42
                duration: dock.animationDuration(260)
                easing.type: Easing.Bezier
                easing.bezierCurve: DockConstants.dockSlotCloseBezier
            }
            NumberAnimation {
                target: visualItem
                property: "entryLift"
                to: minRoot.entryLiftStartPx
                duration: dock.animationDuration(260)
                easing.type: Easing.Bezier
                easing.bezierCurve: DockConstants.dockSlotCloseBezier
            }
            NumberAnimation {
                target: visualItem
                property: "opacity"
                to: 0.0
                duration: dock.animationDuration(220)
                easing.type: Easing.OutCubic
            }
            onFinished: {
                if (minRoot.scheduledRemove && minRoot.isValid) {
                    dock.finalizeMinimizedRemove(String(model.uuid))
                }
            }
        }

        // Card de miniatura estilo macOS (proporção janela + borda vítrea + canto com ícone do app)
        Item {
            id: cardFrame
            readonly property real maxVisualSize: Math.ceil(
                Math.max(dock.liveMinIconSize, dock.liveMaxIconSize) * dock.liveScaleFactor * dock.axisFitFactor)
            width: maxVisualSize
            height: Math.round(maxVisualSize * 0.84)
            scale: (minRoot.targetIconSize / maxVisualSize) * (minMouse.pressed ? 0.92 : 1.0)
            transformOrigin: dock.liveDockEdge === 1 ? Item.Top
                             : dock.liveDockEdge === 2 ? Item.Left
                             : dock.liveDockEdge === 3 ? Item.Right
                             : Item.Bottom
            x: dock.dockLayoutVertical
               ? (dock.liveDockEdge === 2 ? Math.round(10 * dock.liveScaleFactor) : Math.round(parent.width - width - 10 * dock.liveScaleFactor))
               : ((parent.width - width) * 0.5)
            y: dock.dockLayoutVertical
               ? ((parent.height - height) * 0.5)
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

                // Snapshot real da janela (crossfade suave assim que o primeiro frame chega)
                Image {
                    id: thumbImg
                    readonly property bool thumbReady: minRoot.hasThumb && status === Image.Ready
                    anchors.fill: parent
                    anchors.margins: 1
                    fillMode: Image.PreserveAspectCrop
                    smooth: true
                    mipmap: true
                    asynchronous: true
                    cache: false
                    source: minRoot.hasThumb ? ("image://windowthumb/" + String(model.uuid) + "?v=" + minRoot.localThumbRev) : ""
                    opacity: thumbReady ? 1.0 : 0.0
                    visible: opacity > 0.01
                    Behavior on opacity {
                        enabled: dock.liveAnimationProfile !== 3
                        NumberAnimation {
                            duration: dock.animationDuration(140)
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                // Fallback elegante estilo mini-janela macOS (quando sem snapshot)
                Item {
                    anchors.fill: parent
                    opacity: thumbImg.thumbReady ? 0.0 : 1.0
                    visible: opacity > 0.01
                    Behavior on opacity {
                        enabled: dock.liveAnimationProfile !== 3
                        NumberAnimation {
                            duration: dock.animationDuration(140)
                            easing.type: Easing.OutCubic
                        }
                    }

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

                    Image {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: Math.round(parent.height * 0.08)
                        source: "image://dockicon/" + encodeURIComponent(String(model.icon || "preferences-system-windows"))
                                + "?v=" + taskBackend.iconThemeRevision
                        width: Math.round(parent.height * 0.50)
                        height: width
                        readonly property int physSz: Math.max(32, Math.min(256, Math.ceil(width * Math.max(1.0, Screen.devicePixelRatio))))
                        sourceSize: Qt.size(physSz, physSz)
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        mipmap: true
                        smooth: true
                        cache: true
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
            // (exibido somente quando o preview real está pronto, evitando dois ícones no fallback)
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
                opacity: thumbImg.thumbReady ? 1.0 : 0.0
                visible: opacity > 0.01
                Behavior on opacity {
                    enabled: dock.liveAnimationProfile !== 3
                    NumberAnimation {
                        duration: dock.animationDuration(140)
                        easing.type: Easing.OutCubic
                    }
                }

                Image {
                    anchors.centerIn: parent
                    width: Math.round(parent.width * 0.82)
                    height: width
                    source: "image://dockicon/" + encodeURIComponent(String(model.icon || "preferences-system-windows"))
                            + "?v=" + taskBackend.iconThemeRevision
                    readonly property int physSz: Math.max(32, Math.min(256, Math.ceil(width * Math.max(1.0, Screen.devicePixelRatio))))
                    sourceSize: Qt.size(physSz, physSz)
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    mipmap: true
                    smooth: true
                    cache: true
                }
            }
        }
    }

    MouseArea {
        id: minMouse
        z: 100
        readonly property real waveHitOverflowPx: Math.max(
            0,
            minRoot.targetIconSize - (dock.dockLayoutVertical ? minRoot.width : minRoot.height) + (10 * dock.liveScaleFactor)
        )
        anchors.fill: visualItem
        anchors.topMargin: dock.dockLayoutVertical ? (-dock.baseSpacing / 2) : (dock.liveDockEdge === 1 ? -40 : -waveHitOverflowPx)
        anchors.bottomMargin: dock.dockLayoutVertical ? (-dock.baseSpacing / 2) : (dock.liveDockEdge === 1 ? -waveHitOverflowPx : -40)
        anchors.leftMargin: dock.dockLayoutVertical ? (dock.liveDockEdge === 2 ? -40 : -waveHitOverflowPx) : (-dock.baseSpacing / 2)
        anchors.rightMargin: dock.dockLayoutVertical ? (dock.liveDockEdge === 2 ? -waveHitOverflowPx : -40) : (-dock.baseSpacing / 2)
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor

        onEntered: {
            minHoverTipTimer.restart()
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
                const clickPt = minMouse.mapToItem(null, mouse.x, mouse.y)
                dock.showMinimizedWindowContextMenu(cardFrame, {
                    uuid: String(model.uuid || ""),
                    title: String(model.title || model.name || ""),
                    icon: String(model.icon || "preferences-system-windows"),
                    logicalCenter: minRoot.myLogicalCenter,
                    clickRootX: clickPt.x,
                    clickRootY: clickPt.y
                })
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
                "",
                dock.accentIdle,
                ""
            )
        }
    }
}
