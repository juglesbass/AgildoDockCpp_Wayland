import QtQuick

// Controla zona exclusiva Wayland e região de entrada de ponteiro da superfície principal.
Item {
    id: regionRoot
    visible: false

    required property var dockRoot

    readonly property alias pointerMaskDebouncer: pointerMaskDebouncer

    function visibleRestDepthPx() {
        return Math.max(
            dockRoot.effectiveBarThickness,
            Math.ceil(dockRoot.liveMinIconSize * dockRoot.liveScaleFactor * dockRoot.axisFitFactor)
                + Math.round(4 * dockRoot.liveScaleFactor)
        )
    }

    function computeDesiredExclusiveZonePx() {
        var pureAutoHide = dockRoot.liveBehaviorAutoHide && !dockRoot.liveBehaviorDodgeWindows
        var dodgingMaximized = dockRoot.liveBehaviorAutoHide && dockRoot.liveBehaviorDodgeWindows
            && typeof taskBackend !== "undefined" && taskBackend !== null
            && taskBackend.activeWindowMaximized
        var dodgeActiveWindowMode = !dockRoot.liveBehaviorAutoHide && dockRoot.liveBehaviorDodgeWindows
        if (dockRoot.dockRetracted || pureAutoHide || dockRoot.dockHiddenForFullscreen || dockRoot.fullscreenBrowserRevealActive || dodgingMaximized || dodgeActiveWindowMode) {
            return 0
        }
        var extraGap = Math.max(0, Math.min(24, Math.round(dockRoot.liveDockExclusiveGap)))
        return Math.max(0, Math.round(dockRoot.effectiveBarThickness + (dockRoot.liveDockMargin * dockRoot.liveScaleFactor)) + extraGap)
    }

    function applyExclusiveZoneNow() {
        zoneDebouncer.stop()
        if (typeof taskBackend !== "undefined" && taskBackend) {
            taskBackend.updateExclusiveZone(regionRoot.computeDesiredExclusiveZonePx())
        }
    }

    Timer {
        id: zoneDebouncer
        interval: DockConstants.zoneUpdateDebounceMs
        repeat: false
        onTriggered: {
            taskBackend.updateExclusiveZone(regionRoot.computeDesiredExclusiveZonePx())
        }
    }

    function applyPointerInputMaskNow() {
        pointerMaskDebouncer.stop()
        if (dockRoot.dockContextMenuOpen) {
            taskBackend.setPointerInputRect(0, 0, 0, 0)
            return
        }
        const winW = Math.round(dockRoot.width)
        const winH = Math.round(dockRoot.height)
        if (winW <= 10 || winH <= 10) {
            taskBackend.setPointerInputRect(0, 0, 0, 0)
            return
        }
        if (dockRoot.dockRetracted || dockRoot.dockSurfaceRetracted) {
            // Limita a input_region Wayland estritamente à faixa sensora fina na borda da tela:
            // cliques e hover acima (e fora do vão da doca) atravessam 100% para a janela ativa,
            // sem redimensionar a superfície LayerShell nem realocar buffers EGL 4K.
            // Sobre vídeos em tela cheia de navegadores, estreita para 2 px lógicos para não
            // interferir nos controles inferiores (ex.: barra de progresso do YouTube).
            const sensorDepth = dockRoot.fullscreenBrowserRevealActive
                ? 2
                : Math.max(6, Math.round(dockRoot.dockPeekHeight))
            const measuredSpan = dockRoot.dockBg
                ? Math.ceil(dockRoot.dockLayoutVertical ? dockRoot.dockBg.height : dockRoot.dockBg.width)
                : 0
            const fallbackSpan = Math.ceil(dockRoot.baseRowWidth + (48 * dockRoot.liveScaleFactor * dockRoot.axisFitFactor))
            const rawSensorSpan = measuredSpan > 16 ? measuredSpan : fallbackSpan
            if (dockRoot.dockLayoutVertical) {
                const sensorH = Math.min(winH, Math.max(DockConstants.pointerMaskMinMarginPx, rawSensorSpan))
                const sy = Math.max(0, Math.min(winH - sensorH, Math.round((winH - sensorH) * 0.5 + dockRoot.liveDockOffsetY)))
                const sx = dockRoot.liveDockEdge === 3 ? Math.max(0, winW - sensorDepth) : 0
                taskBackend.setPointerInputRect(sx, sy, Math.min(winW, sensorDepth), sensorH)
            } else {
                const sensorW = dockRoot.isTaskbarMode
                    ? winW
                    : Math.min(winW, Math.max(DockConstants.pointerMaskMinMarginPx, rawSensorSpan))
                const sx = dockRoot.isTaskbarMode
                    ? 0
                    : Math.max(0, Math.min(winW - sensorW, Math.round((winW - sensorW) * 0.5 + dockRoot.liveDockOffsetX)))
                const sy = dockRoot.liveDockEdge === 1 ? 0 : Math.max(0, winH - sensorDepth)
                taskBackend.setPointerInputRect(sx, sy, sensorW, Math.min(winH, sensorDepth))
            }
            return
        }

        // Máscara única e estável enquanto a doca está visível: cobre a largura útil com folga
        // da onda e a altura até o pico dos ícones ampliados sem encolher durante o hover.
        const shelfSlop = ((dockRoot.liveBg3dStyle === 4 && !dockRoot.dockLayoutVertical) || dockRoot.liveBg3dStyle === 5) && !dockRoot.isTaskbarMode
            ? Math.round(44 * dockRoot.liveScaleFactor)
            : 0
        const sidePad = (24 * dockRoot.liveScaleFactor * dockRoot.axisFitFactor) + shelfSlop
        const activeAxisSpan = Math.ceil(dockRoot.baseRowWidth + dockRoot.maxIconsExpansion + sidePad + (64 * dockRoot.liveScaleFactor))
        const axisOffsetDepth = dockRoot.dockLayoutVertical ? Math.abs(dockRoot.liveDockOffsetX) : Math.abs(dockRoot.liveDockOffsetY)
        const visibleRestDepth = visibleRestDepthPx()
        const restReach = Math.max(
            16,
            Math.ceil(visibleRestDepth + ((dockRoot.liveDockMargin + 2) * dockRoot.liveScaleFactor) + axisOffsetDepth)
        )
        const maxIcon = Math.max(dockRoot.liveMinIconSize, dockRoot.liveMaxIconSize) * dockRoot.liveScaleFactor * dockRoot.axisFitFactor
        const stableReach = Math.max(
            restReach + Math.ceil(28 * dockRoot.liveScaleFactor),
            Math.ceil(maxIcon + ((dockRoot.liveDockMargin + 36) * dockRoot.liveScaleFactor) + axisOffsetDepth)
        )
        const axisDepth = dockRoot.dockLayoutVertical ? winW : winH
        const clampedReach = Math.min(axisDepth, Math.max(16, stableReach))

        if (dockRoot.dockLayoutVertical) {
            const maskH = Math.min(winH, Math.max(DockConstants.pointerMaskMinMarginPx, activeAxisSpan))
            const maskY = Math.max(0, Math.min(winH - maskH, Math.round((winH - maskH) * 0.5 + dockRoot.liveDockOffsetY)))
            let maskX = 0
            let maskW = clampedReach
            if (dockRoot.liveDockEdge === 3) {
                maskX = Math.max(0, winW - clampedReach)
                maskW = winW - maskX
            }
            taskBackend.setPointerInputRect(maskX, maskY, maskW, maskH)
            return
        }

        const hMaskW = dockRoot.isTaskbarMode
            ? winW
            : Math.min(winW, Math.max(DockConstants.pointerMaskMinMarginPx, activeAxisSpan))
        const hMaskX = dockRoot.isTaskbarMode
            ? 0
            : Math.max(0, Math.min(winW - hMaskW, Math.round((winW - hMaskW) * 0.5 + dockRoot.liveDockOffsetX)))
        let hMaskY = 0
        let hMaskH = clampedReach
        if (dockRoot.liveDockEdge !== 1) {
            hMaskY = Math.max(0, winH - clampedReach)
            hMaskH = winH - hMaskY
        }
        taskBackend.setPointerInputRect(hMaskX, hMaskY, hMaskW, hMaskH)
    }

    Timer {
        id: pointerMaskDebouncer
        interval: DockConstants.pointerMaskDebounceMs
        repeat: false
        onTriggered: regionRoot.applyPointerInputMaskNow()
    }

    function updateZone() {
        zoneDebouncer.restart()
        pointerMaskDebouncer.restart()
    }

    function refreshPointerInputMask() {
        pointerMaskDebouncer.restart()
    }
}
