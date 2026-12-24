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
    property bool userForcedHidden: false
    property bool dockAutoHideLatched: false
    // Após expandir da faixa fina de espreita (6 px) para a janela expandida (~270 px),
    // o Wayland/Qt ainda pode entregar/manter coordenadas antigas (y <= 6 px) antes do
    // configure ou se o ponteiro ficar imóvel na borda. Ignoramos essas coordenadas obsoletas
    // até chegar um evento real já no espaço expandido.
    property bool _awaitingExpandedPointerEvent: false

    readonly property bool pureAutoHideMode: dockRoot.liveBehaviorAutoHide && !dockRoot.liveBehaviorDodgeWindows
    readonly property bool dodgeMaximizedMode: dockRoot.liveBehaviorAutoHide && dockRoot.liveBehaviorDodgeWindows
    readonly property bool dodgeActiveWindowMode: !dockRoot.liveBehaviorAutoHide && dockRoot.liveBehaviorDodgeWindows

    property real waveAmplitude: 0.0
    property bool _snapWaveAmpImmediate: false
    property bool waveCollapseArmed: false
    readonly property bool waveBlurAnimating: waveAmpAnim.running || waveCollapseTimer.running || waveCollapseArmed
    readonly property bool waveActiveMotion: waveBlurAnimating || waveFollowClock.running
    readonly property bool waveOrSlideActive: waveActiveMotion || dockRoot.dockSlideAnimating
    readonly property alias waveAmpAnim: waveAmpAnim

    onWaveAmplitudeChanged: {
        if (!dockRoot.dockSurfaceRetracted) {
            dockRoot.forceDockRowLayout()
        }
    }

    function resetWaveCollapsedImmediate() {
        waveCollapseTimer.stop()
        waveCollapseArmed = false
        waveVelocity = 0.0
        _snapWaveAmpImmediate = true
        waveAmplitude = 0.0
        _snapWaveAmpImmediate = false
    }

    onWaveOrSlideActiveChanged: {
        if (typeof taskBackend !== "undefined" && taskBackend) {
            taskBackend.setDockWaveAnimating(waveOrSlideActive)
        }
    }

    Behavior on waveAmplitude {
        enabled: !physicsRoot._snapWaveAmpImmediate
        NumberAnimation {
            id: waveAmpAnim
            duration: dockRoot.liveWaveInertia === 0
                      ? DockConstants.waveAmpFastDurationMs
                      : (dockRoot.liveWaveInertia === 2
                         ? DockConstants.waveAmpButteryDurationMs
                         : DockConstants.waveAmpSmoothDurationMs)
            easing.type: Easing.OutQuart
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
                dockRoot.forceDockRowLayout()
                return
            }
            // frameTime limitado: um engasgo nao teletransporta a onda (e frameTime == 0 no 1o tick usa 1/60 s).
            var dtSec = frameTime > 0 ? Math.min(frameTime, 0.05) : (1.0 / 60.0)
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
            dockRoot.forceDockRowLayout()
        }
    }

    property bool dockHovered: false

    function _liveDockAxisSpan() {
        var bg = dockRoot.dockBg
        if (bg) {
            var measured = dockRoot.dockLayoutVertical ? bg.height : bg.width
            if (measured > 16) {
                return measured
            }
        }
        return dockRoot.baseRowWidth + (40 * dockRoot.liveScaleFactor * dockRoot.axisFitFactor)
    }

    function _computeDockHovered(wasHovered) {
        if (!globalHover.hovered && !isDraggingOverDock) return false
        if (physicsRoot.dockRetracted) return false
        if (dockMouseX <= DockConstants.mouseInitializedThreshold
                || dockMouseY <= DockConstants.mouseInitializedThreshold) {
            return false
        }

        // Profundidade usa histerese fixa para alcançar ícones ampliados; largura lateral
        // acompanha a borda real atual da barra (dockBg) para baixar a onda assim que o
        // cursor sai pelos cantos esquerdo/direito.
        var maxIcon = Math.max(dockRoot.liveMinIconSize, dockRoot.liveMaxIconSize) * dockRoot.liveScaleFactor * dockRoot.axisFitFactor
        var barReach = dockRoot.effectiveBarThickness + ((dockRoot.liveDockMargin + 8) * dockRoot.liveScaleFactor)
        var activeReach = Math.max(barReach + (28 * dockRoot.liveScaleFactor), maxIcon + ((dockRoot.liveDockMargin + 36) * dockRoot.liveScaleFactor))
        var hitReach = wasHovered ? activeReach : barReach

        var isNotch = dockRoot.liveBg3dStyle === 5 && !dockRoot.isTaskbarMode
        var edgePad = isNotch ? 0 : Math.round(4 * dockRoot.liveScaleFactor)
        var hoverSpan = dockRoot.isTaskbarMode
            ? (dockRoot.dockLayoutVertical ? dockRoot.height : dockRoot.width)
            : (_liveDockAxisSpan() + (edgePad * 2))

        if (dockRoot.dockLayoutVertical) {
            var safeHitX = dockRoot.liveDockEdge === 2
                ? hitReach
                : (dockRoot.width - hitReach)
            var dockTop = (dockRoot.height / 2) - (hoverSpan / 2) + dockRoot.liveDockOffsetY
            var dockBottom = dockTop + hoverSpan
            if (dockRoot.liveDockEdge === 2) {
                return (dockMouseX <= safeHitX) && (dockMouseY >= dockTop) && (dockMouseY <= dockBottom)
            }
            return (dockMouseX >= safeHitX) && (dockMouseY >= dockTop) && (dockMouseY <= dockBottom)
        }

        var safeHitY = dockRoot.liveDockEdge === 1
            ? hitReach
            : (dockRoot.height - hitReach)
        var dockLeft = (dockRoot.width / 2) - (hoverSpan / 2) + (dockRoot.isTaskbarMode ? 0 : dockRoot.liveDockOffsetX)
        var dockRight = dockLeft + hoverSpan

        if (dockRoot.liveDockEdge === 1) {
            return (dockMouseY <= safeHitY) && (dockMouseX >= dockLeft) && (dockMouseX <= dockRight)
        }
        return (dockMouseY >= safeHitY) && (dockMouseX >= dockLeft) && (dockMouseX <= dockRight)
    }

    function updateDockHovered() {
        var next = _computeDockHovered(dockHovered)
        if (next !== dockHovered) {
            dockHovered = next
        }
    }

    onIsDraggingOverDockChanged: updateDockHovered()
    onDockRetractedChanged: updateDockHovered()

    onDockHoveredChanged: {
        if (dockHovered) {
            const wasCollapsed = waveAmplitude < DockConstants.waveAmplitudeCutoff
            waveCollapseArmed = false
            waveCollapseTimer.stop()
            // Com clearHoverCoordinates() ao sair, dockMouseX/Y aqui já são sempre da entrada atual.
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
            if (dockRetracted) {
                dockRetracted = false
                dockRoot.updateZone()
            }
        } else {
            waveVelocity = 0.0
            waveCollapseArmed = true
            dockRoot.hideDockIconTip()
            waveCollapseTimer.restart()
            if (pureAutoHideMode) {
                restartAutoHideTimer()
            } else if (dockRoot.liveBehaviorDodgeWindows || dockRoot.fullscreenBrowserRevealActive) {
                dodgeLeaveTimer.restart()
            }
        }
        applyDockRetractedState()
    }

    property var dodgeLeaveTimer: Timer {
        interval: 300
        repeat: false
        onTriggered: physicsRoot.applyDockRetractedState()
    }

    // Dwell curto (24 ms) fora de tela cheia; sobre vídeos em tela cheia de navegadores,
    // aplica dwell configurável (padrão 280 ms) para evitar abrir a doca ao usar a barra do vídeo.
    property var edgeRevealDwellTimer: Timer {
        interval: dockRoot.fullscreenBrowserRevealActive
            ? Math.max(100, Math.min(600, Math.round(dockRoot.liveFullscreenBrowserDwellMs)))
            : 24
        repeat: false
        onTriggered: {
            if (physicsRoot.dockRetracted && globalHover.hovered && physicsRoot.dockRevealEdgeHovered()) {
                physicsRoot._triggerEdgeReveal()
            }
        }
    }

    function cancelEdgeRevealDwell() {
        edgeRevealDwellTimer.stop()
    }

    function _isStaleRetractedEdgeCoord(px, py) {
        if (!_awaitingExpandedPointerEvent || dockRoot.dockSurfaceRetracted) {
            return false
        }
        if (dockRoot.liveDockEdge === 0) {
            return dockRoot.height > (dockRoot.dockPeekHeight * 3) && py <= (dockRoot.dockPeekHeight + 2)
        }
        if (dockRoot.liveDockEdge === 3) {
            return dockRoot.width > (dockRoot.dockPeekHeight * 3) && px <= (dockRoot.dockPeekHeight + 2)
        }
        return false
    }

    // Período de graça após revelar pela borda: garante duração superior à animação de entrada
    // evitando que um wl_pointer.leave transitório ou coordenada pré-resize recolha a doca.
    property var revealGraceTimer: Timer {
        interval: Math.max(380, DockTheme.slideDuration(dockRoot.liveAnimationProfile, false) + 90)
        repeat: false
        onTriggered: {
            if (globalHover.hovered) {
                var gx = globalHover.point.position.x
                var gy = globalHover.point.position.y
                if (!physicsRoot._isStaleRetractedEdgeCoord(gx, gy)) {
                    physicsRoot.dockMouseX = gx
                    physicsRoot.dockMouseY = gy
                }
                physicsRoot._awaitingExpandedPointerEvent = false
                physicsRoot.updateDockHovered()
            } else {
                physicsRoot._awaitingExpandedPointerEvent = false
                physicsRoot.clearHoverCoordinates()
            }
            physicsRoot.applyDockRetractedState()
        }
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
            if (dockRoot.dockContextMenuOpen || dockRoot.launchingAppsCount > 0 || dockRoot.isAppMenuOpen || dockRoot.isWidgetPickerOpen || dockRoot.isWindowPreviewOpen || dockRoot.isTaskbarPopupOpen || dockRoot.taskbarTrayHovered || (typeof taskBackend !== "undefined" && taskBackend && taskBackend.isPlasmaEditMode)) return
            if (physicsRoot.dockHovered) return

            physicsRoot.dockAutoHideLatched = true
            physicsRoot.applyDockRetractedState()
        }
    }

    property var taskbarDockConn: Connections {
        target: dockRoot
        function onTaskbarTrayHoveredChanged() {
            if (dockRoot.taskbarTrayHovered) {
                physicsRoot.dockAutoHideLatched = false
                autoHideDockTimer.stop()
                dodgeLeaveTimer.stop()
                physicsRoot.applyDockRetractedState()
            } else {
                if (physicsRoot.pureAutoHideMode) {
                    physicsRoot.restartAutoHideTimer()
                } else if (dockRoot.liveBehaviorDodgeWindows || dockRoot.fullscreenBrowserRevealActive) {
                    dodgeLeaveTimer.restart()
                }
                physicsRoot.applyDockRetractedState()
            }
        }
        function onDockContextMenuOpenChanged() {
            if (dockRoot.dockContextMenuOpen) {
                physicsRoot.dockAutoHideLatched = false
                autoHideDockTimer.stop()
                dodgeLeaveTimer.stop()
                revealGraceTimer.stop()
                physicsRoot.applyDockRetractedState()
            } else {
                if (physicsRoot.pureAutoHideMode && !physicsRoot.dockHovered) {
                    physicsRoot.restartAutoHideTimer()
                } else if ((dockRoot.liveBehaviorDodgeWindows || dockRoot.fullscreenBrowserRevealActive) && !physicsRoot.dockHovered) {
                    dodgeLeaveTimer.restart()
                }
                physicsRoot.applyDockRetractedState()
            }
        }
        function onLaunchingAppsCountChanged() {
            if (dockRoot.launchingAppsCount > 0) {
                physicsRoot.dockAutoHideLatched = false
                autoHideDockTimer.stop()
                dodgeLeaveTimer.stop()
                revealGraceTimer.stop()
                physicsRoot.applyDockRetractedState()
            } else {
                if (physicsRoot.pureAutoHideMode && !physicsRoot.dockHovered) {
                    physicsRoot.restartAutoHideTimer()
                } else if ((dockRoot.liveBehaviorDodgeWindows || dockRoot.fullscreenBrowserRevealActive) && !physicsRoot.dockHovered) {
                    dodgeLeaveTimer.restart()
                }
                physicsRoot.applyDockRetractedState()
            }
        }
        function onIsTaskbarPopupOpenChanged() {
            if (dockRoot.isTaskbarPopupOpen) {
                physicsRoot.dockAutoHideLatched = false
                autoHideDockTimer.stop()
                dodgeLeaveTimer.stop()
                physicsRoot.applyDockRetractedState()
            } else {
                if (physicsRoot.pureAutoHideMode && !dockRoot.taskbarTrayHovered && !physicsRoot.dockHovered) {
                    physicsRoot.restartAutoHideTimer()
                } else if (dockRoot.liveBehaviorDodgeWindows || dockRoot.fullscreenBrowserRevealActive) {
                    dodgeLeaveTimer.restart()
                }
                physicsRoot.applyDockRetractedState()
            }
        }
    }

    function clearHoverCoordinates() {
        var wasHovered = dockHovered
        dockMouseX = -1000
        dockMouseY = -1000
        updateDockHovered()
        if (!wasHovered && !dockHovered) {
            if (pureAutoHideMode && !dockRetracted) {
                restartAutoHideTimer()
            } else if ((dockRoot.liveBehaviorDodgeWindows || dockRoot.fullscreenBrowserRevealActive) && !dockRetracted) {
                dodgeLeaveTimer.restart()
            }
            applyDockRetractedState()
        }
    }

    function _computeLogicalTarget() {
        // Projeta o cursor proporcionalmente sobre a extensao real centrada da fila expandida
        // (sem deslocar a barra na direcao oposta ao mouse), mantendo fluidez natural nas pontas.
        var refSpan = dockRoot.logicalRowSpan
        var activeSpan = refSpan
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
        var axisOffset = dockRoot.dockLayoutVertical ? dockRoot.liveDockOffsetY : (dockRoot.isTaskbarMode ? 0 : dockRoot.liveDockOffsetX)
        var axisMouse = (dockRoot.dockLayoutVertical ? dockMouseY : dockMouseX) - axisOffset
        var rowStart = (axisSize * 0.5) - (activeSpan * 0.5)
        var lxRaw = (activeSpan > 0 && refSpan > 0)
            ? (((axisMouse - rowStart) / activeSpan) * refSpan)
            : 0
        return Math.max(0, Math.min(refSpan, lxRaw))
    }

    function _triggerEdgeReveal() {
        if (!dockRetracted || userForcedHidden) return
        // A superfície permanece sempre no tamanho expandido, portanto dockMouseX/Y já chegam
        // nas coordenadas finais sem necessidade de remapeamento pré-configure.
        _awaitingExpandedPointerEvent = false
        dockAutoHideLatched = false
        dodgeLeaveTimer.stop()
        revealGraceTimer.restart()

        // Pré-assenta a onda e a largura final do fundo ANTES do 1º quadro da subida
        // (inclusive ao capturar a doca no meio de um recolhimento): evita que os ícones
        // subam ampliados enquanto o fundo alarga um instante depois.
        waveCollapseTimer.stop()
        waveCollapseArmed = false
        var lx0 = _computeLogicalTarget()
        waveVelocity = 0.0
        rawLogicalX = lx0
        logicalMouseX = lx0
        if (waveAmplitude < 0.999 || waveAmpAnim.running) {
            _snapWaveAmpImmediate = true
            waveAmplitude = 1.0
            _snapWaveAmpImmediate = false
        }

        dockRetracted = false
        dockRoot.updateZone()
        updateDockHovered()

        dockRoot.forceDockRowLayout()
        // Re-projeta o cursor sobre a fila já expandida para eliminar qualquer deriva no quadro 1.
        var lxExpanded = _computeLogicalTarget()
        waveVelocity = 0.0
        rawLogicalX = lxExpanded
        logicalMouseX = lxExpanded
        dockRoot.forceDockRowLayout()
    }

    function _processHoverPoint(px, py) {
        if (px === undefined || py === undefined) return;

        if (_isStaleRetractedEdgeCoord(px, py)) {
            // Ainda recebendo coordenada pré-configure da faixa fina: atualiza só o eixo
            // paralelo à borda e preserva a profundidade já mapeada para o espaço expandido.
            if (dockRoot.liveDockEdge === 0) {
                dockMouseX = px
            } else if (dockRoot.liveDockEdge === 3) {
                dockMouseY = py
            }
        } else {
            if (_awaitingExpandedPointerEvent && !dockRoot.dockSurfaceRetracted) {
                _awaitingExpandedPointerEvent = false
            }
            dockMouseX = px
            dockMouseY = py
        }

        if (dockRetracted) {
            if (dockRevealEdgeHovered()) {
                if (!edgeRevealDwellTimer.running) {
                    edgeRevealDwellTimer.start()
                }
            } else {
                edgeRevealDwellTimer.stop()
            }
        }

        updateDockHovered()

        var lxRaw = _computeLogicalTarget()

        // Aqui so' se anota o alvo com latencia zero; o waveFollowClock sincroniza
        // com o VSync 1x por quadro.
        rawLogicalX = lxRaw
        if (logicalMouseX <= DockConstants.mouseInitializedThreshold) {
            waveVelocity = 0.0
            logicalMouseX = lxRaw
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
        if (dockRoot.dockContextMenuOpen || dockRoot.launchingAppsCount > 0 || dockRoot.isAppMenuOpen || dockRoot.isWidgetPickerOpen || dockRoot.isWindowPreviewOpen || dockRoot.isFolderStackOpen || dockRoot.isTaskbarPopupOpen || dockRoot.taskbarTrayHovered || (typeof taskBackend !== "undefined" && taskBackend && taskBackend.isPlasmaEditMode)) {
            autoHideDockTimer.stop()
            dockAutoHideLatched = false
            return
        }
        autoHideDockTimer.interval = Math.max(DockConstants.minAutoHideDelayMs, dockRoot.liveBehaviorAutoHideDelayMs)
        autoHideDockTimer.restart()
    }

    function dockRevealEdgeHovered() {
        if (!globalHover.hovered) return false
        var isNotch = dockRoot.liveBg3dStyle === 5 && !dockRoot.isTaskbarMode
        var edgePad = isNotch ? 0 : Math.round(4 * dockRoot.liveScaleFactor)
        var revealSpan = _liveDockAxisSpan() + (edgePad * 2)
        var inSpan = true
        if (dockRoot.dockLayoutVertical) {
            var dockTop = (dockRoot.height / 2) - (revealSpan / 2) + dockRoot.liveDockOffsetY
            inSpan = (dockMouseY >= dockTop) && (dockMouseY <= dockTop + revealSpan)
        } else if (!dockRoot.isTaskbarMode) {
            var dockLeft = (dockRoot.width / 2) - (revealSpan / 2) + dockRoot.liveDockOffsetX
            inSpan = (dockMouseX >= dockLeft) && (dockMouseX <= dockLeft + revealSpan)
        }
        if (!inSpan) return false
        if (dockRoot.fullscreenBrowserRevealActive) {
            var fsBand = 2.5
            switch (dockRoot.liveDockEdge) {
                case 1: return dockMouseY <= fsBand
                case 2: return dockMouseX <= fsBand
                case 3: return dockMouseX >= dockRoot.width - fsBand
                default: return dockMouseY >= dockRoot.height - fsBand
            }
        }
        var band = Math.max(10, Math.round(14 * dockRoot.liveScaleFactor))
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
            revealGraceTimer.stop()
            dockRoot.updateZone()
            return
        }
        if (dockRoot.dockContextMenuOpen || dockRoot.launchingAppsCount > 0 || dockRoot.isAppMenuOpen || dockRoot.isWidgetPickerOpen || dockRoot.isWindowPreviewOpen || dockRoot.isFolderStackOpen || dockRoot.isTaskbarPopupOpen || dockRoot.taskbarTrayHovered || (typeof taskBackend !== "undefined" && taskBackend && taskBackend.isPlasmaEditMode)) {
            dockRetracted = false
            dockAutoHideLatched = false
            dodgeLeaveTimer.stop()
            revealGraceTimer.stop()
            dockRoot.updateZone()
            return
        }
        if (userForcedHidden) {
            dockRetracted = true
            dodgeLeaveTimer.stop()
            revealGraceTimer.stop()
            dockRoot.updateZone()
            return
        }
        if (dockRoot.dockHiddenForFullscreen) {
            dockRetracted = true
            dodgeLeaveTimer.stop()
            revealGraceTimer.stop()
            dockRoot.updateZone()
            return
        }
        if (dockHovered) {
            dockRetracted = false
            dockRoot.updateZone()
            return
        }
        if (revealGraceTimer.running || dodgeLeaveTimer.running) {
            dockRetracted = false
            dockRoot.updateZone()
            return
        }

        if (pureAutoHideMode && !dockRetracted && !dockAutoHideLatched && !autoHideDockTimer.running) {
            restartAutoHideTimer()
        }

        var maxHide = dodgeMaximizedMode && (typeof taskBackend !== "undefined" && taskBackend && taskBackend.activeWindowMaximized)
        var activeDodgeHide = dodgeActiveWindowMode && (typeof taskBackend !== "undefined" && taskBackend && taskBackend.activeWindowCoversWorkArea)
        var autoHideHide = pureAutoHideMode && dockAutoHideLatched
        var fullscreenBrowserHide = dockRoot.fullscreenBrowserRevealActive

        var next = maxHide || activeDodgeHide || autoHideHide || fullscreenBrowserHide
        if (next !== dockRetracted) {
            dockRetracted = next
        }
        dockRoot.updateZone()
    }
}
