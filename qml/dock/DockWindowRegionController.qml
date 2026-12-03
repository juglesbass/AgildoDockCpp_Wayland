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
        if (dockRoot.dockHiddenForFullscreen) {
            return 0
        }
        const isDodgeMaximized = dockRoot.liveBehaviorAutoHide && dockRoot.liveBehaviorDodgeWindows
        const isPureAutoHide = dockRoot.liveBehaviorAutoHide && !dockRoot.liveBehaviorDodgeWindows
        const isDodgeActive = !dockRoot.liveBehaviorAutoHide && dockRoot.liveBehaviorDodgeWindows
        if (isPureAutoHide || isDodgeActive) {
            return 0
        }
        if (isDodgeMaximized) {
            // Igual à Barra Superior: reserva espaço para janelas normais e libera (0) quando há maximizada
            // (inclusive enquanto a doca é espiada temporariamente sobre a janela maximizada).
            const hasMax = Boolean(typeof taskBackend !== "undefined" && taskBackend && taskBackend.activeWindowMaximized)
            if (hasMax || dockRoot.dockRetracted) {
                return 0
            }
        } else if (dockRoot.dockRetracted) {
            return 0
        }
        const inwardOffset = dockRoot.dockLayoutVertical
            ? (dockRoot.liveDockEdge === 3 ? Math.max(0, -dockRoot.liveDockOffsetX) : Math.max(0, dockRoot.liveDockOffsetX))
            : Math.max(0, dockRoot.liveDockOffsetY)
        return Math.max(0, Math.round(visibleRestDepthPx() + (dockRoot.liveDockMargin * dockRoot.liveScaleFactor) + inwardOffset))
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

    readonly property bool pointerMaskWaveExpanded: dockRoot.dockHovered || dockRoot.waveAmplitude >= 0.05
    onPointerMaskWaveExpandedChanged: {
        if (!dockRoot.dockRetracted && !dockRoot.dockContextMenuOpen) {
            applyPointerInputMaskNow()
        }
    }

    function applyPointerInputMaskNow() {
        if (dockRoot.dockRetracted || dockRoot.dockContextMenuOpen) {
            taskBackend.setPointerInputRect(0, 0, 0, 0)
            return
        }
        const winW = Math.round(dockRoot.width)
        const winH = Math.round(dockRoot.height)
        if (winW <= 10 || winH <= 10) {
            taskBackend.setPointerInputRect(0, 0, 0, 0)
            return
        }

        // Em repouso, a região clicável da camada LayerTop acompanha apenas a pílula visível da doca:
        // evita que a folga transparente dos ícones ampliados (+30-40 px acima da barra) roube
        // cliques do rodapé de janelas como Preferências ("Aplicar & Fechar") ou barras inferiores de apps.
        const shelfSlop = (dockRoot.liveBg3dStyle === 4 && !dockRoot.dockLayoutVertical && !dockRoot.isTaskbarMode)
            ? Math.round(44 * dockRoot.liveScaleFactor)
            : 0
        const sidePad = (24 * dockRoot.liveScaleFactor * dockRoot.axisFitFactor) + shelfSlop
        const expanded = pointerMaskWaveExpanded
        const activeAxisSpan = expanded
            ? Math.ceil(dockRoot.baseRowWidth + sidePad + Math.max(88 * dockRoot.liveScaleFactor, dockRoot.maxIconsExpansion * 0.72))
            : Math.ceil(dockRoot.baseRowWidth + sidePad + (8 * dockRoot.liveScaleFactor))
        const axisOffsetDepth = dockRoot.dockLayoutVertical ? Math.abs(dockRoot.liveDockOffsetX) : Math.abs(dockRoot.liveDockOffsetY)
        const visibleRestDepth = visibleRestDepthPx()
        const restReach = Math.max(
            16,
            Math.ceil(visibleRestDepth + ((dockRoot.liveDockMargin + 2) * dockRoot.liveScaleFactor) + axisOffsetDepth)
        )
        const baseEx = Math.round(dockRoot.dockVerticalMotionSlopPx)
        const axisDepth = dockRoot.dockLayoutVertical ? winW : winH
        const minMaskBand = Math.min(axisDepth, Math.max(12, Math.min(DockConstants.pointerMaskMinMarginPx, restReach)))
        const maxEx = Math.max(0, axisDepth - minMaskBand)
        const ex = Math.min(maxEx, expanded ? baseEx : Math.max(baseEx, axisDepth - restReach))

        if (dockRoot.dockLayoutVertical) {
            const maskH = Math.min(winH, Math.max(DockConstants.pointerMaskMinMarginPx, activeAxisSpan))
            const maskY = Math.max(0, Math.min(winH - maskH, Math.round((winH - maskH) * 0.5 + dockRoot.liveDockOffsetY)))
            let maskX = 0
            let maskW = winW
            if (ex > 0) {
                if (dockRoot.liveDockEdge === 2) {
                    maskW = Math.max(10, winW - ex)
                } else if (dockRoot.liveDockEdge === 3) {
                    maskX = Math.min(winW - 10, ex)
                    maskW = winW - maskX
                }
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
        let hMaskH = winH
        if (ex > 0) {
            if (dockRoot.liveDockEdge === 1) {
                hMaskH = Math.max(10, winH - ex)
            } else {
                hMaskY = Math.min(winH - 10, ex)
                hMaskH = winH - hMaskY
            }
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
