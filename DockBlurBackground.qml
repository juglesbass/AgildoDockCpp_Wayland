import QtQuick
import QtQuick.Window

// Fundo da dock: blur KWin, estilos Padrão/Vidro e menu de contexto.
Rectangle {
    id: dockBg

    required property var dockRoot
    required property var dockContainer
    required property var waveAmpAnim

    signal surfaceContextMenuRequested(var surface, real globalX, real globalY)

    anchors.horizontalCenter: (dockRoot.liveDockEdge === 0 || dockRoot.liveDockEdge === 1) ? parent.horizontalCenter : undefined
    anchors.verticalCenter: (dockRoot.liveDockEdge === 2 || dockRoot.liveDockEdge === 3) ? parent.verticalCenter : undefined
    anchors.bottom: dockRoot.liveDockEdge === 0 ? parent.bottom : undefined
    anchors.top: dockRoot.liveDockEdge === 1 ? parent.top : undefined
    anchors.left: dockRoot.liveDockEdge === 2 ? parent.left : undefined
    anchors.right: dockRoot.liveDockEdge === 3 ? parent.right : undefined
    anchors.bottomMargin: dockRoot.liveDockEdge === 0
            ? Math.round((dockRoot.liveDockMargin * dockRoot.liveScaleFactor) - dockContainer.startupOffsetY + dockRoot.liveDockOffsetY)
            : 0
    anchors.topMargin: dockRoot.liveDockEdge === 1
            ? Math.round((dockRoot.liveDockMargin * dockRoot.liveScaleFactor) + dockContainer.startupOffsetY + dockRoot.liveDockOffsetY)
            : 0
    anchors.leftMargin: dockRoot.liveDockEdge === 2
            ? Math.round((dockRoot.liveDockMargin * dockRoot.liveScaleFactor) + dockRoot.liveDockOffsetX)
            : 0
    anchors.rightMargin: dockRoot.liveDockEdge === 3
            ? Math.round((dockRoot.liveDockMargin * dockRoot.liveScaleFactor) - dockRoot.liveDockOffsetX)
            : 0
    transform: Translate {
        x: (dockRoot.liveDockEdge === 0 || dockRoot.liveDockEdge === 1) ? Math.round(dockRoot.liveDockOffsetX) : 0
        y: (dockRoot.liveDockEdge === 2 || dockRoot.liveDockEdge === 3) ? Math.round(dockRoot.liveDockOffsetY) : 0
    }

    readonly property real sidePad: 24 * dockRoot.liveScaleFactor
    readonly property real waveMultiplier: (dockRoot.liveWaveInertia === 0) ? 3.0 : 4.2
    readonly property real maxWaveExtraWidth: dockRoot.wavePeakDeltaPx * waveMultiplier * dockRoot.liveScaleFactor * dockRoot.liveWaveIntensity

    readonly property real edgeContractFactor: {
        var lx = dockRoot.logicalMouseX
        if (lx < 0 || lx > dockRoot.baseRowWidth) return 1.0;
        var edgeThreshold = dockRoot.baseStride * 2.5
        var distFromEdge = Math.min(lx, dockRoot.baseRowWidth - lx)
        if (distFromEdge >= edgeThreshold) return 1.0;
        var norm = Math.max(0.0, Math.min(1.0, distFromEdge / edgeThreshold))
        return 0.15 + (0.85 * Math.sin(norm * (Math.PI / 2)))
    }

    readonly property real rawBgSpan: dockRoot.animatedBaseRowWidth + sidePad + (maxWaveExtraWidth * edgeContractFactor * dockRoot.waveAmplitude)
    readonly property int dockSpanEvenPx: {
        var w = Math.round(rawBgSpan)
        if ((w & 1) !== 0)
            w += 1
        return w
    }
    readonly property real barThickness: Math.round(dockRoot.dockBarHeightPx * dockRoot.liveScaleFactor)

    readonly property bool waveBlurAnimating: dockRoot.waveBlurAnimating

    property int blurLastSentW: -1
    property int blurLastSentH: -1
    property int blurLastSentX: -1
    property int blurLastSentY: -1
    property int blurLastSentRadius: -1
    property int blurStableCx: -1
    property int blurStableCy: -1
    property bool waveBlurLayerHold: false

    Timer {
        id: waveBlurLayerHoldTimer
        interval: 48
        repeat: false
        onTriggered: dockBg.waveBlurLayerHold = false
    }

    layer.enabled: false

    function resetBlurCache() {
        blurLastSentW = -1
        blurLastSentH = -1
        blurLastSentX = -1
        blurLastSentY = -1
        blurLastSentRadius = -1
    }

    function syncBlurAfterStyleChange() {
        resetBlurCache()
        updateBlurNative(true)
    }

    function readBlurRectFromScene(bw, bh) {
        var p = dockBg.mapToItem(null, 0, 0)
        var radius = Math.min(
            Math.round(dockBg.radius),
            Math.floor(Math.min(bw, bh) / 2)
        )
        return {
            x: Math.round(p.x),
            y: Math.round(p.y),
            radius: radius
        }
    }

    function flushCollapseBlur() {
        syncBlurAfterStyleChange()
    }

    Connections {
        target: dockRoot.waveAmpAnim
        function onRunningChanged() {
            if ((dockRoot.waveAmpAnim && dockRoot.waveAmpAnim.running) || dockRoot.dockHovered)
                return
            if (dockRoot.waveAmplitude < 0.05)
                dockBg.flushCollapseBlur()
        }
    }

    function invalidateBlurGeometry() {
        requestBlurUpdate()
    }

    Connections {
        target: dockRoot
        function onDockRetractedChanged() {
            if (dockRoot.dockRetracted) {
                resetBlurCache()
                taskBackend.clearBlurRegion()
            }
        }
        function onWaveBlurAnimatingChanged() {
            blurThrottleTimer.stop()
            if (dockRoot.waveBlurAnimating) {
                if (dockRoot.dockHovered) {
                    waveBlurLayerHoldTimer.stop()
                    waveBlurLayerHold = false
                }
                blurLastSentW = -1
                blurLastSentH = -1
                blurStableCx = Math.round(dockRoot.width / 2) + Math.round(dockRoot.liveDockOffsetX)
                blurStableCy = Math.round(dockRoot.height / 2) + Math.round(dockRoot.liveDockOffsetY)
            } else {
                blurStableCx = -1
                blurStableCy = -1
                if (dockRoot.dockHovered) {
                    waveBlurLayerHold = true
                    waveBlurLayerHoldTimer.restart()
                } else {
                    waveBlurLayerHoldTimer.stop()
                    waveBlurLayerHold = false
                    blurLastSentW = -1
                    blurLastSentH = -1
                }
            }
            updateBlurNative(true)
            if (!dockRoot.dockHovered)
                dockBg.flushCollapseBlur()
        }
    }

    // Canto superior esquerdo da barra em coordenadas da janela.
    //
    // O mapToItem nao cria ligacoes sozinho, por isso as dependencias sao lidas
    // de proposito antes da chamada: a barra cresce a partir do centro durante a
    // onda, e uma origem desactualizada faria a lente deslizar sobre o fundo.
    readonly property real sceneOriginX: {
        dockBg.x; dockBg.width; dockRoot.liveDockOffsetX; dockRoot.liveDockEdge
        dockContainer.startupOffsetY
        return dockBg.mapToItem(null, 0, 0).x
    }
    readonly property real sceneOriginY: {
        dockBg.y; dockBg.height; dockRoot.liveDockOffsetY; dockRoot.liveDockEdge
        dockContainer.startupOffsetY
        return dockBg.mapToItem(null, 0, 0).y
    }
    // Posição Y final de repouso (sem startupOffsetY): evita que a DockGlassLens recorte/recarregue
    // a textura do wallpaper várias vezes durante o deslize inicial da doca (elimina piscada!).
    readonly property real restSceneOriginY: sceneOriginY
        - ((dockRoot.liveDockEdge === 0 || dockRoot.liveDockEdge === 1) ? dockContainer.startupOffsetY : 0)

    // A leitura do wallpaper ativa para a lente Liquid Glass, cor de destaque dinâmica ou contraste adaptativo da barra superior.
    Binding {
        target: wallpaperSource
        property: "active"
        value: (dockBg.bgIsGlass && dockRoot.liveGlassLens && dockRoot.livePresetName === "Liquid Glass")
               || dockRoot.liveAccentMode === 5
               || (dockRoot.liveTopBarEnabled && dockRoot.liveTopBarAdaptiveContrast)
    }
    Binding {
        target: wallpaperSource
        property: "outputName"
        value: Screen.name
    }

    readonly property bool bgIsFlat: dockRoot.liveBg3dStyle === 0
    readonly property bool bgIsGlass: dockRoot.liveBg3dStyle !== 0
    readonly property bool isLiquidGlass: bgIsGlass && dockRoot.livePresetName === "Liquid Glass"

    // Contraste adaptativo estilo macOS Tahoe baseado na luminosidade real da faixa do wallpaper.
    property real adaptiveWallLum: (isLiquidGlass && typeof wallpaperSource !== "undefined" && wallpaperSource)
                                   ? wallpaperSource.dockStripLuminance
                                   : 0.35
    Behavior on adaptiveWallLum {
        NumberAnimation { duration: 420; easing.type: Easing.InOutQuad }
    }
    readonly property real brightBgFactor: isLiquidGlass
                                           ? Math.max(0.0, Math.min(1.0, (adaptiveWallLum - 0.48) / 0.38))
                                           : 0.0

    width: dockRoot.dockLayoutVertical ? barThickness : dockSpanEvenPx
    height: dockRoot.dockLayoutVertical ? dockSpanEvenPx : barThickness

    color: "transparent"
    radius: Math.round(dockRoot.liveDockRadius * dockRoot.liveScaleFactor)
    border.color: isLiquidGlass && brightBgFactor > 0.01
                  ? Qt.rgba(1.0 - (0.72 * brightBgFactor),
                            1.0 - (0.72 * brightBgFactor),
                            1.0 - (0.70 * brightBgFactor),
                            Math.max(0.18, dockRoot.liveBorderGlow * (1.0 - (0.25 * brightBgFactor))))
                  : Qt.rgba(1, 1, 1, dockRoot.liveBorderGlow)
    border.width: Math.max(1, Math.round(dockRoot.liveBorderWidth))
    antialiasing: true
    clip: true

    Timer {
        id: blurThrottleTimer
        interval: 16
        repeat: false
        onTriggered: dockBg.updateBlurNative()
    }

    function requestBlurUpdate() {
        if (waveBlurAnimating)
            return
        if (!blurThrottleTimer.running)
            blurThrottleTimer.start()
    }

    function updateBlurNative(immediate) {
        if (immediate === undefined)
            immediate = false

        if (dockRoot.liveBg3dStyle === 0 || dockRoot.dockRetracted || dockRoot.dockSurfaceRetracted || dockRoot.dockHiddenForFullscreen) {
            resetBlurCache()
            taskBackend.clearBlurRegion()
            return
        }

        var bw = Math.round(dockBg.width)
        var bh = Math.round(dockBg.height)
        if (bw < 10 || bh < 10)
            return
        var rect = readBlurRectFromScene(bw, bh)
        var bx = rect.x
        var by = rect.y
        var radius = rect.radius

        if (bw === blurLastSentW && bh === blurLastSentH
                && bx === blurLastSentX && by === blurLastSentY
                && radius === blurLastSentRadius)
            return

        blurLastSentW = bw
        blurLastSentH = bh
        blurLastSentX = bx
        blurLastSentY = by
        blurLastSentRadius = radius
        taskBackend.setBlurRegion(bx, by, bw, bh, radius,
                                  immediate || waveBlurAnimating || dockRoot.rowSpanAnimating || dockContainer.startupAnimating)
    }

    onXChanged: {
        if (dockRoot.rowSpanAnimating || dockContainer.startupAnimating)
            updateBlurNative(true)
        else
            requestBlurUpdate()
    }
    onYChanged: {
        if (dockRoot.rowSpanAnimating || dockContainer.startupAnimating)
            updateBlurNative(true)
        else
            requestBlurUpdate()
    }
    onWidthChanged: {
        if (waveBlurAnimating || dockRoot.rowSpanAnimating)
            updateBlurNative(true)
        else
            requestBlurUpdate()
    }
    onHeightChanged: {
        if (waveBlurAnimating || dockRoot.rowSpanAnimating)
            updateBlurNative(true)
        else
            requestBlurUpdate()
    }
    onRadiusChanged: requestBlurUpdate()

    Component.onCompleted: syncBlurAfterStyleChange()

    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: Math.max(0, dockBg.radius - 1)
        visible: dockBg.bgIsFlat
        color: Qt.rgba(dockRoot.themeColors.dockR, dockRoot.themeColors.dockG, dockRoot.themeColors.dockB,
                        dockRoot.liveBgOpacity)
        antialiasing: true
    }

    // Substrato do vidro: piso de alfa da superficie.
    //
    // O compositor descarta do desfoque os pixels cuja alfa fica abaixo do
    // ignore_alpha. O gradiente abaixo multiplica a alfa da COR pela opacidade
    // do utilizador, e nos presets muito transparentes as duas atenuacoes
    // somam-se: o Liquid Glass usa #0AFFFFFF (alfa 0.039) a 14% de opacidade,
    // o que da' 0.0055 no meio da barra -- abaixo do limiar. O resultado era
    // uma faixa horizontal a meio da doca onde o wallpaper aparecia nitido,
    // com as extremidades desfocadas: os tais "buracos sem blur".
    //
    // Este substrato garante um minimo uniforme e constante (nao segue o
    // slider de opacidade, senao voltaria o mesmo problema). A 3% de branco e'
    // impercetivel sobre o desfoque, mas chega para o compositor tratar a
    // superficie inteira como pintada.
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: Math.max(0, dockBg.radius - 1)
        visible: dockBg.bgIsGlass
        antialiasing: true
        color: dockBg.brightBgFactor > 0.02
               ? Qt.rgba(0.04, 0.05, 0.08, 0.03 + (0.14 * dockBg.brightBgFactor))
               : Qt.rgba(1, 1, 1, 0.03)
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: Math.max(0, dockBg.radius - 1)
        visible: dockBg.bgIsGlass
        antialiasing: true
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop {
                position: 0.0
                color: Qt.tint(
                    dockRoot.liveGradientColorA,
                    Qt.rgba(1, 1, 1, Math.max(0.0, dockRoot.liveGradientMix * 0.26)))
            }
            GradientStop {
                position: 0.38
                color: Qt.tint(dockRoot.liveGradientColorB, Qt.rgba(1, 1, 1, 0.03))
            }
            GradientStop {
                position: 0.72
                color: Qt.tint(dockRoot.liveGradientColorB, Qt.rgba(0, 0, 0, 0.03))
            }
            GradientStop {
                position: 1.0
                color: Qt.tint(
                    dockRoot.liveGradientColorC,
                    Qt.rgba(0, 0, 0, Math.max(0.0, 0.16 - (dockRoot.liveGradientMix * 0.20))))
            }
        }
        opacity: dockRoot.liveBgOpacity
    }

    // Vidro refractado: o wallpaper visto atraves da doca.
    //
    // So' no Liquid Glass, como as outras camadas deste preset. Ficou um tempo
    // ligada em qualquer estilo de vidro e estava errado: o Vidro Escuro, o
    // Catppuccin e os outros sao foscos por definicao -- a graca deles e' o
    // fundo desaparecer atras do desfoque, nao atravessar a barra.
    DockGlassLens {
        anchors.fill: parent
        anchors.margins: 1
        visible: dockBg.bgIsGlass && dockRoot.liveGlassLens
                 && dockRoot.livePresetName === "Liquid Glass"
        dockRoot: dockBg.dockRoot
        dockBg: dockBg
        intensity: dockRoot.liveGlassLensIntensity
    }

    // Brilho da face superior.
    //
    // Era uma faixa larga -- 42% da altura a 12% de branco -- e fazia sentido
    // antes da lente, quando o vidro nao tinha outro relevo. Com o fundo a
    // atravessar a barra passou a atrapalhar: branco chapado por cima de vidro
    // le'-se como embaciado, nao como brilho. Encurtada e enfraquecida, fica
    // perto da quina, que e' onde o vidro realmente apanha a luz.
    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: Math.max(1, Math.round(parent.height * 0.24))
        anchors.margins: 1
        radius: Math.max(0, dockBg.radius - 1)
        visible: dockBg.bgIsGlass && dockRoot.livePresetName === "Liquid Glass"
        antialiasing: true
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.055 * (1.0 - (0.35 * dockBg.brightBgFactor))) }
            GradientStop { position: 0.45; color: Qt.rgba(1, 1, 1, 0.012 * (1.0 - (0.35 * dockBg.brightBgFactor))) }
            GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
        }
    }

    // ---- Vidro Liquido: realce especular que acompanha o cursor -------------
    //
    // O que distingue o Liquid Glass do Tahoe de um simples fosco nao e' a
    // transparencia -- e' o vidro REAGIR. A luz desloca-se com o olhar, a borda
    // acende onde a atencao esta'. A camada estatica acima ja' dava o brilho
    // superior; faltava o movimento, que e' o que o olho le' como vidro grosso.
    //
    // Nota honesta sobre o limite: refractar o WALLPAPER por tras e' impossivel
    // daqui. A doca e' uma superficie LayerShell e nunca recebe os pixels que o
    // compositor desenha atras dela -- o blur que se ve' e' o Hyprland, nao o
    // app. Isto simula a resposta do material, nao a refraccao do fundo.
    Rectangle {
        id: specular
        anchors.fill: parent
        anchors.margins: 1
        radius: Math.max(0, dockBg.radius - 1)
        visible: dockBg.bgIsGlass && dockRoot.livePresetName === "Liquid Glass"
        antialiasing: true

        // Posicao do cursor ao longo da barra, em 0..1.
        readonly property real px: {
            const w = dockRoot.baseRowWidth
            if (w <= 0) return 0.5
            return Math.max(0.0, Math.min(1.0, dockRoot.logicalMouseX / w))
        }
        // Metade da largura do realce. Segue o raio da onda para o brilho e a
        // ampliacao dos icones crescerem juntos, em vez de parecerem dois
        // efeitos independentes sobrepostos.
        readonly property real halo: Math.max(0.10, Math.min(0.32,
                                     0.16 * dockRoot.liveWaveRadiusFactor / 3.0))

        // So' acende quando o rato esta' sobre a doca; a waveAmplitude ja' faz
        // essa transicao suavemente, por isso reaproveita-se em vez de criar
        // outra animacao com tempo proprio.
        opacity: dockRoot.waveAmplitude

        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop {
                position: Math.max(0.0, specular.px - specular.halo)
                color: Qt.rgba(1, 1, 1, 0.0)
            }
            GradientStop {
                position: specular.px
                color: Qt.rgba(1, 1, 1, 0.14)
            }
            GradientStop {
                position: Math.min(1.0, specular.px + specular.halo)
                color: Qt.rgba(1, 1, 1, 0.0)
            }
        }
    }

    // Sombra interna no rodape: da' espessura ao material. Sem ela o vidro
    // parece uma folha pintada em vez de um bloco com profundidade.
    Rectangle {
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 1
        height: Math.max(1, Math.round(parent.height * 0.30))
        radius: Math.max(0, dockBg.radius - 1)
        visible: dockBg.bgIsGlass && dockRoot.livePresetName === "Liquid Glass"
        antialiasing: true
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.0) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.18 + (0.10 * dockBg.brightBgFactor)) }
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.RightButton
        onClicked: (mouse) => {
            if (mouse.button === Qt.RightButton) {
                const rel = dockBg.mapToItem(null, mouse.x, mouse.y)
                dockBg.surfaceContextMenuRequested(dockBg, rel.x, rel.y)
            }
        }
    }
}
