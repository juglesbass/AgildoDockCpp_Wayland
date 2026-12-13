import QtQuick
import QtQuick.Window

// Fundo da dock: blur KWin, estilos Padrão/Vidro e menu de contexto.
Rectangle {
    id: dockBg

    required property var dockRoot
    required property var dockContainer
    required property var waveAmpAnim

    signal surfaceContextMenuRequested(var surface, real globalX, real globalY)

    // Posicionamento explícito em x/y sem âncoras ternárias conflitantes: evita que o dockBg
    // fique esticado ou fora de lugar ao alternar liveDockEdge (inferior ↔ topo ↔ esquerda ↔ direita).
    readonly property real edgeMarginPx: Math.round(dockRoot.liveDockMargin * dockRoot.liveScaleFactor)
    x: dockRoot.isTaskbarMode
       ? 0
       : (dockRoot.liveDockEdge === 2
          ? (edgeMarginPx + Math.round(dockRoot.liveDockOffsetX))
          : (dockRoot.liveDockEdge === 3
             ? (parent.width - width - edgeMarginPx + Math.round(dockRoot.liveDockOffsetX))
             : (((parent.width - width) * 0.5) + Math.round(dockRoot.liveDockOffsetX))))
    y: dockRoot.liveDockEdge === 0
       ? (parent.height - height - edgeMarginPx + dockContainer.startupOffsetY - Math.round(dockRoot.liveDockOffsetY))
       : (dockRoot.liveDockEdge === 1
          ? (edgeMarginPx - dockContainer.startupOffsetY + Math.round(dockRoot.liveDockOffsetY))
          : (((parent.height - height) * 0.5) + Math.round(dockRoot.liveDockOffsetY)))

    readonly property real sidePad: (24 * dockRoot.liveScaleFactor * dockRoot.axisFitFactor) + (shelfSlantPx * 2)
    readonly property bool contentLoaded: dockRoot.dockLayoutVertical
        ? Boolean(dockContainer.mainColumnRef)
        : Boolean(dockContainer.mainRowRef)
    readonly property real actualContentSpan: dockRoot.dockLayoutVertical
        ? (dockContainer.mainColumnRef ? dockContainer.mainColumnRef.height : 0)
        : (dockContainer.mainRowRef ? dockContainer.mainRowRef.width : 0)
    // As zonas de janelas minimizadas já animam a própria largura (slotProgress + divProgress)
    // de 0 px até o tamanho final com spacing 0, então o fundo acompanha-as 1:1 em tempo real
    // sem competir com animatedNonMinBaseRowWidth e sem o "inchaço" ao restaurar uma janela.
    readonly property real effectiveMinimizedSpan: contentLoaded
        ? dockContainer.actualMinimizedSpan
        : ((dockRoot.activeDynamicCount + dockRoot.leftMinCount + dockRoot.rightMinCount) * dockRoot.baseStride
           + (dockRoot.div1Count + dockRoot.leftMinDivCount + dockRoot.rightMinDivCount) * dockRoot.dividerStride)
    readonly property real actualNonMinSpan: contentLoaded
        ? Math.max(0, actualContentSpan - dockContainer.actualMinimizedSpan)
        : 0
    readonly property real nonMinWaveExtraSpan: actualNonMinSpan > 0
        ? Math.max(0, actualNonMinSpan - dockRoot.nonMinBaseRowWidth)
        : 0
    readonly property real rawBgSpan: dockRoot.isTaskbarMode
        ? dockRoot.width
        : Math.min(
              dockRoot.dockLayoutVertical ? Math.max(40, dockRoot.maxWinHeight - 8) : Math.max(40, dockRoot.maxWinWidth - 8),
              dockRoot.animatedNonMinBaseRowWidth
              + effectiveMinimizedSpan
              + nonMinWaveExtraSpan
              + sidePad
          )
    readonly property real barThickness: dockRoot.effectiveBarThickness

    readonly property bool waveBlurAnimating: dockRoot.waveBlurAnimating
    readonly property bool waveActiveMotion: dockRoot.waveActiveMotion

    property int blurLastSentW: -1
    property int blurLastSentH: -1
    property int blurLastSentX: -1
    property int blurLastSentY: -1
    property int blurLastSentRadius: -1
    property int blurLastSentSlant: -9999
    property bool _blurSyncPending: false

    layer.enabled: false

    function resetBlurCache() {
        blurLastSentW = -1
        blurLastSentH = -1
        blurLastSentX = -1
        blurLastSentY = -1
        blurLastSentRadius = -1
        blurLastSentSlant = -9999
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
            if (!dockRoot.dockRetracted) {
                scheduleBlurSync()
            }
        }
        function onDockSurfaceRetractedChanged() {
            if (dockRoot.dockSurfaceRetracted) {
                resetBlurCache()
                taskBackend.clearBlurRegion()
            } else {
                syncBlurAfterStyleChange()
            }
        }
        function onWaveBlurAnimatingChanged() {
            if (!dockRoot.waveBlurAnimating && !dockRoot.dockHovered) {
                dockBg.flushCollapseBlur()
                return
            }
            scheduleBlurSync()
        }
        function onWaveActiveMotionChanged() {
            if (!dockRoot.waveActiveMotion) {
                scheduleBlurSync()
            }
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
    readonly property bool bgIsShelf3d: dockRoot.liveBg3dStyle === 4 && !dockRoot.isTaskbarMode
    readonly property bool bgIsGlass: dockRoot.liveBg3dStyle !== 0 && !bgIsShelf3d
    readonly property bool isLiquidGlass: bgIsGlass && dockRoot.livePresetName === "Liquid Glass"
    readonly property real shelfSlantPx: (bgIsShelf3d && !dockRoot.dockLayoutVertical)
        ? Math.max(12, Math.min(Math.round(barThickness * 0.65), Math.round(22 * dockRoot.liveScaleFactor)))
        : 0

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

    readonly property bool flushTaskbarEdge: dockRoot.isTaskbarMode && dockRoot.liveDockMargin === 0 && dockRoot.liveDockRadius === 0
    readonly property int innerMargin: flushTaskbarEdge ? 0 : 1

    // Largura/altura contínua subpixel na barra visual; arredondamento inteiro ocorre só na região de blur do KWin.
    width: dockRoot.dockLayoutVertical ? barThickness : rawBgSpan
    height: dockRoot.dockLayoutVertical ? rawBgSpan : barThickness

    color: "transparent"
    radius: Math.round(dockRoot.liveDockRadius * dockRoot.liveScaleFactor)
    border.color: isLiquidGlass && brightBgFactor > 0.01
                  ? Qt.rgba(1.0 - (0.72 * brightBgFactor),
                            1.0 - (0.72 * brightBgFactor),
                            1.0 - (0.70 * brightBgFactor),
                            Math.max(0.18, dockRoot.liveBorderGlow * (1.0 - (0.25 * brightBgFactor))))
                  : Qt.rgba(1, 1, 1, dockRoot.liveBorderGlow)
    border.width: (flushTaskbarEdge || bgIsShelf3d) ? 0 : Math.max(1, Math.round(dockRoot.liveBorderWidth))
    antialiasing: true
    clip: true

    // Coalesce por frame via Qt.callLater: executa 1x após width e x das âncoras
    // resolverem juntos no mesmo ciclo de quadro, evitando blur defasado ou fora de fase com 60 Hz.
    function _flushScheduledBlurSync() {
        _blurSyncPending = false
        updateBlurNative(true)
    }

    function scheduleBlurSync() {
        if (typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland)
            return
        if (_blurSyncPending)
            return
        _blurSyncPending = true
        Qt.callLater(_flushScheduledBlurSync)
    }

    function requestBlurUpdate() {
        scheduleBlurSync()
    }

    function updateBlurNative(immediate) {
        if (immediate === undefined)
            immediate = false
        if (immediate)
            _blurSyncPending = false

        if (typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland)
            return

        if (dockRoot.dockSurfaceRetracted || dockRoot.dockHiddenForFullscreen
                || dockRoot.liveBgOpacity >= 0.99) {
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
        var blurSlant = (bgIsShelf3d && !dockRoot.dockLayoutVertical)
            ? (dockRoot.liveDockEdge === 1 ? -Math.round(dockBg.shelfSlantPx) : Math.round(dockBg.shelfSlantPx))
            : 0

        if (bw === blurLastSentW && bh === blurLastSentH
                && bx === blurLastSentX && by === blurLastSentY
                && radius === blurLastSentRadius && blurSlant === blurLastSentSlant)
            return

        blurLastSentW = bw
        blurLastSentH = bh
        blurLastSentX = bx
        blurLastSentY = by
        blurLastSentRadius = radius
        blurLastSentSlant = blurSlant
        taskBackend.setBlurRegion(bx, by, bw, bh, radius,
                                  immediate || waveActiveMotion || dockRoot.rowSpanAnimating || dockContainer.startupAnimating || dockContainer.slideAnimating,
                                  blurSlant)
    }

    onXChanged: scheduleBlurSync()
    onYChanged: scheduleBlurSync()
    onWidthChanged: scheduleBlurSync()
    onHeightChanged: scheduleBlurSync()
    onRadiusChanged: scheduleBlurSync()
    onBgIsShelf3dChanged: syncBlurAfterStyleChange()
    onShelfSlantPxChanged: scheduleBlurSync()

    Component.onCompleted: syncBlurAfterStyleChange()

    Rectangle {
        anchors.fill: parent
        anchors.margins: dockBg.innerMargin
        radius: Math.max(0, dockBg.radius - dockBg.innerMargin)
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
        anchors.margins: dockBg.innerMargin
        radius: Math.max(0, dockBg.radius - dockBg.innerMargin)
        visible: dockBg.bgIsGlass || (dockBg.bgIsFlat && dockRoot.liveBgOpacity < 0.05)
        antialiasing: true
        color: dockBg.brightBgFactor > 0.02
               ? Qt.rgba(0.04, 0.05, 0.08, 0.03 + (0.14 * dockBg.brightBgFactor))
               : Qt.rgba(1, 1, 1, 0.03)
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: dockBg.innerMargin
        radius: Math.max(0, dockBg.radius - dockBg.innerMargin)
        visible: dockBg.bgIsGlass
        antialiasing: true
        gradient: Gradient {
            orientation: dockRoot.dockLayoutVertical ? Gradient.Horizontal : Gradient.Vertical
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

    Loader {
        anchors.fill: parent
        active: dockBg.bgIsShelf3d
        sourceComponent: DockShelf3dBackground {
            dockRoot: dockBg.dockRoot
            slantPx: dockBg.shelfSlantPx
        }
    }

    // Linha divisória sutil no topo da barra quando em modo Windows 11 encostado na borda (margin/radius = 0)
    Rectangle {
        visible: dockBg.flushTaskbarEdge
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: dockRoot.liveDockEdge === 1 ? undefined : parent.top
        anchors.bottom: dockRoot.liveDockEdge === 1 ? parent.bottom : undefined
        height: 1
        color: dockBg.border.color
        z: 5
    }

    // Vidro refractado: o wallpaper visto atraves da doca.
    //
    // So' no Liquid Glass, como as outras camadas deste preset. Ficou um tempo
    // ligada em qualquer estilo de vidro e estava errado: o Vidro Escuro, o
    // Catppuccin e os outros sao foscos por definicao -- a graca deles e' o
    // fundo desaparecer atras do desfoque, nao atravessar a barra.
    DockGlassLens {
        anchors.fill: parent
        anchors.margins: dockBg.innerMargin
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
        anchors.margins: dockBg.innerMargin
        radius: Math.max(0, dockBg.radius - dockBg.innerMargin)
        visible: !dockRoot.dockLayoutVertical && dockBg.bgIsGlass && dockRoot.livePresetName === "Liquid Glass"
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
        anchors.margins: dockBg.innerMargin
        radius: Math.max(0, dockBg.radius - dockBg.innerMargin)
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
            orientation: dockRoot.dockLayoutVertical ? Gradient.Vertical : Gradient.Horizontal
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
        anchors.margins: dockBg.innerMargin
        height: Math.max(1, Math.round(parent.height * 0.30))
        radius: Math.max(0, dockBg.radius - dockBg.innerMargin)
        visible: !dockRoot.dockLayoutVertical && dockBg.bgIsGlass && dockRoot.livePresetName === "Liquid Glass"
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
