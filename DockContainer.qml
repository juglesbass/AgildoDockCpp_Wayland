import QtQuick 2.15
import QtQuick.Layouts 1.15

Item {
    id: containerRoot

    required property var dockRoot

    readonly property var mainRowRef: mainRowLoader.item
    readonly property var mainColumnRef: mainColumnLoader.item
    readonly property alias dockBgRef: dockBg
    readonly property alias overlayLayerRef: overlayLayer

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

    // Expande as divisórias proporcionalmente com a mesma curva cos² dos ícones,
    // evitando "afundamento" da largura total da fila ao atravessar separadores.
    function dividerWaveSpan(logicalStart) {
        var d = containerRoot.dockRoot
        var baseW = d.dividerWidth
        var effAmp = Math.max(0.0, Math.min(1.0, d.waveAmplitude * d.liveWaveIntensity))
        if (effAmp === 0.0 || d.baseMinSize <= 0) {
            return baseW
        }
        var maxSize = Math.max(d.liveMinIconSize, d.liveMaxIconSize) * d.liveScaleFactor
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
            return
        }
        if (!force && (containerRoot.dockRoot.waveBlurAnimating || containerRoot.dockRoot.rowSpanAnimating)) {
            return
        }
        if (typeof taskBackend === "undefined" || !taskBackend) {
            return
        }
        var sz = Math.max(36, Math.round(containerRoot.dockRoot.baseMinSize))
        var bgPt = dockBg.mapToItem(null, 0, 0)
        var sysSpan = (containerRoot.dockRoot.systemModel.count * containerRoot.dockRoot.baseStride)
            + (containerRoot.dockRoot.div2Count * containerRoot.dockRoot.dividerStride)

        if (containerRoot.dockRoot.dockLayoutVertical) {
            var vX = Math.round(bgPt.x + (dockBg.width - sz) * 0.5)
            var vY = containerRoot.dockRoot.liveMinimizedWindowsPosition === 1
                ? Math.round(bgPt.y + 12 * containerRoot.dockRoot.liveScaleFactor)
                : Math.round(bgPt.y + dockBg.height - sysSpan - sz)
            taskBackend.reportMinimizedZoneFallbackGeometry(vX, Math.max(0, vY), sz, sz)
        } else {
            var hY = Math.round(bgPt.y + (dockBg.height - sz) * 0.5)
            var hX = containerRoot.dockRoot.liveMinimizedWindowsPosition === 1
                ? Math.round(bgPt.x + 12 * containerRoot.dockRoot.liveScaleFactor)
                : Math.round(bgPt.x + dockBg.width - sysSpan - sz - 8 * containerRoot.dockRoot.liveScaleFactor)
            taskBackend.reportMinimizedZoneFallbackGeometry(Math.max(0, hX), Math.max(0, hY), sz, sz)
        }
    }

    anchors.fill: parent
    opacity: 0.0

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

    property real dockSlidePixels: dockRoot.dockRetracted ? dockRoot.dockRetractSlidePixels : 0
    Behavior on dockSlidePixels {
        id: dockSlideBehavior
        enabled: typeof settingsWin !== "undefined" && settingsWin ? !settingsWin.visible : true
        NumberAnimation {
            id: dockSlideAnim

            // A direccao sai do targetValue do proprio Behavior, NAO de
            // dockRoot.dockRetracted.
            //
            // O dockRetracted muda no mesmo instante em que a animacao
            // arranca, e a ordem entre a reavaliacao do binding do easing e o
            // arranque nao e' garantida. Na pratica a SUBIDA apanhava a curva
            // de saida (easeInCubic: arranque lento, depois acelera), o que se
            // sentia como um atraso seguido de solavanco.
            //
            // O targetValue ja' esta' correcto quando a animacao arranca:
            // > 0 significa que a doca vai para fora de campo (recolher).
            readonly property bool retracting: dockSlideBehavior.targetValue > 0

            duration: DockTheme.slideDuration(dockRoot.liveAnimationProfile, retracting)
            easing.type: DockTheme.slideEasingType(dockRoot.liveAnimationProfile)
            easing.overshoot: DockTheme.slideEasingOvershoot(dockRoot.liveAnimationProfile)
            easing.bezierCurve: DockTheme.slideBezier(retracting)
            onRunningChanged: {
                if (!running) {
                    // A doca terminou de deslizar: so' agora a superficie pode
                    // encolher para a faixa de espreita, sem cortar a animacao.
                    dockRoot.dockSurfaceRetracted = dockRoot.dockRetracted
                    dockBg.syncBlurAfterStyleChange()
                }
            }
        }
    }
    transform: Translate {
        x: dockRoot.liveDockEdge === 2 ? -containerRoot.dockSlidePixels : (dockRoot.liveDockEdge === 3 ? containerRoot.dockSlidePixels : 0)
        y: dockRoot.liveDockEdge === 1 ? -containerRoot.dockSlidePixels : (dockRoot.liveDockEdge === 0 ? containerRoot.dockSlidePixels : 0)
    }

    onDockSlidePixelsChanged: {
        if (!dockSlideAnim.running) {
            // Sem animacao (perfil "sem animacao", ou mudanca instantanea): o
            // onRunningChanged acima nunca dispara, entao sincronizamos aqui.
            dockRoot.dockSurfaceRetracted = dockRoot.dockRetracted
            dockBg.syncBlurAfterStyleChange()
        }
    }

    property real startupOffsetY: (dockRoot.liveAnimationProfile === 3)
        ? 0
        : Math.round((dockRoot.dockBarHeightPx + dockRoot.liveDockMargin + 12) * dockRoot.liveScaleFactor)
    property bool startupAnimating: startupOffsetY > 0.5

    onStartupOffsetYChanged: {
        dockBg.updateBlurNative(true)
    }

    Component.onCompleted: {
        if (dockRoot.liveAnimationProfile === 3) {
            opacity = 1.0
            startupOffsetY = 0
            startupAnimating = false
            dockBg.syncBlurAfterStyleChange()
        } else {
            startupAnimating = true
            startupAnim.start()
        }
    }

    Timer {
        id: blurStartupSettleTimer
        interval: DockConstants.blurStartupSettleDelayMs
        repeat: false
        onTriggered: dockBg.syncBlurAfterStyleChange()
    }

    ParallelAnimation {
        id: startupAnim
        NumberAnimation {
            target: containerRoot
            property: "opacity"
            from: 0.0
            to: 1.0
            duration: 240
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: containerRoot
            property: "startupOffsetY"
            to: 0
            duration: 460
            easing.type: Easing.Bezier
            // Curva easeOutQuint contínua (sem overshoot do OutBack que fazia o blur e a lente piscarem).
            easing.bezierCurve: DockConstants.dockSlideSmoothBezier
        }
        onFinished: {
            containerRoot.startupAnimating = false
            dockBg.syncBlurAfterStyleChange()
            blurStartupSettleTimer.restart()
        }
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
        id: mainRowLoader
        active: !containerRoot.dockRoot.dockLayoutVertical
        anchors.horizontalCenter: dockBg.horizontalCenter
        anchors.bottom: containerRoot.dockRoot.liveDockEdge === 0 ? dockBg.bottom : undefined
        anchors.top: containerRoot.dockRoot.liveDockEdge === 1 ? dockBg.top : undefined
        sourceComponent: Component {
            id: horizontalRowComp
            Row {
                id: mainRow
                height: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor)
                spacing: containerRoot.dockRoot.baseSpacing

                readonly property alias div2DividerRef: hDiv2Divider

                Repeater {
                    model: containerRoot.dockRoot.liveMinimizedWindowsPosition === 1 ? containerRoot.dockRoot.minimizedModel : null
                    delegate: DockMinimizedItemDelegate { dock: containerRoot.dockRoot }
                }

                Item {
                    width: containerRoot.dockRoot.leftMinDivCount > 0
                           ? containerRoot.dividerWaveSpan(containerRoot.dockRoot.leftMinCount * containerRoot.dockRoot.baseStride)
                           : 0
                    height: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor)
                    visible: width > 0.5
                    opacity: containerRoot.dockRoot.leftMinDivCount > 0 ? 1.0 : 0.0

                    Behavior on width {
                        enabled: containerRoot.dockRoot.waveAmplitude <= 0.01
                        NumberAnimation { duration: containerRoot.dockRoot.animationDuration(260); easing.type: Easing.OutCubic }
                    }
                    Behavior on opacity {
                        NumberAnimation { duration: containerRoot.dockRoot.animationDuration(200); easing.type: Easing.OutCubic }
                    }

                    Rectangle {
                        width: Math.max(2, Math.round(2 * containerRoot.dockRoot.liveScaleFactor))
                        height: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor) * DockConstants.dividerLineHeightRatio
                        color: containerRoot.dockRoot.themeColors.divider
                        anchors.centerIn: parent
                        radius: 1
                        antialiasing: true
                    }
                }

                Repeater {
                    model: containerRoot.dockRoot.launcherModel
                    delegate: DockIconDelegate { dock: containerRoot.dockRoot }
                }
                Repeater {
                    model: containerRoot.dockRoot.appModel
                    delegate: DockIconDelegate { dock: containerRoot.dockRoot }
                }

                Item {
                    width: containerRoot.dockRoot.div1Count > 0
                           ? containerRoot.dividerWaveSpan(containerRoot.dockRoot.leftMinOffsetPx + ((containerRoot.dockRoot.launcherModel.count + containerRoot.dockRoot.appModel.count) * containerRoot.dockRoot.baseStride))
                           : 0
                    height: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor)
                    visible: containerRoot.dockRoot.div1Count > 0

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true

                        anchors.topMargin: -containerRoot.dockRoot.dividerExtraHitArea
                        anchors.bottomMargin: -DockConstants.dividerHitBottomMarginPx

                        function updateLogicalMouse(mx) {
                            if (mx === undefined || isNaN(mx) || width <= 0) return
                            if (containerRoot.dockRoot.dockHovered || containerRoot.dockRoot.waveAmplitude > 0.02) return
                            var logicalStart = containerRoot.dockRoot.leftMinOffsetPx + ((containerRoot.dockRoot.launcherModel.count + containerRoot.dockRoot.appModel.count) * containerRoot.dockRoot.baseStride) - (containerRoot.dockRoot.baseSpacing / 2)
                            containerRoot.dockRoot.setWaveAnchorLogicalX(logicalStart + ((mx / width) * (containerRoot.dockRoot.dividerWidth + containerRoot.dockRoot.baseSpacing)))
                        }
                        onPositionChanged: { updateLogicalMouse(mouseX) }
                        onEntered: { updateLogicalMouse(mouseX) }
                    }

                    Rectangle {
                        width: Math.max(2, Math.round(2 * containerRoot.dockRoot.liveScaleFactor))
                        height: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor) * DockConstants.dividerLineHeightRatio
                        color: containerRoot.dockRoot.themeColors.divider
                        anchors.centerIn: parent
                        radius: 1
                        antialiasing: true
                    }
                }

                Repeater {
                    model: containerRoot.dockRoot.dynamicModel
                    delegate: DockIconDelegate { dock: containerRoot.dockRoot }
                }

                Item {
                    width: containerRoot.dockRoot.rightMinDivCount > 0
                           ? containerRoot.dividerWaveSpan(containerRoot.dockRoot.leftMinOffsetPx
                                 + ((containerRoot.dockRoot.launcherModel.count + containerRoot.dockRoot.appModel.count + containerRoot.dockRoot.dynamicModel.count) * containerRoot.dockRoot.baseStride)
                                 + (containerRoot.dockRoot.div1Count * containerRoot.dockRoot.dividerStride))
                           : 0
                    height: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor)
                    visible: width > 0.5
                    opacity: containerRoot.dockRoot.rightMinDivCount > 0 ? 1.0 : 0.0

                    Behavior on width {
                        enabled: containerRoot.dockRoot.waveAmplitude <= 0.01
                        NumberAnimation { duration: containerRoot.dockRoot.animationDuration(260); easing.type: Easing.OutCubic }
                    }
                    Behavior on opacity {
                        NumberAnimation { duration: containerRoot.dockRoot.animationDuration(200); easing.type: Easing.OutCubic }
                    }

                    Rectangle {
                        width: Math.max(2, Math.round(2 * containerRoot.dockRoot.liveScaleFactor))
                        height: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor) * DockConstants.dividerLineHeightRatio
                        color: containerRoot.dockRoot.themeColors.divider
                        anchors.centerIn: parent
                        radius: 1
                        antialiasing: true
                    }
                }

                Repeater {
                    model: containerRoot.dockRoot.liveMinimizedWindowsPosition === 2 ? containerRoot.dockRoot.minimizedModel : null
                    delegate: DockMinimizedItemDelegate { dock: containerRoot.dockRoot }
                }

                Item {
                    id: hDiv2Divider
                    width: containerRoot.dockRoot.div2Count > 0
                           ? containerRoot.dividerWaveSpan(containerRoot.dockRoot.leftMinOffsetPx
                                 + ((containerRoot.dockRoot.launcherModel.count + containerRoot.dockRoot.appModel.count + containerRoot.dockRoot.dynamicModel.count + containerRoot.dockRoot.rightMinCount) * containerRoot.dockRoot.baseStride)
                                 + ((containerRoot.dockRoot.div1Count + containerRoot.dockRoot.rightMinDivCount) * containerRoot.dockRoot.dividerStride))
                           : 0
                    height: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor)
                    visible: containerRoot.dockRoot.div2Count > 0

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true

                        anchors.topMargin: -containerRoot.dockRoot.dividerExtraHitArea
                        anchors.bottomMargin: -DockConstants.dividerHitBottomMarginPx

                        function updateLogicalMouse(mx) {
                            if (mx === undefined || isNaN(mx) || width <= 0) return
                            if (containerRoot.dockRoot.dockHovered || containerRoot.dockRoot.waveAmplitude > 0.02) return
                            var prevCount = containerRoot.dockRoot.launcherModel.count + containerRoot.dockRoot.appModel.count + containerRoot.dockRoot.dynamicModel.count + containerRoot.dockRoot.rightMinCount
                            var logicalStart = containerRoot.dockRoot.leftMinOffsetPx + (prevCount * containerRoot.dockRoot.baseStride) + ((containerRoot.dockRoot.div1Count + containerRoot.dockRoot.rightMinDivCount) * containerRoot.dockRoot.dividerStride) - (containerRoot.dockRoot.baseSpacing / 2)
                            containerRoot.dockRoot.setWaveAnchorLogicalX(logicalStart + ((mx / width) * (containerRoot.dockRoot.dividerWidth + containerRoot.dockRoot.baseSpacing)))
                        }
                        onPositionChanged: { updateLogicalMouse(mouseX) }
                        onEntered: { updateLogicalMouse(mouseX) }
                    }

                    Rectangle {
                        width: Math.max(2, Math.round(2 * containerRoot.dockRoot.liveScaleFactor))
                        height: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor) * DockConstants.dividerLineHeightRatio
                        color: containerRoot.dockRoot.themeColors.divider
                        anchors.centerIn: parent
                        radius: 1
                        antialiasing: true
                    }
                }

                Repeater {
                    model: containerRoot.dockRoot.systemModel
                    delegate: DockIconDelegate { dock: containerRoot.dockRoot }
                }
            }
        }
    }

    Loader {
        id: mainColumnLoader
        active: containerRoot.dockRoot.dockLayoutVertical
        anchors.verticalCenter: dockBg.verticalCenter
        anchors.left: containerRoot.dockRoot.liveDockEdge === 2 ? dockBg.left : undefined
        anchors.right: containerRoot.dockRoot.liveDockEdge === 3 ? dockBg.right : undefined
        sourceComponent: Component {
            id: verticalColComp
            Column {
                id: mainColumn
                width: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor)
                spacing: containerRoot.dockRoot.baseSpacing

                readonly property alias div2DividerRef: vDiv2Divider

                Repeater {
                    model: containerRoot.dockRoot.liveMinimizedWindowsPosition === 1 ? containerRoot.dockRoot.minimizedModel : null
                    delegate: DockMinimizedItemDelegate { dock: containerRoot.dockRoot }
                }

                Item {
                    width: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor)
                    height: containerRoot.dockRoot.leftMinDivCount > 0
                            ? containerRoot.dividerWaveSpan(containerRoot.dockRoot.leftMinCount * containerRoot.dockRoot.baseStride)
                            : 0
                    visible: containerRoot.dockRoot.leftMinDivCount > 0
                    Rectangle {
                        width: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor) * 0.45
                        height: Math.max(2, Math.round(2 * containerRoot.dockRoot.liveScaleFactor))
                        color: containerRoot.dockRoot.themeColors.divider
                        anchors.centerIn: parent
                        radius: 1
                    }
                }

                Repeater {
                    model: containerRoot.dockRoot.launcherModel
                    delegate: DockIconDelegate { dock: containerRoot.dockRoot }
                }
                Repeater {
                    model: containerRoot.dockRoot.appModel
                    delegate: DockIconDelegate { dock: containerRoot.dockRoot }
                }

                Item {
                    width: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor)
                    height: containerRoot.dockRoot.div1Count > 0
                            ? containerRoot.dividerWaveSpan(containerRoot.dockRoot.leftMinOffsetPx + ((containerRoot.dockRoot.launcherModel.count + containerRoot.dockRoot.appModel.count) * containerRoot.dockRoot.baseStride))
                            : 0
                    visible: containerRoot.dockRoot.div1Count > 0
                    Rectangle {
                        width: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor) * 0.45
                        height: Math.max(2, Math.round(2 * containerRoot.dockRoot.liveScaleFactor))
                        color: containerRoot.dockRoot.themeColors.divider
                        anchors.centerIn: parent
                        radius: 1
                    }
                }

                Repeater {
                    model: containerRoot.dockRoot.dynamicModel
                    delegate: DockIconDelegate { dock: containerRoot.dockRoot }
                }

                Item {
                    width: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor)
                    height: containerRoot.dockRoot.rightMinDivCount > 0
                            ? containerRoot.dividerWaveSpan(containerRoot.dockRoot.leftMinOffsetPx
                                  + ((containerRoot.dockRoot.launcherModel.count + containerRoot.dockRoot.appModel.count + containerRoot.dockRoot.dynamicModel.count) * containerRoot.dockRoot.baseStride)
                                  + (containerRoot.dockRoot.div1Count * containerRoot.dockRoot.dividerStride))
                            : 0
                    visible: containerRoot.dockRoot.rightMinDivCount > 0
                    Rectangle {
                        width: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor) * 0.45
                        height: Math.max(2, Math.round(2 * containerRoot.dockRoot.liveScaleFactor))
                        color: containerRoot.dockRoot.themeColors.divider
                        anchors.centerIn: parent
                        radius: 1
                    }
                }

                Repeater {
                    model: containerRoot.dockRoot.liveMinimizedWindowsPosition === 2 ? containerRoot.dockRoot.minimizedModel : null
                    delegate: DockMinimizedItemDelegate { dock: containerRoot.dockRoot }
                }

                Item {
                    id: vDiv2Divider
                    width: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor)
                    height: containerRoot.dockRoot.div2Count > 0
                            ? containerRoot.dividerWaveSpan(containerRoot.dockRoot.leftMinOffsetPx
                                  + ((containerRoot.dockRoot.launcherModel.count + containerRoot.dockRoot.appModel.count + containerRoot.dockRoot.dynamicModel.count + containerRoot.dockRoot.rightMinCount) * containerRoot.dockRoot.baseStride)
                                  + ((containerRoot.dockRoot.div1Count + containerRoot.dockRoot.rightMinDivCount) * containerRoot.dockRoot.dividerStride))
                            : 0
                    visible: containerRoot.dockRoot.div2Count > 0
                    Rectangle {
                        width: Math.round(containerRoot.dockRoot.dockBarHeightPx * containerRoot.dockRoot.liveScaleFactor) * 0.45
                        height: Math.max(2, Math.round(2 * containerRoot.dockRoot.liveScaleFactor))
                        color: containerRoot.dockRoot.themeColors.divider
                        anchors.centerIn: parent
                        radius: 1
                    }
                }

                Repeater {
                    model: containerRoot.dockRoot.systemModel
                    delegate: DockIconDelegate { dock: containerRoot.dockRoot }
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
