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
    // Velocidade da mola criticamente amortecida (px/s) ao longo do eixo da onda.
    property real waveVelocity: 0.0

    property bool dockRetracted: false
    property bool dockAutoHideLatched: false

    readonly property bool pureAutoHideMode: dockRoot.liveBehaviorAutoHide && !dockRoot.liveBehaviorDodgeWindows
    readonly property bool dodgeMaximizedMode: dockRoot.liveBehaviorAutoHide && dockRoot.liveBehaviorDodgeWindows
    readonly property bool dodgeActiveWindowMode: !dockRoot.liveBehaviorAutoHide && dockRoot.liveBehaviorDodgeWindows

    property real waveAmplitude: 0.0
    property bool waveCollapseArmed: false
    readonly property bool waveBlurAnimating: waveAmpAnim.running || waveCollapseTimer.running || waveCollapseArmed
    readonly property bool waveActiveMotion: waveBlurAnimating || waveFollowClock.running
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
        && (waveTauMs <= 0 || Math.abs(waveVelocity) <= DockConstants.waveSnapVelocityPxPerSec)

    // Relogio da onda sincronizado ao VSync (FrameAnimation):
    // - No perfil Rapida/macOS (waveTauMs === 0), aplica o alvo 1x por quadro
    //   (evita multiplos relayouts por quadro em mouses de 1000 Hz).
    // - Nos perfis Suave/Amanteigada, integra analiticamente uma mola criticamente
    //   amortecida (2a ordem, sem overshoot, velocidade C1 continua) e para assim
    //   que assenta no alvo (0% consumo em repouso).
    property var waveFollowClock: FrameAnimation {
        running: physicsRoot.dockHovered
                 && !physicsRoot.waveFollowSettled
                 && physicsRoot.rawLogicalX > DockConstants.mouseInitializedThreshold
                 && physicsRoot.logicalMouseX > DockConstants.mouseInitializedThreshold

        onTriggered: {
            if (physicsRoot.waveTauMs <= 0) {
                physicsRoot.waveVelocity = 0.0
                physicsRoot.logicalMouseX = physicsRoot.rawLogicalX
                return
            }
            // frameTime limitado: um engasgo nao teletransporta a onda.
            var dtSec = Math.min(frameTime, 0.05)
            var omega = 2000.0 / physicsRoot.waveTauMs
            var delta = physicsRoot.logicalMouseX - physicsRoot.rawLogicalX
            var expTerm = Math.exp(-omega * dtSec)
            var c2 = physicsRoot.waveVelocity + (omega * delta)
            var next = physicsRoot.rawLogicalX + ((delta + (c2 * dtSec)) * expTerm)
            var nextVel = (physicsRoot.waveVelocity - (omega * c2 * dtSec)) * expTerm
            if (Math.abs(physicsRoot.rawLogicalX - next) <= DockConstants.waveSnapThresholdPx
                    && Math.abs(nextVel) <= DockConstants.waveSnapVelocityPxPerSec) {
                next = physicsRoot.rawLogicalX
                nextVel = 0.0
            }
            physicsRoot.waveVelocity = nextVel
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
            const wasCollapsed = waveAmplitude < DockConstants.waveAmplitudeCutoff
            waveCollapseArmed = false
            waveCollapseTimer.stop()
            // Se a onda estava recolhida, ancora imediatamente sob o cursor atual
            // (cobre entrada normal e revelacao do auto-hide mesmo com o mouse parado);
            // se ainda estava recolhendo, preserva a posicao para deslizar sem salto.
            if (wasCollapsed) {
                waveVelocity = 0.0
                if (dockMouseX > DockConstants.mouseInitializedThreshold
                        && dockMouseY > DockConstants.mouseInitializedThreshold) {
                    var entryLx = _computeLogicalTarget()
                    rawLogicalX = entryLx
                    logicalMouseX = entryLx
                } else {
                    rawLogicalX = -1000
                    logicalMouseX = -1000
                }
            }
            waveAmplitude = 1.0
            dockAutoHideLatched = false
            autoHideDockTimer.stop()
            dodgeLeaveTimer.stop()
            dockRetracted = false
            dockRoot.updateZone()
        } else {
            waveVelocity = 0.0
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

    function _computeLogicalTarget() {
        // Projeta o cursor proporcionalmente sobre a extensao REAL da fila expandida
        // (em vez de usar apenas baseRowWidth em repouso), mantendo rastreamento 1:1
        // do primeiro ao ultimo icone mesmo nas extremidades.
        var activeSpan = dockRoot.baseRowWidth
        if (waveAmplitude > 0.001) {
            var liveRef = dockRoot.dockLayoutVertical ? dockRoot.mainColumnRef : dockRoot.mainRowRef
            if (liveRef) {
                var measured = dockRoot.dockLayoutVertical ? liveRef.height : liveRef.width
                if (measured > 1) {
                    activeSpan = measured
                }
            }
        }

        var axisSize = dockRoot.dockLayoutVertical ? dockRoot.height : dockRoot.width
        var axisOffset = dockRoot.dockLayoutVertical ? dockRoot.liveDockOffsetY : dockRoot.liveDockOffsetX
        var axisMouse = (dockRoot.dockLayoutVertical ? dockMouseY : dockMouseX) - axisOffset
        var rowStart = (axisSize * 0.5) - (activeSpan * 0.5)
        var lxRaw = (activeSpan > 0 && dockRoot.baseRowWidth > 0)
            ? (((axisMouse - rowStart) / activeSpan) * dockRoot.baseRowWidth)
            : 0
        return Math.max(0, Math.min(dockRoot.baseRowWidth, lxRaw))
    }

    function _processHoverPoint(px, py) {
        if (px === undefined || py === undefined) return;

        dockMouseX = px
        dockMouseY = py

        var lxRaw = _computeLogicalTarget()

        // Aqui so' se anota o alvo com latencia zero; o waveFollowClock sincroniza
        // com o VSync 1x por quadro.
        rawLogicalX = lxRaw
        if (logicalMouseX <= DockConstants.mouseInitializedThreshold) {
            waveVelocity = 0.0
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
        waveVelocity = 0.0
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
