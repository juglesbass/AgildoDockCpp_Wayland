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
    readonly property bool animateStyleTransition: dockRoot.presetTransitionActive && dockRoot.liveAnimationProfile !== 3
    property real edgeMarginPx: bgIsHyprNotch ? 0 : Math.round(dockRoot.liveDockMargin * dockRoot.liveScaleFactor)
    Behavior on edgeMarginPx {
        enabled: dockBg.animateStyleTransition
        NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
    }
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

    readonly property real sidePad: (24 * dockRoot.liveScaleFactor * dockRoot.axisFitFactor) + (shelfSlantPx * 2) + (notchFlarePx * 2)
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
    property real barThickness: dockRoot.effectiveBarThickness
    Behavior on barThickness {
        enabled: dockBg.animateStyleTransition
        NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
    }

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
                // Não força updateBlurNative síncrono enquanto slideNorm ainda é 1.0 (fora da janela),
                // o que disparava clearBlurRegion() + wl_surface_commit fora de fase no quadro 0.
                resetBlurCache()
                scheduleBlurSync()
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

    // A leitura do wallpaper ativa para a lente Liquid Glass, cor de destaque dinâmica, contraste adaptativo da barra superior ou tingimento do tema Hyprland.
    Binding {
        target: wallpaperSource
        property: "active"
        value: (dockBg.isLiquidGlass && dockRoot.liveGlassLens)
               || dockRoot.liveAccentMode === 5
               || (dockRoot.liveTopBarEnabled && dockRoot.liveTopBarAdaptiveContrast)
               || (dockRoot.liveHyprWallpaperTint && (dockRoot.liveBg3dStyle === 5 || (dockRoot.liveTopBarEnabled && dockRoot.liveTopBarStyle === 3)))
    }
    Binding {
        target: wallpaperSource
        property: "outputName"
        value: Screen.name
    }

    readonly property var mat: DockTheme.presetMaterial(dockRoot.livePresetName)
    readonly property bool bgIsFlat: dockRoot.liveBg3dStyle === 0
    readonly property bool bgIsShelf3d: dockRoot.liveBg3dStyle === 4 && !dockRoot.isTaskbarMode
    readonly property bool bgIsHyprNotch: dockRoot.liveBg3dStyle === 5 && !dockRoot.isTaskbarMode
    readonly property bool bgIsGlass: dockRoot.liveBg3dStyle !== 0 && !bgIsShelf3d && !bgIsHyprNotch
    readonly property bool isPremiumTheme: bgIsGlass && (mat.isPremium === true)
    readonly property bool isLiquidGlass: bgIsGlass && (mat.glassLensEnabled === true)
    readonly property color matBorderTint: (isPremiumTheme && mat.borderTint && String(mat.borderTint).length > 0) ? Qt.color(mat.borderTint) : Qt.rgba(1, 1, 1, 1.0)
    readonly property color matSheenColor: isPremiumTheme ? Qt.color(mat.sheenColor) : Qt.rgba(1, 1, 1, 1.0)
    readonly property color matSpotlightColor: isPremiumTheme ? Qt.color(mat.spotlightColor) : Qt.rgba(1, 1, 1, 1.0)
    readonly property real matSheenStrength: isPremiumTheme ? Math.min(1.5, Math.max(0.3, Number(mat.sheenStrength || 1.0))) : 1.0
    readonly property real matSpotlightStrength: isPremiumTheme ? Math.min(1.5, Math.max(0.0, Number(mat.spotlightStrength || 1.0))) : 1.0
    property real shelfSlantPx: (bgIsShelf3d && !dockRoot.dockLayoutVertical)
        ? Math.max(12, Math.min(Math.round(barThickness * 0.65), Math.round(22 * dockRoot.liveScaleFactor)))
        : 0
    Behavior on shelfSlantPx {
        enabled: dockBg.animateStyleTransition
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }
    property real notchFlarePx: bgIsHyprNotch
        ? Math.max(12, Math.min(Math.round(barThickness * 0.36), Math.round(18 * dockRoot.liveScaleFactor)))
        : 0
    Behavior on notchFlarePx {
        enabled: dockBg.animateStyleTransition
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }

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
    Behavior on radius {
        enabled: dockBg.animateStyleTransition
        NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
    }
    border.color: (flushTaskbarEdge || bgIsShelf3d || bgIsHyprNotch)
                  ? Qt.rgba(dockBg.matBorderTint.r, dockBg.matBorderTint.g, dockBg.matBorderTint.b, 0.0)
                  : (isLiquidGlass && brightBgFactor > 0.01
                     ? Qt.rgba(1.0 - (0.72 * brightBgFactor),
                               1.0 - (0.72 * brightBgFactor),
                               1.0 - (0.70 * brightBgFactor),
                               Math.max(0.18, dockRoot.liveBorderGlow * (1.0 - (0.25 * brightBgFactor))))
                     : Qt.rgba(dockBg.matBorderTint.r, dockBg.matBorderTint.g, dockBg.matBorderTint.b, dockRoot.liveBorderGlow))
    Behavior on border.color {
        enabled: dockBg.animateStyleTransition
        ColorAnimation { duration: 220; easing.type: Easing.OutCubic }
    }
    border.width: border.color.a > 0.002 ? Math.max(1, Math.round(dockRoot.liveBorderWidth)) : 0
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
    onBgIsHyprNotchChanged: syncBlurAfterStyleChange()
    onShelfSlantPxChanged: scheduleBlurSync()
    onNotchFlarePxChanged: scheduleBlurSync()

    // Opacidade efetiva mínima no interior da superfície da doca para calibrar o ignore_alpha do Hyprland:
    // corta halos serrilhados nas curvas de temas opacos (ex.: Hyprland Notch 0.88 → 0.36) sem abrir
    // buracos no vidro translúcido (piso 0.045 → ignore_alpha 0.03).
    readonly property real effectiveHyprSurfaceAlpha: {
        if (bgIsHyprNotch) {
            return Math.max(0.04, dockRoot.liveBgOpacity)
        }
        if (bgIsFlat) {
            return Math.max(0.045, dockRoot.liveBgOpacity)
        }
        if (bgIsShelf3d) {
            return 0.045
        }
        const minGradA = Math.min(
            Qt.color(dockRoot.liveGradientColorA).a,
            Qt.color(dockRoot.liveGradientColorB).a,
            Qt.color(dockRoot.liveGradientColorC).a
        )
        return Math.max(0.045, minGradA * dockRoot.liveBgOpacity)
    }

    function syncHyprBlurAlpha() {
        if (typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland) {
            taskBackend.syncHyprBlurIgnoreAlpha(effectiveHyprSurfaceAlpha)
        }
    }

    onEffectiveHyprSurfaceAlphaChanged: syncHyprBlurAlpha()

    Component.onCompleted: {
        syncBlurAfterStyleChange()
        syncHyprBlurAlpha()
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: dockBg.innerMargin
        radius: Math.max(0, dockBg.radius - dockBg.innerMargin)
        opacity: dockBg.bgIsFlat ? 1.0 : 0.0
        visible: opacity > 0.005
        Behavior on opacity {
            enabled: dockBg.animateStyleTransition
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }
        color: Qt.rgba(dockRoot.themeColors.dockR, dockRoot.themeColors.dockG, dockRoot.themeColors.dockB,
                        dockRoot.liveBgOpacity)
        Behavior on color {
            enabled: dockBg.animateStyleTransition
            ColorAnimation { duration: 220; easing.type: Easing.OutCubic }
        }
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
        opacity: (dockBg.bgIsGlass || (dockBg.bgIsFlat && dockRoot.liveBgOpacity < 0.05)) ? 1.0 : 0.0
        visible: opacity > 0.005
        Behavior on opacity {
            enabled: dockBg.animateStyleTransition
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }
        antialiasing: true
        color: dockBg.brightBgFactor > 0.02
               ? Qt.rgba(0.04, 0.05, 0.08, 0.045 + (0.14 * dockBg.brightBgFactor))
               : Qt.rgba(1, 1, 1, 0.045)
    }

    Rectangle {
        id: glassGradientRect
        anchors.fill: parent
        anchors.margins: dockBg.innerMargin
        radius: Math.max(0, dockBg.radius - dockBg.innerMargin)
        opacity: dockBg.bgIsGlass ? dockRoot.liveBgOpacity : 0.0
        visible: opacity > 0.005
        Behavior on opacity {
            enabled: dockBg.animateStyleTransition
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }
        property color gradStopA: Qt.tint(
            dockRoot.liveGradientColorA,
            Qt.rgba(1, 1, 1, Math.max(0.0, dockRoot.liveGradientMix * 0.26)))
        property color gradStopB1: Qt.tint(dockRoot.liveGradientColorB, Qt.rgba(1, 1, 1, 0.03))
        property color gradStopB2: Qt.tint(dockRoot.liveGradientColorB, Qt.rgba(0, 0, 0, 0.03))
        property color gradStopC: Qt.tint(
            dockRoot.liveGradientColorC,
            Qt.rgba(0, 0, 0, Math.max(0.0, 0.16 - (dockRoot.liveGradientMix * 0.20))))
        Behavior on gradStopA { enabled: dockBg.animateStyleTransition; ColorAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on gradStopB1 { enabled: dockBg.animateStyleTransition; ColorAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on gradStopB2 { enabled: dockBg.animateStyleTransition; ColorAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on gradStopC { enabled: dockBg.animateStyleTransition; ColorAnimation { duration: 220; easing.type: Easing.OutCubic } }
        antialiasing: true
        gradient: Gradient {
            orientation: dockRoot.dockLayoutVertical ? Gradient.Horizontal : Gradient.Vertical
            GradientStop { position: 0.0; color: glassGradientRect.gradStopA }
            GradientStop { position: 0.38; color: glassGradientRect.gradStopB1 }
            GradientStop { position: 0.72; color: glassGradientRect.gradStopB2 }
            GradientStop { position: 1.0; color: glassGradientRect.gradStopC }
        }
    }

    Loader {
        id: shelf3dLoader
        anchors.fill: parent
        opacity: dockBg.bgIsShelf3d ? 1.0 : 0.0
        visible: opacity > 0.005
        active: dockBg.bgIsShelf3d || opacity > 0.005
        Behavior on opacity {
            enabled: dockBg.animateStyleTransition
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }
        sourceComponent: DockShelf3dBackground {
            dockRoot: dockBg.dockRoot
            slantPx: dockBg.shelfSlantPx
        }
    }

    Loader {
        id: hyprNotchLoader
        anchors.fill: parent
        opacity: dockBg.bgIsHyprNotch ? 1.0 : 0.0
        visible: opacity > 0.005
        active: dockBg.bgIsHyprNotch || opacity > 0.005
        Behavior on opacity {
            enabled: dockBg.animateStyleTransition
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }
        sourceComponent: DockHyprlandNotchBackground {
            dockRoot: dockBg.dockRoot
            flarePx: dockBg.notchFlarePx
            cornerRadius: dockBg.radius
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

    // Vidro refractado: o wallpaper visto atraves da doca (Liquid Glass, Tahoe Cristal e VisionOS Prisma).
    DockGlassLens {
        anchors.fill: parent
        anchors.margins: dockBg.innerMargin
        visible: dockBg.isLiquidGlass && dockRoot.liveGlassLens
        dockRoot: dockBg.dockRoot
        dockBg: dockBg
        intensity: dockRoot.liveGlassLensIntensity
    }

    // Aura horizontal prismática (exclusivo Temas Premium)
    Rectangle {
        anchors.fill: parent
        anchors.margins: dockBg.innerMargin
        radius: Math.max(0, dockBg.radius - dockBg.innerMargin)
        visible: dockBg.isPremiumTheme && dockBg.mat.prismatic === true
        antialiasing: true
        gradient: Gradient {
            orientation: dockRoot.dockLayoutVertical ? Gradient.Vertical : Gradient.Horizontal
            GradientStop { position: 0.00; color: Qt.rgba(0.35, 0.84, 1.00, 0.055) }
            GradientStop { position: 0.34; color: Qt.rgba(0.76, 0.62, 1.00, 0.055) }
            GradientStop { position: 0.68; color: Qt.rgba(1.00, 1.00, 1.00, 0.040) }
            GradientStop { position: 1.00; color: Qt.rgba(0.35, 0.84, 1.00, 0.045) }
        }
    }

    // Textura sutil metálica escovada (exclusivo Temas Premium)
    Rectangle {
        anchors.fill: parent
        anchors.margins: dockBg.innerMargin
        radius: Math.max(0, dockBg.radius - dockBg.innerMargin)
        visible: dockBg.isPremiumTheme && dockBg.mat.metallic === true
        antialiasing: true
        gradient: Gradient {
            orientation: dockRoot.dockLayoutVertical ? Gradient.Vertical : Gradient.Horizontal
            GradientStop { position: 0.00; color: Qt.rgba(1.0, 1.0, 1.0, 0.060) }
            GradientStop { position: 0.32; color: Qt.rgba(1.0, 1.0, 1.0, 0.015) }
            GradientStop { position: 0.66; color: Qt.rgba(1.0, 1.0, 1.0, 0.050) }
            GradientStop { position: 1.00; color: Qt.rgba(1.0, 1.0, 1.0, 0.010) }
        }
    }

    // Aura horizontal temática suave (exclusivo Temas Premium)
    Rectangle {
        anchors.fill: parent
        anchors.margins: dockBg.innerMargin
        radius: Math.max(0, dockBg.radius - dockBg.innerMargin)
        visible: dockBg.isPremiumTheme && dockBg.mat.ambientWash === true && !dockBg.mat.prismatic && !dockBg.mat.metallic
        antialiasing: true
        gradient: Gradient {
            orientation: dockRoot.dockLayoutVertical ? Gradient.Vertical : Gradient.Horizontal
            GradientStop { position: 0.00; color: Qt.rgba(dockBg.matBorderTint.r, dockBg.matBorderTint.g, dockBg.matBorderTint.b, 0.070) }
            GradientStop { position: 0.50; color: Qt.rgba(dockBg.matBorderTint.r, dockBg.matBorderTint.g, dockBg.matBorderTint.b, 0.025) }
            GradientStop { position: 1.00; color: Qt.rgba(dockBg.matBorderTint.r, dockBg.matBorderTint.g, dockBg.matBorderTint.b, 0.060) }
        }
    }

    // Anel interno refrativo de 1px dosado (exclusivo Temas Premium)
    Rectangle {
        anchors.fill: parent
        anchors.margins: dockBg.innerMargin + 1
        radius: Math.max(0, dockBg.radius - dockBg.innerMargin - 1)
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(dockBg.matSheenColor.r, dockBg.matSheenColor.g, dockBg.matSheenColor.b, dockBg.mat.innerRimAlpha)
        visible: dockBg.isPremiumTheme && !dockBg.flushTaskbarEdge && dockBg.mat.innerRimAlpha > 0.001
        antialiasing: true
    }

    // Brilho suave da face superior (Temas Premium + Liquid Glass clássico)
    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: Math.max(1, Math.round(parent.height * 0.24))
        anchors.margins: dockBg.innerMargin
        radius: Math.max(0, dockBg.radius - dockBg.innerMargin)
        visible: !dockRoot.dockLayoutVertical && (dockBg.isPremiumTheme || dockBg.isLiquidGlass) && !dockBg.flushTaskbarEdge
        antialiasing: true
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop {
                position: 0.0
                color: dockBg.isPremiumTheme
                       ? Qt.rgba(dockBg.matSheenColor.r, dockBg.matSheenColor.g, dockBg.matSheenColor.b,
                                 Math.min(0.10, 0.052 * dockBg.matSheenStrength * (1.0 - (0.35 * dockBg.brightBgFactor))))
                       : Qt.rgba(1, 1, 1, 0.055 * (1.0 - (0.35 * dockBg.brightBgFactor)))
            }
            GradientStop {
                position: 0.50
                color: dockBg.isPremiumTheme
                       ? Qt.rgba(dockBg.matSheenColor.r, dockBg.matSheenColor.g, dockBg.matSheenColor.b,
                                 Math.min(0.03, 0.014 * dockBg.matSheenStrength * (1.0 - (0.35 * dockBg.brightBgFactor))))
                       : Qt.rgba(1, 1, 1, 0.012 * (1.0 - (0.35 * dockBg.brightBgFactor)))
            }
            GradientStop { position: 1.0; color: Qt.rgba(dockBg.matSheenColor.r, dockBg.matSheenColor.g, dockBg.matSheenColor.b, 0.0) }
        }
    }

    // Filete especular luminoso de 1px no topo dosado (exclusivo Temas Premium)
    Rectangle {
        id: dockTopRim
        readonly property int rimInset: dockBg.innerMargin + Math.min(Math.round(parent.width * 0.18), Math.max(8, Math.round(dockBg.radius * 0.55)))
        readonly property real rimAlpha: Math.min(0.36, 0.22 * dockBg.matSheenStrength * (1.0 - (0.30 * dockBg.brightBgFactor)))
        anchors.top: parent.top
        anchors.topMargin: dockBg.innerMargin + 1
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: rimInset
        anchors.rightMargin: rimInset
        height: 1
        visible: !dockRoot.dockLayoutVertical && dockBg.isPremiumTheme && !dockBg.flushTaskbarEdge
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(dockBg.matSheenColor.r, dockBg.matSheenColor.g, dockBg.matSheenColor.b, 0.0) }
            GradientStop { position: 0.25; color: Qt.rgba(dockBg.matSheenColor.r, dockBg.matSheenColor.g, dockBg.matSheenColor.b, dockTopRim.rimAlpha) }
            GradientStop { position: 0.75; color: Qt.rgba(dockBg.matSheenColor.r, dockBg.matSheenColor.g, dockBg.matSheenColor.b, dockTopRim.rimAlpha) }
            GradientStop { position: 1.0; color: Qt.rgba(dockBg.matSheenColor.r, dockBg.matSheenColor.g, dockBg.matSheenColor.b, 0.0) }
        }
    }

    // ---- Realce especular de superfície que acompanha o cursor (Temas Premium + Liquid Glass) ---
    Rectangle {
        id: specular
        anchors.fill: parent
        anchors.margins: dockBg.innerMargin
        radius: Math.max(0, dockBg.radius - dockBg.innerMargin)
        visible: dockBg.isPremiumTheme || dockBg.isLiquidGlass
        antialiasing: true

        // Posicao do cursor ao longo da barra, em 0..1.
        readonly property real px: {
            if (dockRoot.isTaskbarMode) {
                const bgSpan = dockRoot.dockLayoutVertical ? dockBg.height : dockBg.width
                if (bgSpan <= 0) return 0.5
                const rawPos = dockRoot.dockLayoutVertical ? dockRoot.dockMouseY : dockRoot.dockMouseX
                if (rawPos <= DockConstants.mouseInitializedThreshold) return 0.5
                const bgOrigin = dockRoot.dockLayoutVertical ? dockBg.y : dockBg.x
                return Math.max(0.0, Math.min(1.0, (rawPos - bgOrigin) / bgSpan))
            }
            const w = dockRoot.baseRowWidth
            if (w <= 0) return 0.5
            return Math.max(0.0, Math.min(1.0, dockRoot.logicalMouseX / w))
        }
        // Metade da largura do realce. Segue o raio da onda para o brilho e a
        // ampliacao dos icones crescerem juntos.
        readonly property real halo: Math.max(0.10, Math.min(0.32,
                                     0.16 * dockRoot.liveWaveRadiusFactor / 3.0))

        opacity: dockRoot.waveAmplitude

        gradient: Gradient {
            orientation: dockRoot.dockLayoutVertical ? Gradient.Vertical : Gradient.Horizontal
            GradientStop {
                position: Math.max(0.0, specular.px - specular.halo)
                color: Qt.rgba(dockBg.matSpotlightColor.r, dockBg.matSpotlightColor.g, dockBg.matSpotlightColor.b, 0.0)
            }
            GradientStop {
                position: specular.px
                color: dockBg.isPremiumTheme
                       ? Qt.rgba(dockBg.matSpotlightColor.r, dockBg.matSpotlightColor.g, dockBg.matSpotlightColor.b,
                                 Math.min(0.18, 0.105 * dockBg.matSpotlightStrength))
                       : Qt.rgba(1, 1, 1, 0.14)
            }
            GradientStop {
                position: Math.min(1.0, specular.px + specular.halo)
                color: Qt.rgba(dockBg.matSpotlightColor.r, dockBg.matSpotlightColor.g, dockBg.matSpotlightColor.b, 0.0)
            }
        }
    }

    // ---- Edge Spotlight fino de 1px na borda superior acompanhando o cursor (exclusivo Temas Premium) ---
    Rectangle {
        id: edgeSpotlight
        readonly property int edgeInset: dockBg.innerMargin + Math.min(Math.round(parent.width * 0.14), Math.max(6, Math.round(dockBg.radius * 0.45)))
        readonly property real edgePx: specular.px
        readonly property real edgeHalo: Math.max(0.08, specular.halo * 0.75)
        anchors.top: parent.top
        anchors.topMargin: dockBg.innerMargin
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: edgeInset
        anchors.rightMargin: edgeInset
        height: 1
        visible: !dockRoot.dockLayoutVertical && dockBg.isPremiumTheme && !dockBg.flushTaskbarEdge && dockBg.matSpotlightStrength > 0.01
        opacity: dockRoot.waveAmplitude
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop {
                position: Math.max(0.0, edgeSpotlight.edgePx - edgeSpotlight.edgeHalo)
                color: Qt.rgba(dockBg.matSpotlightColor.r, dockBg.matSpotlightColor.g, dockBg.matSpotlightColor.b, 0.0)
            }
            GradientStop {
                position: edgeSpotlight.edgePx
                color: Qt.rgba(dockBg.matSpotlightColor.r, dockBg.matSpotlightColor.g, dockBg.matSpotlightColor.b,
                               Math.min(0.50, 0.34 * dockBg.matSpotlightStrength))
            }
            GradientStop {
                position: Math.min(1.0, edgeSpotlight.edgePx + edgeSpotlight.edgeHalo)
                color: Qt.rgba(dockBg.matSpotlightColor.r, dockBg.matSpotlightColor.g, dockBg.matSpotlightColor.b, 0.0)
            }
        }
    }

    // Sombra interna no rodape: da' espessura ao material em vidro.
    Rectangle {
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: dockBg.innerMargin
        height: Math.max(1, Math.round(parent.height * 0.30))
        radius: Math.max(0, dockBg.radius - dockBg.innerMargin)
        visible: !dockRoot.dockLayoutVertical && (dockBg.isPremiumTheme || dockBg.isLiquidGlass)
        antialiasing: true
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.0) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.16 + (0.10 * dockBg.brightBgFactor)) }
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
