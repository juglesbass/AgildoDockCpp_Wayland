import QtQuick
import QtQuick.Layouts

Item {
    id: containerRoot

    required property var dockRoot

    readonly property var mainRowRef: mainRowLoader.item
    readonly property var mainColumnRef: mainColumnLoader.item
    readonly property alias dockBgRef: dockBg
    readonly property alias overlayLayerRef: overlayLayer
    readonly property real taskbarRightSpan: taskbarRightLoader.item ? taskbarRightLoader.item.width : 0
    readonly property bool isTaskbarPopupOpen: Boolean(taskbarRightLoader.item && taskbarRightLoader.item.anyPopupOpen)
    readonly property bool taskbarTrayHovered: Boolean(taskbarRightLoader.item && taskbarRightLoader.item.zoneHovered)

    function closeTaskbarPopups() {
        if (taskbarRightLoader.item) {
            taskbarRightLoader.item.closeAllPopups()
        }
    }
    readonly property real actualMinimizedSpan: dockRoot.dockLayoutVertical
        ? (mainColumnLoader.item ? mainColumnLoader.item.minimizedZonesSpan : 0)
        : (mainRowLoader.item ? mainRowLoader.item.minimizedZonesSpan : 0)
    readonly property bool minimizedDivAnimating: dockRoot.dockLayoutVertical
        ? Boolean(mainColumnLoader.item && mainColumnLoader.item.minimizedDivAnimating)
        : Boolean(mainRowLoader.item && mainRowLoader.item.minimizedDivAnimating)

    function showDockIconTip(iconItem, name, statusLine, statusColor, hintLine, winData) {
        overlayLayer.showDockIconTip(iconItem, name, statusLine, statusColor, hintLine, winData)
    }

    function hideDockIconTip() {
        overlayLayer.hideDockIconTip()
    }

    function playMinimizeSuckAt(iconItem) {
        overlayLayer.playMinimizeSuckAt(iconItem)
    }

    function syncBlurAfterStyleChange() {
        dockBg.syncBlurAfterStyleChange()
    }

    function _forcePositionerTree(item) {
        if (!item || !item.children) {
            return
        }
        for (var i = 0; i < item.children.length; ++i) {
            _forcePositionerTree(item.children[i])
        }
        if (typeof item.forceLayout === "function") {
            item.forceLayout()
        }
    }

    function forceDockRowLayout() {
        var host = containerRoot.dockRoot.dockLayoutVertical ? mainColumnLoader.item : mainRowLoader.item
        if (host) {
            _forcePositionerTree(host)
        }
    }

    // Expande as divisórias proporcionalmente com a mesma curva cos² dos ícones,
    // evitando "afundamento" da largura total da fila ao atravessar separadores.
    function dividerWaveSpan(logicalStart) {
        var d = containerRoot.dockRoot
        var baseW = d.dividerWidth
        var effAmp = Math.max(0.0, Math.min(1.0, d.waveAmplitude * d.liveWaveIntensity))
        if (effAmp === 0.0 || d.baseMinSize <= 0) {
            return baseW
        }
        var maxSize = Math.max(d.liveMinIconSize, d.liveMaxIconSize) * d.liveScaleFactor * d.axisFitFactor
        if (maxSize <= d.baseMinSize) {
            return baseW
        }
        var center = logicalStart + (baseW * 0.5)
        var dist = Math.abs(d.logicalMouseX - center)
        var wRadius = d.baseStride * d.dockWaveRadiusStrideFactor
        if (dist >= wRadius) {
            return baseW
        }
        var curveT = Math.max(0, Math.min(1, dist / wRadius))
        var c = Math.cos(curveT * (Math.PI / 2))
        var baseHann = c * c
        var factor = (d.liveWaveInertia === 0 || Math.abs(d.liveWaveFalloff - 1.0) < 0.001)
            ? baseHann
            : Math.pow(baseHann, Math.max(0.75, d.liveWaveFalloff))
        var peakRatio = (maxSize - d.baseMinSize) / d.baseMinSize
        return baseW * (1.0 + (peakRatio * factor * effAmp))
    }

    function minimizedZoneAnchorItem() {
        var host = containerRoot.dockRoot.dockLayoutVertical ? mainColumnLoader.item : mainRowLoader.item
        if (!host) return null
        if (containerRoot.dockRoot.liveMinimizedWindowsPosition === 1) {
            return host
        }
        return (host.div2DividerRef && host.div2DividerRef.visible) ? host.div2DividerRef : host
    }

    function syncMinimizedZoneGeometry(force) {
        if (containerRoot.dockRoot.liveMinimizedWindowsPosition === 0) {
            if (typeof taskBackend !== "undefined" && taskBackend) {
                taskBackend.clearMinimizedZoneFallbackGeometry()
            }
            containerRoot.dockRoot.scheduleIconGeometrySync()
            return
        }
        if (!force && (containerRoot.dockRoot.waveBlurAnimating
                       || containerRoot.dockRoot.rowSpanAnimating
                       || containerRoot.slideAnimating
                       || containerRoot.startupAnimating)) {
            return
        }
        if (typeof taskBackend === "undefined" || !taskBackend) {
            return
        }
        var d = containerRoot.dockRoot
        var scf = d.liveScaleFactor
        var sz = Math.max(36, Math.round(d.baseMinSize))
        var winW = Math.max(1, Math.round(d.width))
        var winH = Math.max(1, Math.round(d.height))
        var bgX = dockBg.x
        var bgY = dockBg.y - (d.liveDockEdge === 0
            ? containerRoot.startupOffsetY
            : (d.liveDockEdge === 1 ? -containerRoot.startupOffsetY : 0))
        // Na posição direita (padrão macOS), as miniaturas ficam imediatamente à esquerda da Lixeira.
        var trashSpan = d.systemTrashCount * d.baseStride

        if (d.dockLayoutVertical) {
            var vY = d.liveMinimizedWindowsPosition === 1
                ? Math.round(bgY + 12 * scf)
                : Math.round(bgY + dockBg.height - trashSpan - sz - 8 * scf)
            var clampedVY = Math.max(0, Math.min(Math.max(0, winH - sz), vY))
            var vX = Math.round(bgX + (dockBg.width - sz) * 0.5)
            var clampedVX = Math.max(0, Math.min(Math.max(0, winW - sz), vX))
            taskBackend.reportMinimizedZoneFallbackGeometry(clampedVX, clampedVY, Math.min(sz, winW), Math.min(sz, winH))
        } else {
            var hX = d.liveMinimizedWindowsPosition === 1
                ? Math.round(bgX + 12 * scf)
                : Math.round(bgX + dockBg.width - trashSpan - sz - 8 * scf)
            var clampedHX = Math.max(0, Math.min(Math.max(0, winW - sz), hX))
            var hY = Math.round(bgY + (dockBg.height - sz) * 0.5)
            var clampedHY = Math.max(0, Math.min(Math.max(0, winH - sz), hY))
            taskBackend.reportMinimizedZoneFallbackGeometry(clampedHX, clampedHY, Math.min(sz, winW), Math.min(sz, winH))
        }
    }

    anchors.fill: parent

    Accessible.role: Accessible.Pane
    Accessible.name: qsTr("AgildoDock")
    Accessible.description: {
        switch (dockRoot.liveDockEdge) {
            case 1: return qsTr("Dock de aplicações na margem superior do ecrã.")
            case 2: return qsTr("Dock de aplicações na margem esquerda do ecrã.")
            case 3: return qsTr("Dock de aplicações na margem direita do ecrã.")
            default: return qsTr("Dock de aplicações na margem inferior do ecrã.")
        }
    }

    MouseArea {
        anchors.fill: parent
        z: DockConstants.zContextMenuOverlay
        enabled: dockRoot.dockContextMenuOpen
        hoverEnabled: false
        propagateComposedEvents: false
        acceptedButtons: Qt.AllButtons
        onPressed: (mouse) => {
            if (typeof iconContextMenu !== "undefined" && iconContextMenu) {
                iconContextMenu.closeMenu()
            } else if (dockRoot.iconContextMenu) {
                dockRoot.iconContextMenu.closeMenu()
            }
            mouse.accepted = true
        }
    }

    // Deslize guiado por FrameAnimation travado no wl_surface.frame VSync do Wayland:
    // elimina o batimento entre QUnifiedTimer (16 ms) e 60 Hz (16,67 ms), saltos no 1º quadro
    // após repouso e tremulação subpixel (Translate alinhado em pixels físicos do monitor).
    property real slideNorm: (dockRoot.dockRetracted || (!dockRoot.startupRevealStarted && dockRoot.liveAnimationProfile !== 3)) ? 1.0 : 0.0
    property bool slideAnimating: false
    property real _slideStartNorm: 0.0
    property real _slideTargetNorm: 0.0
    property real _slideElapsedMs: 0.0
    property real _slideDurationMs: 320.0
    property bool _slideRetracting: false
    property bool _slideUseStartupCurve: false
    property bool _slideFirstFrame: false

    readonly property real dockSlidePixels: slideNorm * dockRoot.dockRetractSlidePixels
    readonly property real slideProgress: Math.max(0.0, Math.min(1.0, 1.0 - slideNorm))
    readonly property bool isNotchSlide: dockRoot.liveBg3dStyle === 5 && !dockRoot.isTaskbarMode
    property bool startupPending: !dockRoot.startupRevealStarted && dockRoot.liveAnimationProfile !== 3
    property real startupOpacity: startupPending ? 0.0 : 1.0
    // Quando recolhida fora da tela (dockSurfaceRetracted) ou aguardando o disparo sincronizado
    // de startup (startupPending), opacity = 0 bloqueia a subárvore no SceneGraph (0 draw calls /
    // 0% GPU / buffer alfa 0) SEM derrubar effectiveVisible dos Row/Column no Qt 6.
    // Durante toda a subida/descida a opacidade permanece 1.0 (deslize físico puro a partir da borda),
    // evitando FBO temporário e evitando cruzar o ignore_alpha do blur no meio da subida.
    enabled: !dockRoot.dockSurfaceRetracted && !startupPending
    opacity: (startupPending || dockRoot.dockSurfaceRetracted || (dockRoot.liveAnimationProfile === 3 && dockRoot.dockRetracted))
        ? 0.0
        : startupOpacity

    function _finishSlideTransition() {
        slideAnimating = false
        _slideUseStartupCurve = false
        if (startupAnimating) {
            startupAnimating = false
            blurStartupSettleTimer.restart()
        }
        if (dockRoot.dockRetracted && !dockRoot.dockHovered) {
            dockRoot.resetWaveCollapsedImmediate()
            containerRoot.forceDockRowLayout()
        }
        dockRoot.dockSurfaceRetracted = dockRoot.dockRetracted
        if (dockRoot.dockSurfaceRetracted) {
            dockBg.resetBlurCache()
            dockBg.updateBlurNative(true)
        } else {
            dockBg.updateBlurNative(true)
        }
        containerRoot.dockRoot.refreshPointerInputMask()
        containerRoot.syncMinimizedZoneGeometry(true)
        containerRoot.dockRoot.scheduleIconGeometrySync()
    }

    function _startSlideForRetracted(retracted) {
        if (startupPending) {
            if (!retracted) {
                startupPending = false
                startupOpacity = 1.0
            } else {
                slideNorm = 1.0
                return
            }
        }
        var target = retracted ? 1.0 : 0.0
        var instant = dockRoot.liveAnimationProfile === 3
            || (typeof settingsWin !== "undefined" && settingsWin && settingsWin.visible)
        var dist = Math.abs(target - slideNorm)
        if (instant || dist < 0.0005) {
            slideNorm = target
            _finishSlideTransition()
            return
        }
        _slideStartNorm = slideNorm
        _slideTargetNorm = target
        _slideRetracting = target > slideNorm
        _slideUseStartupCurve = false
        _slideDurationMs = Math.max(1.0, Math.round(DockTheme.slideDuration(dockRoot.liveAnimationProfile, _slideRetracting) * dist))
        _slideElapsedMs = 0.0
        _slideFirstFrame = true
        slideAnimating = true
    }

    function _runSynchronizedStartupReveal() {
        startupPending = false
        startupOpacity = 1.0
        if (dockRoot.liveAnimationProfile === 3 || dockRoot.dockRetracted) {
            slideNorm = dockRoot.dockRetracted ? 1.0 : 0.0
            startupAnimating = false
            dockBg.syncBlurAfterStyleChange()
            return
        }
        slideNorm = 1.0
        _slideStartNorm = 1.0
        _slideTargetNorm = 0.0
        _slideRetracting = false
        _slideUseStartupCurve = true
        _slideDurationMs = Math.max(1.0, DockTheme.startupDuration(dockRoot.liveAnimationProfile))
        _slideElapsedMs = 0.0
        _slideFirstFrame = true
        startupAnimating = true
        slideAnimating = true
    }

    Connections {
        target: dockRoot
        function onDockRetractedChanged() {
            containerRoot._startSlideForRetracted(dockRoot.dockRetracted)
        }
        function onStartupRevealTriggered() {
            containerRoot._runSynchronizedStartupReveal()
        }
    }

    FrameAnimation {
        id: dockSlideClock
        running: containerRoot.slideAnimating
        onTriggered: {
            // No 1º quadro após repouso, frameTime pode vir zerado ou trazer a lacuna ociosa:
            // fixa exatamente 1 quadro (16,67 ms) e limita eventuais picos a 25 ms.
            var dtMs = containerRoot._slideFirstFrame
                ? (1000.0 / 60.0)
                : (frameTime > 0 ? Math.min(25.0, Math.max(1.0, frameTime * 1000.0)) : (1000.0 / 60.0))
            containerRoot._slideFirstFrame = false
            containerRoot._slideElapsedMs += dtMs
            var u = Math.min(1.0, containerRoot._slideElapsedMs / Math.max(1.0, containerRoot._slideDurationMs))
            var eased = containerRoot._slideUseStartupCurve
                ? DockTheme.evalStartupCurve(u)
                : DockTheme.evalSlideCurve(u, containerRoot._slideRetracting)
            containerRoot.slideNorm = containerRoot._slideStartNorm
                + ((containerRoot._slideTargetNorm - containerRoot._slideStartNorm) * eased)
            dockBg.updateBlurNative(true)
            if (u >= 1.0) {
                containerRoot.slideNorm = containerRoot._slideTargetNorm
                containerRoot._finishSlideTransition()
            }
        }
    }

    readonly property real _slideDpr: Math.max(1.0, Screen.devicePixelRatio || 1.0)
    readonly property real snappedSlidePixels: Math.round(dockSlidePixels * _slideDpr) / _slideDpr

    transform: [
        Scale {
            // No tema Hyprland Notch (acoplado à borda da tela), Translate puro evita
            // shimmer subpixel na linha de 1 px e deformação lateral das curvas côncavas na entrada.
            readonly property bool disableSlideScale: dockRoot.liveAnimationProfile === 3
                || containerRoot.isNotchSlide
            readonly property real s: disableSlideScale
                ? 1.0
                : (0.94 + (0.06 * containerRoot.slideProgress))
            xScale: s
            yScale: s
            origin.x: dockRoot.liveDockEdge === 2 ? 0 : (dockRoot.liveDockEdge === 3 ? containerRoot.width : containerRoot.width * 0.5)
            origin.y: dockRoot.liveDockEdge === 1 ? 0 : (dockRoot.liveDockEdge === 0 ? containerRoot.height : containerRoot.height * 0.5)
        },
        Translate {
            x: dockRoot.liveDockEdge === 2 ? -containerRoot.snappedSlidePixels : (dockRoot.liveDockEdge === 3 ? containerRoot.snappedSlidePixels : 0)
            y: dockRoot.liveDockEdge === 1 ? -containerRoot.snappedSlidePixels : (dockRoot.liveDockEdge === 0 ? containerRoot.snappedSlidePixels : 0)
        }
    ]

    property real startupOffsetY: 0
    property bool startupAnimating: false

    Component.onCompleted: {
        if (dockRoot.liveAnimationProfile === 3 || dockRoot.startupRevealStarted) {
            startupPending = false
            startupOpacity = 1.0
            slideNorm = dockRoot.dockRetracted ? 1.0 : 0.0
            startupAnimating = false
            dockBg.syncBlurAfterStyleChange()
        } else {
            startupPending = true
            startupOpacity = 0.0
            slideNorm = 1.0
            startupAnimating = false
        }
    }

    Timer {
        id: blurStartupSettleTimer
        interval: DockConstants.blurStartupSettleDelayMs
        repeat: false
        onTriggered: dockBg.syncBlurAfterStyleChange()
    }

    DockBlurBackground {
        id: dockBg
        dockRoot: containerRoot.dockRoot
        dockContainer: containerRoot
        waveAmpAnim: containerRoot.dockRoot.waveAmpAnim
        onSurfaceContextMenuRequested: (surface, globalX, globalY) =>
            containerRoot.dockRoot.showDockSurfaceContextMenu(surface, globalX, globalY)
    }

    Loader {
        id: taskbarRightLoader
        z: 2
        active: containerRoot.dockRoot.isTaskbarMode && typeof topBarBackend !== "undefined" && topBarBackend !== null
        x: dockBg.x + dockBg.width - width - 4
        y: dockBg.y
        height: dockBg.height
        sourceComponent: DockTaskbarRightZone {
            dock: containerRoot.dockRoot
        }
    }

    Loader {
        id: mainRowLoader
        active: !containerRoot.dockRoot.dockLayoutVertical
        x: ((containerRoot.width - width) * 0.5) + (containerRoot.dockRoot.isTaskbarMode ? 0 : Math.round(containerRoot.dockRoot.liveDockOffsetX))
        y: dockBg.y
        sourceComponent: Component {
            id: horizontalRowComp
            Row {
                id: mainRow
                height: containerRoot.dockRoot.effectiveBarThickness
                spacing: 0

                readonly property alias div2DividerRef: hDiv2Divider
                readonly property real minimizedZonesSpan: hLeftMinZone.width + hDynamicZone.width + hRightMinZone.width
                readonly property bool minimizedDivAnimating: hLeftMinDivAnim.running || hDiv1DivAnim.running || hRightMinDivAnim.running

                // Zona esquerda de janelas minimizadas: spacing 0 para abrir/fechar desde 0.0 px sem salto de Row.spacing.
                Row {
                    id: hLeftMinZone
                    height: mainRow.height
                    spacing: 0

                    Repeater {
                        model: containerRoot.dockRoot.liveMinimizedWindowsPosition === 1 ? containerRoot.dockRoot.minimizedModel : null
                        delegate: DockMinimizedItemDelegate {
                            dock: containerRoot.dockRoot
                            minimizedSide: 1
                        }
                    }

                    Item {
                        id: hLeftMinDiv
                        property real divProgress: containerRoot.dockRoot.leftMinDivCount > 0 ? 1.0 : 0.0
                        readonly property real liveDivW: containerRoot.dividerWaveSpan(containerRoot.dockRoot.animatedLeftMinCount * containerRoot.dockRoot.baseStride)
                        property real frozenCloseDivW: 0
                        property bool useFrozenCloseDiv: false
                        readonly property real effectiveDivW: useFrozenCloseDiv ? frozenCloseDivW : liveDivW
                        readonly property real divBodyW: effectiveDivW * divProgress
                        width: (effectiveDivW + containerRoot.dockRoot.baseSpacing) * divProgress
                        height: mainRow.height
                        visible: divProgress > 0.001
                        opacity: divProgress

                        Connections {
                            target: containerRoot.dockRoot
                            function onLeftMinDivCountChanged() {
                                if (containerRoot.dockRoot.leftMinDivCount === 0 && hLeftMinDiv.divProgress > 0.001) {
                                    hLeftMinDiv.frozenCloseDivW = hLeftMinDiv.liveDivW
                                    hLeftMinDiv.useFrozenCloseDiv = true
                                } else if (containerRoot.dockRoot.leftMinDivCount > 0) {
                                    hLeftMinDiv.useFrozenCloseDiv = false
                                }
                            }
                        }
                        onDivProgressChanged: {
                            if (divProgress <= 0.001 && containerRoot.dockRoot.leftMinDivCount === 0) {
                                useFrozenCloseDiv = false
                            }
                        }

                        Behavior on divProgress {
                            id: hLeftMinDivBehavior
                            enabled: containerRoot.dockRoot.liveAnimationProfile !== 3
                                     && !(containerRoot.dockRoot.settingsWin && containerRoot.dockRoot.settingsWin.visible)
                            NumberAnimation {
                                id: hLeftMinDivAnim
                                readonly property bool opening: hLeftMinDivBehavior.targetValue > 0.5
                                duration: containerRoot.dockRoot.animationDuration(opening ? DockConstants.dockSlotOpenDurationMs : DockConstants.dockSlotCloseDurationMs)
                                easing.type: Easing.Bezier
                                easing.bezierCurve: opening ? DockConstants.dockSlotOpenBezier : DockConstants.dockSlotCloseBezier
                            }
                        }

                        Rectangle {
                            width: Math.max(2, Math.round(2 * containerRoot.dockRoot.liveScaleFactor))
                            height: mainRow.height * DockConstants.dividerLineHeightRatio
                            color: containerRoot.dockRoot.themeColors.divider
                            x: (hLeftMinDiv.divBodyW - width) * 0.5
                            anchors.verticalCenter: parent.verticalCenter
                            radius: 1
                            antialiasing: true
                        }
                    }
                }

                // Zona principal: lançador, apps fixados, divisória dinâmica e apps dinâmicos.
                Row {
                    id: hCoreAppsRow
                    height: mainRow.height
                    spacing: containerRoot.dockRoot.baseSpacing
                    z: containerRoot.dockRoot.draggingPinnedIndex >= 0 ? 10 : 0

                    // Posição macOS Tahoe: 1º ícone = 1º app fixado (Gerenciador/Finder),
                    // 2º ícone = Aplicativos (launcherModel), 3º+ = demais apps fixados.
                    Repeater {
                        model: containerRoot.dockRoot.appModel.count === 0 ? containerRoot.dockRoot.launcherModel : null
                        delegate: DockIconDelegate { dock: containerRoot.dockRoot }
                    }
                    Repeater {
                        model: containerRoot.dockRoot.appModel
                        delegate: Row {
                            id: hPinnedSlot
                            required property int index
                            required property var model
                            height: mainRow.height
                            spacing: containerRoot.dockRoot.baseSpacing

                            DockIconDelegate {
                                dock: containerRoot.dockRoot
                                index: hPinnedSlot.index
                                model: hPinnedSlot.model
                            }
                            Repeater {
                                model: hPinnedSlot.index === 0 ? containerRoot.dockRoot.launcherModel : null
                                delegate: DockIconDelegate { dock: containerRoot.dockRoot }
                            }
                        }
                    }
                }

                // Zona de apps dinâmicos não fixados: spacing 0 para abrir/fechar desde 0.0 px sem salto.
                Row {
                    id: hDynamicZone
                    height: mainRow.height
                    spacing: 0

                    Item {
                        id: hDiv1Divider
                        property real divProgress: containerRoot.dockRoot.div1Count > 0 ? 1.0 : 0.0
                        readonly property real logicalPos: containerRoot.dockRoot.leftMinOffsetPx
                              + ((containerRoot.dockRoot.launcherModel.count + containerRoot.dockRoot.appModel.count) * containerRoot.dockRoot.baseStride)
                        readonly property real liveDivW: containerRoot.dividerWaveSpan(logicalPos)
                        property real frozenCloseDivW: 0
                        property bool useFrozenCloseDiv: false
                        readonly property real effectiveDivW: useFrozenCloseDiv ? frozenCloseDivW : liveDivW
                        readonly property real divGapW: containerRoot.dockRoot.baseSpacing * divProgress
                        readonly property real divBodyW: effectiveDivW * divProgress
                        width: divGapW + divBodyW
                        height: mainRow.height
                        visible: divProgress > 0.001
                        opacity: divProgress

                        Connections {
                            target: containerRoot.dockRoot
                            function onDiv1CountChanged() {
                                if (containerRoot.dockRoot.div1Count === 0 && hDiv1Divider.divProgress > 0.001) {
                                    hDiv1Divider.frozenCloseDivW = hDiv1Divider.liveDivW
                                    hDiv1Divider.useFrozenCloseDiv = true
                                } else if (containerRoot.dockRoot.div1Count > 0) {
                                    hDiv1Divider.useFrozenCloseDiv = false
                                }
                            }
                        }
                        onDivProgressChanged: {
                            if (divProgress <= 0.001 && containerRoot.dockRoot.div1Count === 0) {
                                useFrozenCloseDiv = false
                            }
                        }

                        Behavior on divProgress {
                            id: hDiv1DivBehavior
                            enabled: containerRoot.dockRoot.liveAnimationProfile !== 3
                                     && !(containerRoot.dockRoot.settingsWin && containerRoot.dockRoot.settingsWin.visible)
                            NumberAnimation {
                                id: hDiv1DivAnim
                                readonly property bool opening: hDiv1DivBehavior.targetValue > 0.5
                                duration: containerRoot.dockRoot.animationDuration(opening ? DockConstants.dockSlotOpenDurationMs : DockConstants.dockSlotCloseDurationMs)
                                easing.type: Easing.Bezier
                                easing.bezierCurve: opening ? DockConstants.dockSlotOpenBezier : DockConstants.dockSlotCloseBezier
                            }
                        }

                        Rectangle {
                            width: Math.max(2, Math.round(2 * containerRoot.dockRoot.liveScaleFactor))
                            height: mainRow.height * DockConstants.dividerLineHeightRatio
                            color: containerRoot.dockRoot.themeColors.divider
                            x: hDiv1Divider.divGapW + ((hDiv1Divider.divBodyW - width) * 0.5)
                            anchors.verticalCenter: parent.verticalCenter
                            radius: 1
                            antialiasing: true
                        }
                    }

                    Repeater {
                        model: containerRoot.dockRoot.dynamicModel
                        delegate: DockIconDelegate { dock: containerRoot.dockRoot }
                    }
                }

                // Divisória única da zona direita (estilo macOS): [Apps] | [Downloads/Pilhas] [Miniaturas] [Lixeira]
                Item {
                    width: containerRoot.dockRoot.div2Count > 0 ? containerRoot.dockRoot.baseSpacing : 0
                    height: 1
                    visible: width > 0
                }

                Item {
                    id: hDiv2Divider
                    width: containerRoot.dockRoot.div2Count > 0
                           ? containerRoot.dividerWaveSpan(containerRoot.dockRoot.leftMinOffsetPx
                                 + ((containerRoot.dockRoot.launcherModel.count + containerRoot.dockRoot.appModel.count + containerRoot.dockRoot.animatedDynamicCount) * containerRoot.dockRoot.baseStride)
                                 + (containerRoot.dockRoot.animatedDiv1Count * containerRoot.dockRoot.dividerStride))
                           : 0
                    height: mainRow.height
                    visible: containerRoot.dockRoot.div2Count > 0

                    Rectangle {
                        width: Math.max(2, Math.round(2 * containerRoot.dockRoot.liveScaleFactor))
                        height: mainRow.height * DockConstants.dividerLineHeightRatio
                        color: containerRoot.dockRoot.themeColors.divider
                        anchors.centerIn: parent
                        radius: 1
                        antialiasing: true
                    }
                }

                Item {
                    width: containerRoot.dockRoot.systemPreMinCount > 0 ? containerRoot.dockRoot.baseSpacing : 0
                    height: 1
                    visible: width > 0
                }

                // Pastas (Transferências, Pilhas de Pasta) e widgets antes das miniaturas (estilo macOS)
                Row {
                    id: hSystemPreRow
                    height: mainRow.height
                    spacing: containerRoot.dockRoot.baseSpacing
                    visible: containerRoot.dockRoot.systemPreMinCount > 0

                    Repeater {
                        model: containerRoot.dockRoot.systemModel
                        delegate: Loader {
                            id: hSysPreLoader
                            required property int index
                            required property var model
                            active: !containerRoot.dockRoot.isTrashSystemEntry(model)
                            visible: active
                            height: mainRow.height
                            sourceComponent: DockIconDelegate {
                                dock: containerRoot.dockRoot
                                index: hSysPreLoader.index
                                model: hSysPreLoader.model
                            }
                        }
                    }
                }

                // Zona direita de janelas minimizadas (entre Downloads e Lixeira): spacing 0 para abrir/fechar desde 0.0 px.
                Row {
                    id: hRightMinZone
                    height: mainRow.height
                    spacing: 0

                    Item {
                        id: hRightMinDiv
                        property real divProgress: containerRoot.dockRoot.rightMinDivCount > 0 ? 1.0 : 0.0
                        readonly property real logicalPos: containerRoot.dockRoot.leftMinOffsetPx
                              + ((containerRoot.dockRoot.launcherModel.count + containerRoot.dockRoot.appModel.count + containerRoot.dockRoot.animatedDynamicCount) * containerRoot.dockRoot.baseStride)
                              + (containerRoot.dockRoot.animatedDiv1Count * containerRoot.dockRoot.dividerStride)
                        readonly property real liveDivW: containerRoot.dividerWaveSpan(logicalPos)
                        property real frozenCloseDivW: 0
                        property bool useFrozenCloseDiv: false
                        readonly property real effectiveDivW: useFrozenCloseDiv ? frozenCloseDivW : liveDivW
                        readonly property real divGapW: containerRoot.dockRoot.baseSpacing * divProgress
                        readonly property real divBodyW: effectiveDivW * divProgress
                        width: divGapW + divBodyW
                        height: mainRow.height
                        visible: divProgress > 0.001
                        opacity: divProgress

                        Connections {
                            target: containerRoot.dockRoot
                            function onRightMinDivCountChanged() {
                                if (containerRoot.dockRoot.rightMinDivCount === 0 && hRightMinDiv.divProgress > 0.001) {
                                    hRightMinDiv.frozenCloseDivW = hRightMinDiv.liveDivW
                                    hRightMinDiv.useFrozenCloseDiv = true
                                } else if (containerRoot.dockRoot.rightMinDivCount > 0) {
                                    hRightMinDiv.useFrozenCloseDiv = false
                                }
                            }
                        }
                        onDivProgressChanged: {
                            if (divProgress <= 0.001 && containerRoot.dockRoot.rightMinDivCount === 0) {
                                useFrozenCloseDiv = false
                            }
                        }

                        Behavior on divProgress {
                            id: hRightMinDivBehavior
                            enabled: containerRoot.dockRoot.liveAnimationProfile !== 3
                                     && !(containerRoot.dockRoot.settingsWin && containerRoot.dockRoot.settingsWin.visible)
                            NumberAnimation {
                                id: hRightMinDivAnim
                                readonly property bool opening: hRightMinDivBehavior.targetValue > 0.5
                                duration: containerRoot.dockRoot.animationDuration(opening ? DockConstants.dockSlotOpenDurationMs : DockConstants.dockSlotCloseDurationMs)
                                easing.type: Easing.Bezier
                                easing.bezierCurve: opening ? DockConstants.dockSlotOpenBezier : DockConstants.dockSlotCloseBezier
                            }
                        }

                        Rectangle {
                            width: Math.max(2, Math.round(2 * containerRoot.dockRoot.liveScaleFactor))
                            height: mainRow.height * DockConstants.dividerLineHeightRatio
                            color: containerRoot.dockRoot.themeColors.divider
                            x: hRightMinDiv.divGapW + ((hRightMinDiv.divBodyW - width) * 0.5)
                            anchors.verticalCenter: parent.verticalCenter
                            radius: 1
                            antialiasing: true
                        }
                    }

                    Repeater {
                        model: containerRoot.dockRoot.liveMinimizedWindowsPosition === 2 ? containerRoot.dockRoot.minimizedModel : null
                        delegate: DockMinimizedItemDelegate {
                            dock: containerRoot.dockRoot
                            minimizedSide: 2
                        }
                    }
                }

                Item {
                    width: containerRoot.dockRoot.systemTrashCount > 0 ? containerRoot.dockRoot.baseSpacing : 0
                    height: 1
                    visible: width > 0
                }

                // Lixeira sempre na extremidade direita (após as miniaturas minimizadas, igual ao macOS)
                Row {
                    id: hSystemTrashRow
                    height: mainRow.height
                    spacing: containerRoot.dockRoot.baseSpacing
                    visible: containerRoot.dockRoot.systemTrashCount > 0

                    Repeater {
                        model: containerRoot.dockRoot.systemModel
                        delegate: Loader {
                            id: hSysTrashLoader
                            required property int index
                            required property var model
                            active: containerRoot.dockRoot.isTrashSystemEntry(model)
                            visible: active
                            height: mainRow.height
                            sourceComponent: DockIconDelegate {
                                dock: containerRoot.dockRoot
                                index: hSysTrashLoader.index
                                model: hSysTrashLoader.model
                            }
                        }
                    }
                }
            }
        }
    }

    Loader {
        id: mainColumnLoader
        active: containerRoot.dockRoot.dockLayoutVertical
        x: dockBg.x
        y: ((containerRoot.height - height) * 0.5) + (containerRoot.dockRoot.isTaskbarMode ? 0 : Math.round(containerRoot.dockRoot.liveDockOffsetY))
        sourceComponent: Component {
            id: verticalColComp
            Column {
                id: mainColumn
                width: containerRoot.dockRoot.effectiveBarThickness
                spacing: 0

                readonly property alias div2DividerRef: vDiv2Divider
                readonly property real minimizedZonesSpan: vLeftMinZone.height + vDynamicZone.height + vRightMinZone.height
                readonly property bool minimizedDivAnimating: vLeftMinDivAnim.running || vDiv1DivAnim.running || vRightMinDivAnim.running

                Column {
                    id: vLeftMinZone
                    width: mainColumn.width
                    spacing: 0

                    Repeater {
                        model: containerRoot.dockRoot.liveMinimizedWindowsPosition === 1 ? containerRoot.dockRoot.minimizedModel : null
                        delegate: DockMinimizedItemDelegate {
                            dock: containerRoot.dockRoot
                            minimizedSide: 1
                        }
                    }

                    Item {
                        id: vLeftMinDiv
                        property real divProgress: containerRoot.dockRoot.leftMinDivCount > 0 ? 1.0 : 0.0
                        readonly property real liveDivH: containerRoot.dividerWaveSpan(containerRoot.dockRoot.animatedLeftMinCount * containerRoot.dockRoot.baseStride)
                        property real frozenCloseDivH: 0
                        property bool useFrozenCloseDiv: false
                        readonly property real effectiveDivH: useFrozenCloseDiv ? frozenCloseDivH : liveDivH
                        readonly property real divBodyH: effectiveDivH * divProgress
                        width: mainColumn.width
                        height: (effectiveDivH + containerRoot.dockRoot.baseSpacing) * divProgress
                        visible: divProgress > 0.001
                        opacity: divProgress

                        Connections {
                            target: containerRoot.dockRoot
                            function onLeftMinDivCountChanged() {
                                if (containerRoot.dockRoot.leftMinDivCount === 0 && vLeftMinDiv.divProgress > 0.001) {
                                    vLeftMinDiv.frozenCloseDivH = vLeftMinDiv.liveDivH
                                    vLeftMinDiv.useFrozenCloseDiv = true
                                } else if (containerRoot.dockRoot.leftMinDivCount > 0) {
                                    vLeftMinDiv.useFrozenCloseDiv = false
                                }
                            }
                        }
                        onDivProgressChanged: {
                            if (divProgress <= 0.001 && containerRoot.dockRoot.leftMinDivCount === 0) {
                                useFrozenCloseDiv = false
                            }
                        }

                        Behavior on divProgress {
                            id: vLeftMinDivBehavior
                            enabled: containerRoot.dockRoot.liveAnimationProfile !== 3
                                     && !(containerRoot.dockRoot.settingsWin && containerRoot.dockRoot.settingsWin.visible)
                            NumberAnimation {
                                id: vLeftMinDivAnim
                                readonly property bool opening: vLeftMinDivBehavior.targetValue > 0.5
                                duration: containerRoot.dockRoot.animationDuration(opening ? DockConstants.dockSlotOpenDurationMs : DockConstants.dockSlotCloseDurationMs)
                                easing.type: Easing.Bezier
                                easing.bezierCurve: opening ? DockConstants.dockSlotOpenBezier : DockConstants.dockSlotCloseBezier
                            }
                        }

                        Rectangle {
                            width: mainColumn.width * 0.45
                            height: Math.max(2, Math.round(2 * containerRoot.dockRoot.liveScaleFactor))
                            color: containerRoot.dockRoot.themeColors.divider
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: (vLeftMinDiv.divBodyH - height) * 0.5
                            radius: 1
                        }
                    }
                }

                Column {
                    id: vCoreAppsCol
                    width: mainColumn.width
                    spacing: containerRoot.dockRoot.baseSpacing
                    z: containerRoot.dockRoot.draggingPinnedIndex >= 0 ? 10 : 0

                    // Posição macOS Tahoe na doca vertical: 1º app (Gerenciador/Finder) → Aplicativos → demais apps.
                    Repeater {
                        model: containerRoot.dockRoot.appModel.count === 0 ? containerRoot.dockRoot.launcherModel : null
                        delegate: DockIconDelegate { dock: containerRoot.dockRoot }
                    }
                    Repeater {
                        model: containerRoot.dockRoot.appModel
                        delegate: Column {
                            id: vPinnedSlot
                            required property int index
                            required property var model
                            width: mainColumn.width
                            spacing: containerRoot.dockRoot.baseSpacing

                            DockIconDelegate {
                                dock: containerRoot.dockRoot
                                index: vPinnedSlot.index
                                model: vPinnedSlot.model
                            }
                            Repeater {
                                model: vPinnedSlot.index === 0 ? containerRoot.dockRoot.launcherModel : null
                                delegate: DockIconDelegate { dock: containerRoot.dockRoot }
                            }
                        }
                    }
                }

                Column {
                    id: vDynamicZone
                    width: mainColumn.width
                    spacing: 0

                    Item {
                        id: vDiv1Divider
                        property real divProgress: containerRoot.dockRoot.div1Count > 0 ? 1.0 : 0.0
                        readonly property real logicalPos: containerRoot.dockRoot.leftMinOffsetPx
                              + ((containerRoot.dockRoot.launcherModel.count + containerRoot.dockRoot.appModel.count) * containerRoot.dockRoot.baseStride)
                        readonly property real liveDivH: containerRoot.dividerWaveSpan(logicalPos)
                        property real frozenCloseDivH: 0
                        property bool useFrozenCloseDiv: false
                        readonly property real effectiveDivH: useFrozenCloseDiv ? frozenCloseDivH : liveDivH
                        readonly property real divGapH: containerRoot.dockRoot.baseSpacing * divProgress
                        readonly property real divBodyH: effectiveDivH * divProgress
                        width: mainColumn.width
                        height: divGapH + divBodyH
                        visible: divProgress > 0.001
                        opacity: divProgress

                        Connections {
                            target: containerRoot.dockRoot
                            function onDiv1CountChanged() {
                                if (containerRoot.dockRoot.div1Count === 0 && vDiv1Divider.divProgress > 0.001) {
                                    vDiv1Divider.frozenCloseDivH = vDiv1Divider.liveDivH
                                    vDiv1Divider.useFrozenCloseDiv = true
                                } else if (containerRoot.dockRoot.div1Count > 0) {
                                    vDiv1Divider.useFrozenCloseDiv = false
                                }
                            }
                        }
                        onDivProgressChanged: {
                            if (divProgress <= 0.001 && containerRoot.dockRoot.div1Count === 0) {
                                useFrozenCloseDiv = false
                            }
                        }

                        Behavior on divProgress {
                            id: vDiv1DivBehavior
                            enabled: containerRoot.dockRoot.liveAnimationProfile !== 3
                                     && !(containerRoot.dockRoot.settingsWin && containerRoot.dockRoot.settingsWin.visible)
                            NumberAnimation {
                                id: vDiv1DivAnim
                                readonly property bool opening: vDiv1DivBehavior.targetValue > 0.5
                                duration: containerRoot.dockRoot.animationDuration(opening ? DockConstants.dockSlotOpenDurationMs : DockConstants.dockSlotCloseDurationMs)
                                easing.type: Easing.Bezier
                                easing.bezierCurve: opening ? DockConstants.dockSlotOpenBezier : DockConstants.dockSlotCloseBezier
                            }
                        }

                        Rectangle {
                            width: mainColumn.width * 0.45
                            height: Math.max(2, Math.round(2 * containerRoot.dockRoot.liveScaleFactor))
                            color: containerRoot.dockRoot.themeColors.divider
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: vDiv1Divider.divGapH + ((vDiv1Divider.divBodyH - height) * 0.5)
                            radius: 1
                        }
                    }

                    Repeater {
                        model: containerRoot.dockRoot.dynamicModel
                        delegate: DockIconDelegate { dock: containerRoot.dockRoot }
                    }
                }

                // Divisória única da zona final na vertical (estilo macOS): [Apps] | [Downloads/Pilhas] [Miniaturas] [Lixeira]
                Item {
                    width: 1
                    height: containerRoot.dockRoot.div2Count > 0 ? containerRoot.dockRoot.baseSpacing : 0
                    visible: height > 0
                }

                Item {
                    id: vDiv2Divider
                    width: mainColumn.width
                    height: containerRoot.dockRoot.div2Count > 0
                            ? containerRoot.dividerWaveSpan(containerRoot.dockRoot.leftMinOffsetPx
                                  + ((containerRoot.dockRoot.launcherModel.count + containerRoot.dockRoot.appModel.count + containerRoot.dockRoot.animatedDynamicCount) * containerRoot.dockRoot.baseStride)
                                  + (containerRoot.dockRoot.animatedDiv1Count * containerRoot.dockRoot.dividerStride))
                            : 0
                    visible: containerRoot.dockRoot.div2Count > 0
                    Rectangle {
                        width: mainColumn.width * 0.45
                        height: Math.max(2, Math.round(2 * containerRoot.dockRoot.liveScaleFactor))
                        color: containerRoot.dockRoot.themeColors.divider
                        anchors.centerIn: parent
                        radius: 1
                    }
                }

                Item {
                    width: 1
                    height: containerRoot.dockRoot.systemPreMinCount > 0 ? containerRoot.dockRoot.baseSpacing : 0
                    visible: height > 0
                }

                Column {
                    id: vSystemPreCol
                    width: mainColumn.width
                    spacing: containerRoot.dockRoot.baseSpacing
                    visible: containerRoot.dockRoot.systemPreMinCount > 0

                    Repeater {
                        model: containerRoot.dockRoot.systemModel
                        delegate: Loader {
                            id: vSysPreLoader
                            required property int index
                            required property var model
                            active: !containerRoot.dockRoot.isTrashSystemEntry(model)
                            visible: active
                            width: mainColumn.width
                            sourceComponent: DockIconDelegate {
                                dock: containerRoot.dockRoot
                                index: vSysPreLoader.index
                                model: vSysPreLoader.model
                            }
                        }
                    }
                }

                Column {
                    id: vRightMinZone
                    width: mainColumn.width
                    spacing: 0

                    Item {
                        id: vRightMinDiv
                        property real divProgress: containerRoot.dockRoot.rightMinDivCount > 0 ? 1.0 : 0.0
                        readonly property real logicalPos: containerRoot.dockRoot.leftMinOffsetPx
                              + ((containerRoot.dockRoot.launcherModel.count + containerRoot.dockRoot.appModel.count + containerRoot.dockRoot.animatedDynamicCount) * containerRoot.dockRoot.baseStride)
                              + (containerRoot.dockRoot.animatedDiv1Count * containerRoot.dockRoot.dividerStride)
                        readonly property real liveDivH: containerRoot.dividerWaveSpan(logicalPos)
                        property real frozenCloseDivH: 0
                        property bool useFrozenCloseDiv: false
                        readonly property real effectiveDivH: useFrozenCloseDiv ? frozenCloseDivH : liveDivH
                        readonly property real divGapH: containerRoot.dockRoot.baseSpacing * divProgress
                        readonly property real divBodyH: effectiveDivH * divProgress
                        width: mainColumn.width
                        height: divGapH + divBodyH
                        visible: divProgress > 0.001
                        opacity: divProgress

                        Connections {
                            target: containerRoot.dockRoot
                            function onRightMinDivCountChanged() {
                                if (containerRoot.dockRoot.rightMinDivCount === 0 && vRightMinDiv.divProgress > 0.001) {
                                    vRightMinDiv.frozenCloseDivH = vRightMinDiv.liveDivH
                                    vRightMinDiv.useFrozenCloseDiv = true
                                } else if (containerRoot.dockRoot.rightMinDivCount > 0) {
                                    vRightMinDiv.useFrozenCloseDiv = false
                                }
                            }
                        }
                        onDivProgressChanged: {
                            if (divProgress <= 0.001 && containerRoot.dockRoot.rightMinDivCount === 0) {
                                useFrozenCloseDiv = false
                            }
                        }

                        Behavior on divProgress {
                            id: vRightMinDivBehavior
                            enabled: containerRoot.dockRoot.liveAnimationProfile !== 3
                                     && !(containerRoot.dockRoot.settingsWin && containerRoot.dockRoot.settingsWin.visible)
                            NumberAnimation {
                                id: vRightMinDivAnim
                                readonly property bool opening: vRightMinDivBehavior.targetValue > 0.5
                                duration: containerRoot.dockRoot.animationDuration(opening ? DockConstants.dockSlotOpenDurationMs : DockConstants.dockSlotCloseDurationMs)
                                easing.type: Easing.Bezier
                                easing.bezierCurve: opening ? DockConstants.dockSlotOpenBezier : DockConstants.dockSlotCloseBezier
                            }
                        }

                        Rectangle {
                            width: mainColumn.width * 0.45
                            height: Math.max(2, Math.round(2 * containerRoot.dockRoot.liveScaleFactor))
                            color: containerRoot.dockRoot.themeColors.divider
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: vRightMinDiv.divGapH + ((vRightMinDiv.divBodyH - height) * 0.5)
                            radius: 1
                        }
                    }

                    Repeater {
                        model: containerRoot.dockRoot.liveMinimizedWindowsPosition === 2 ? containerRoot.dockRoot.minimizedModel : null
                        delegate: DockMinimizedItemDelegate {
                            dock: containerRoot.dockRoot
                            minimizedSide: 2
                        }
                    }
                }

                Item {
                    width: 1
                    height: containerRoot.dockRoot.systemTrashCount > 0 ? containerRoot.dockRoot.baseSpacing : 0
                    visible: height > 0
                }

                Column {
                    id: vSystemTrashCol
                    width: mainColumn.width
                    spacing: containerRoot.dockRoot.baseSpacing
                    visible: containerRoot.dockRoot.systemTrashCount > 0

                    Repeater {
                        model: containerRoot.dockRoot.systemModel
                        delegate: Loader {
                            id: vSysTrashLoader
                            required property int index
                            required property var model
                            active: containerRoot.dockRoot.isTrashSystemEntry(model)
                            visible: active
                            width: mainColumn.width
                            sourceComponent: DockIconDelegate {
                                dock: containerRoot.dockRoot
                                index: vSysTrashLoader.index
                                model: vSysTrashLoader.model
                            }
                        }
                    }
                }
            }
        }
    }

    DockOverlayLayer {
        id: overlayLayer
        anchors.fill: parent
        dock: containerRoot.dockRoot
        dockEdge: containerRoot.dockRoot.liveDockEdge
        scaleFactor: containerRoot.dockRoot.liveScaleFactor
        themeColors: containerRoot.dockRoot.themeColors
        accentFocus: containerRoot.dockRoot.accentFocus
        accentIdle: containerRoot.dockRoot.accentIdle
        contextMenuOpen: containerRoot.dockRoot.dockContextMenuOpen
        bgX: dockBg.x
        bgY: dockBg.y
        bgW: dockBg.width
        bgH: dockBg.height
    }
}
