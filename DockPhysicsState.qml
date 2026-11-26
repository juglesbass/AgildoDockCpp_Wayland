import QtQuick

// Componente encarregado do estado de física da onda, rastreamento do ponteiro e auto-hide.
QtObject {
    id: physicsRoot

    required property var dockRoot
    required property var globalHover

    property real dockMouseX: -1000
    property real dockMouseY: -1000
    property bool isDraggingOverDock: false
    // Alvo cru do ponteiro, em coordenadas logicas da fila de icones.
    property real rawLogicalX: -1000
    // Valor filtrado: e' este que desenha o pico da onda.
    property real logicalMouseX: -1000

    property bool dockRetracted: false
    property bool dockAutoHideLatched: false

    readonly property bool pureAutoHideMode: dockRoot.liveBehaviorAutoHide && !dockRoot.liveBehaviorDodgeWindows
    readonly property bool dodgeMaximizedMode: dockRoot.liveBehaviorAutoHide && dockRoot.liveBehaviorDodgeWindows
    readonly property bool dodgeActiveWindowMode: !dockRoot.liveBehaviorAutoHide && dockRoot.liveBehaviorDodgeWindows

    property real waveAmplitude: 0.0
    property bool waveCollapseArmed: false
    readonly property bool waveBlurAnimating: waveAmpAnim.running || waveCollapseTimer.running || waveCollapseArmed
    readonly property alias waveAmpAnim: waveAmpAnim

    onWaveBlurAnimatingChanged: {
        if (typeof taskBackend !== "undefined" && taskBackend) {
            taskBackend.setDockWaveAnimating(waveBlurAnimating)
        }
    }

    Behavior on waveAmplitude {
        NumberAnimation {
            id: waveAmpAnim
            duration: dockRoot.liveWaveInertia === 0
                      ? DockConstants.waveAmpFastDurationMs
                      : (dockRoot.liveWaveInertia === 2
                         ? DockConstants.waveAmpButteryDurationMs
                         : DockConstants.waveAmpSmoothDurationMs)
            easing.type: Easing.OutCubic
            onRunningChanged: {
                if (running)
                    physicsRoot.waveCollapseArmed = false
                else if (!physicsRoot.dockHovered && physicsRoot.waveAmplitude < DockConstants.waveAmplitudeCutoff)
                    physicsRoot.waveCollapseArmed = false
            }
        }
    }

    // Constante de tempo do filtro, por perfil de inercia. 0 = sem filtro
    // (perfil Rapida/macOS, que segue o ponteiro de imediato).
    readonly property int waveTauMs: dockRoot.liveWaveInertia === 0
        ? 0
        : (dockRoot.liveWaveInertia === 2
           ? DockConstants.waveInertiaButteryTauMs
           : DockConstants.waveInertiaSmoothTauMs)

    readonly property bool waveFollowSettled:
        Math.abs(rawLogicalX - logicalMouseX) <= DockConstants.waveSnapThresholdPx

    // Relogio da onda: corre so' enquanto ha' distancia para percorrer.
    //
    // O filtro vive aqui, e nao no tratador de eventos do ponteiro, para que a
    // velocidade da onda dependa do tempo e nao da quantidade de eventos que o
    // mouse mandou. E para quando assenta: com a doca parada nao fica a pedir
    // quadros ao compositor.
    property var waveFollowClock: FrameAnimation {
        running: physicsRoot.waveTauMs > 0
                 && physicsRoot.dockHovered
                 && !physicsRoot.waveFollowSettled
                 && physicsRoot.rawLogicalX > DockConstants.mouseInitializedThreshold
                 && physicsRoot.logicalMouseX > DockConstants.mouseInitializedThreshold

        onTriggered: {
            // frameTime limitado: um engasgo (troca de area de trabalho, GC)
            // nao deve teletransportar a onda para o cursor.
            var dt = Math.min(frameTime, 0.05) * 1000.0
            var k = 1.0 - Math.exp(-dt / physicsRoot.waveTauMs)
            var next = physicsRoot.logicalMouseX
                     + (physicsRoot.rawLogicalX - physicsRoot.logicalMouseX) * k
            if (Math.abs(physicsRoot.rawLogicalX - next) <= DockConstants.waveSnapThresholdPx) {
                next = physicsRoot.rawLogicalX
            }
            physicsRoot.logicalMouseX = next
        }
    }

    property bool dockHovered: {
        if (!globalHover.hovered && !isDraggingOverDock) return false
        if (physicsRoot.dockRetracted) return false

        var maxIcon = Math.max(dockRoot.liveMinIconSize, dockRoot.liveMaxIconSize) * dockRoot.liveScaleFactor
        var waveExtra = dockRoot.wavePeakDeltaPx * DockConstants.waveHoverSpanFactor * dockRoot.liveScaleFactor * dockRoot.liveWaveIntensity
        var hoverSpan = dockRoot.baseRowWidth + (DockConstants.dockHoverPaddingPx * dockRoot.liveScaleFactor) + waveExtra

        if (dockRoot.dockLayoutVertical) {
            var safeHitX = dockRoot.liveDockEdge === 2
                ? (maxIcon + DockConstants.dockHoverMarginPx)
                : (dockRoot.width - (maxIcon + DockConstants.dockHoverMarginPx))
            var dockTop = (dockRoot.height / 2) - (hoverSpan / 2)
            var dockBottom = dockTop + hoverSpan
            if (dockRoot.liveDockEdge === 2) {
                return (dockMouseX < safeHitX) && (dockMouseY >= dockTop) && (dockMouseY <= dockBottom)
            }
            return (dockMouseX > safeHitX) && (dockMouseY >= dockTop) && (dockMouseY <= dockBottom)
        }

        var safeHitY = dockRoot.height - (maxIcon + DockConstants.dockHoverMarginPx)
        if (dockRoot.liveDockEdge === 1) {
            safeHitY = maxIcon + DockConstants.dockHoverMarginPx
        }
        var dockLeft = (dockRoot.width / 2) - (hoverSpan / 2)
        var dockRight = dockLeft + hoverSpan

        if (dockRoot.liveDockEdge === 1) {
            return (dockMouseY < safeHitY) && (dockMouseX >= dockLeft) && (dockMouseX <= dockRight)
        }
        return (dockMouseY > safeHitY) && (dockMouseX >= dockLeft) && (dockMouseX <= dockRight)
    }

    onDockHoveredChanged: {
        if (dockHovered) {
            waveCollapseArmed = false
            waveCollapseTimer.stop()
            waveAmplitude = 1.0
            // Reposto no sentinela: o primeiro ponto depois de entrar assenta
            // de imediato, em vez de a onda atravessar a doca de ponta a ponta.
            rawLogicalX = -1000
            logicalMouseX = -1000
            dockAutoHideLatched = false
            autoHideDockTimer.stop()
            dodgeLeaveTimer.stop()
            dockRetracted = false
            dockRoot.updateZone()
        } else {
            waveCollapseArmed = true
            dockRoot.hideDockIconTip()
            waveCollapseTimer.restart()
            if (pureAutoHideMode) {
                restartAutoHideTimer()
            } else if (dockRoot.liveBehaviorDodgeWindows) {
                dodgeLeaveTimer.restart()
            }
        }
        applyDockRetractedState()
    }

    property var dodgeLeaveTimer: Timer {
        interval: 360
        repeat: false
        onTriggered: physicsRoot.applyDockRetractedState()
    }

    property var waveCollapseTimer: Timer {
        interval: DockConstants.waveCollapseIntervalMs
        repeat: false
        onTriggered: {
            if (!physicsRoot.dockHovered) {
                physicsRoot.waveAmplitude = 0.0
            }
        }
    }

    property var autoHideDockTimer: Timer {
        repeat: false
        onTriggered: {
            if (!physicsRoot.pureAutoHideMode) return
            if (typeof settingsWin !== "undefined" && settingsWin && settingsWin.visible) return
            if (dockRoot.isAppMenuOpen || dockRoot.isWidgetPickerOpen || dockRoot.isWindowPreviewOpen || (typeof taskBackend !== "undefined" && taskBackend && taskBackend.isPlasmaEditMode)) return
            if (physicsRoot.dockHovered) return

            physicsRoot.dockAutoHideLatched = true
            physicsRoot.applyDockRetractedState()
        }
    }

    function _processHoverPoint(px, py) {
        if (px === undefined || py === undefined) return;

        dockMouseX = px
        dockMouseY = py

        var lxRaw = 0
        if (dockRoot.dockLayoutVertical) {
            var colTop = (dockRoot.height * 0.5) - (dockRoot.baseRowWidth * 0.5)
            lxRaw = dockMouseY - colTop
        } else {
            var rowLeft = (dockRoot.width * 0.5) - (dockRoot.baseRowWidth * 0.5)
            lxRaw = dockMouseX - rowLeft
        }
        lxRaw = Math.max(0, Math.min(dockRoot.baseRowWidth, lxRaw))

        // Aqui so' se anota o alvo. Quem interpola e' o waveFollowClock, uma
        // vez por quadro -- de proposito: este tratador corre a uma cadencia
        // que nao controlamos (taxa do mouse, coalescencia do Qt.callLater,
        // reentregas de hover quando os icones se redimensionam debaixo do
        // cursor) e filtrar aqui amarrava a velocidade da onda a essa cadencia.
        rawLogicalX = lxRaw
        if (waveTauMs <= 0 || logicalMouseX <= DockConstants.mouseInitializedThreshold) {
            logicalMouseX = lxRaw
        }

        if (dockRetracted && dockRevealEdgeHovered()) {
            dockAutoHideLatched = false
            if (dockRoot.liveBehaviorDodgeWindows) {
                dodgeLeaveTimer.restart()
            }
            dockRetracted = false
            dockRoot.updateZone()
        }
    }

    /*!
     * Fixa a onda numa posicao logica sem interpolar.
     *
     * Para quem so' quer deixar o pico no lugar certo antes de a onda acender
     * (passagem sobre um icone ou divisoria com a onda apagada, menu de
     * contexto). Escreve tambem no alvo: mexer apenas no valor filtrado faria
     * o relogio da onda arrasta-lo de volta para o alvo antigo no quadro
     * seguinte.
     */
    function setWaveAnchorLogicalX(x) {
        if (x === undefined || isNaN(x)) return
        rawLogicalX = x
        logicalMouseX = x
    }

    function restartAutoHideTimer() {
        if (!physicsRoot.pureAutoHideMode) {
            autoHideDockTimer.stop()
            dockAutoHideLatched = false
            return
        }
        if (typeof settingsWin !== "undefined" && settingsWin && settingsWin.visible) {
            autoHideDockTimer.stop()
            dockAutoHideLatched = false
            return
        }
        if (dockRoot.isAppMenuOpen || dockRoot.isWidgetPickerOpen || dockRoot.isWindowPreviewOpen || (typeof taskBackend !== "undefined" && taskBackend && taskBackend.isPlasmaEditMode)) {
            autoHideDockTimer.stop()
            dockAutoHideLatched = false
            return
        }
        autoHideDockTimer.interval = Math.max(DockConstants.minAutoHideDelayMs, dockRoot.liveBehaviorAutoHideDelayMs)
        autoHideDockTimer.restart()
    }

    function dockRevealEdgeHovered() {
        if (!globalHover.hovered) return false
        var band = dockRoot.dockSurfaceRetracted
            ? (dockRoot.dockPeekHeight + 2)
            : Math.max(8, Math.round(10 * dockRoot.liveScaleFactor))
        switch (dockRoot.liveDockEdge) {
            case 1: return dockMouseY < band
            case 2: return dockMouseX < band
            case 3: return dockMouseX > dockRoot.width - band
            default: return dockMouseY > dockRoot.height - band
        }
    }

    function applyDockRetractedState() {
        if (typeof settingsWin !== "undefined" && settingsWin && settingsWin.visible) {
            dockRetracted = false
            dockAutoHideLatched = false
            dodgeLeaveTimer.stop()
            dockRoot.updateZone()
            return
        }
        if (dockRoot.isAppMenuOpen || dockRoot.isWidgetPickerOpen || dockRoot.isWindowPreviewOpen || (typeof taskBackend !== "undefined" && taskBackend && taskBackend.isPlasmaEditMode)) {
            dockRetracted = false
            dockAutoHideLatched = false
            dodgeLeaveTimer.stop()
            dockRoot.updateZone()
            return
        }
        if (dockRoot.dockHiddenForFullscreen) {
            dockRetracted = true
            dodgeLeaveTimer.stop()
            dockRoot.updateZone()
            return
        }
        if (dockHovered) {
            dockRetracted = false
            dockRoot.updateZone()
            return
        }
        if (dodgeLeaveTimer.running) {
            dockRetracted = false
            dockRoot.updateZone()
            return
        }
        var edgePeek = dockRevealEdgeHovered()
        if (edgePeek) {
            dockRetracted = false
            dockAutoHideLatched = false
            dockRoot.updateZone()
            return
        }

        var maxHide = dodgeMaximizedMode && (typeof taskBackend !== "undefined" && taskBackend && taskBackend.activeWindowMaximized)
        var activeDodgeHide = dodgeActiveWindowMode && (typeof taskBackend !== "undefined" && taskBackend && taskBackend.activeWindowCoversWorkArea)
        var autoHideHide = pureAutoHideMode && dockAutoHideLatched

        var next = maxHide || activeDodgeHide || autoHideHide
        if (next !== dockRetracted) {
            dockRetracted = next
        }
        dockRoot.updateZone()
    }
}
