import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Window
import org.kde.kirigami as Kirigami
import QtCore

Window {
    id: root

    // Accessible: só em tipos derivados de Item — ver dockContainer.

    // Métricas nomeadas (geometria da onda e da barra)
    readonly property real dockWaveRadiusStrideFactor: liveWaveRadiusFactor
    readonly property real dockBarHeightPx: liveDockThickness
    readonly property real dockRevealBandPx: 36

    property real liveScaleFactor: 1.0
    property real liveIconSpacing: 10.0
    property real liveDockMargin: 5.0
    property real liveBgOpacity: 0.66
    property real liveMinIconSize: 45.0
    property real liveMaxIconSize: 75.0
    // Zoom máximo em % acima do ícone base (teto 100% = no máximo o dobro do mínimo)
    readonly property real maxIconZoomPercentCap: 100.0
    readonly property real liveMaxIconZoomPercent: liveMinIconSize > 0
    ? Math.max(0, Math.min(maxIconZoomPercentCap, ((liveMaxIconSize / liveMinIconSize) - 1.0) * 100.0))
    : 0

    function clampMaxIconSizeForZoomCap() {
        var lo = liveMinIconSize
        var hi = lo * (1.0 + maxIconZoomPercentCap / 100.0)
        liveMaxIconSize = Math.max(lo, Math.min(liveMaxIconSize, hi))
    }

    function setLiveMaxIconZoomPercent(pct) {
        var p = Math.max(0, Math.min(maxIconZoomPercentCap, pct))
        liveMaxIconSize = liveMinIconSize * (1.0 + p / 100.0)
    }

    onLiveMinIconSizeChanged: clampMaxIconSizeForZoomCap()
    property int liveThemeMode: 0 // 0 Escuro, 1 Claro, 2 Noite Azul, 3 Ametista
    property int liveAccentMode: 0 // 0 Ciano, 1 Roxo, 2 Verde, 3 Laranja, 4 Rosa
    property real liveWaveIntensity: 1.0 // 0.6..1.0 (máx. 100%)
    property real liveDockRadius: 22.0 // px base antes da escala
    property real liveDockThickness: 68.0
    property bool liveMonochromeIcons: false
    property int liveIndicatorStyle: 0 // 0 ponto, 1 linha, 2 barra, 3 sublinhado, 4 pulso
    property real liveIndicatorScale: 1.0
    property int liveBg3dStyle: 3 // 0 padrão, 3 vidro (1/2 legado migrado para 3)

    function normalizeBg3dStyle(style) {
        if (style === 1 || style === 2)
            return 3
            return style === 0 ? 0 : 3
    }
    property string liveGradientColorA: "#111111"
    property string liveGradientColorB: "#191D22"
    property string liveGradientColorC: "#1E1E1E"
    property real liveGradientMix: 0.65
    // liveGradientAngle removido — propriedade sem efeito visual (gradiente é sempre vertical)
    property real liveBorderWidth: 1.0
    property real liveBorderGlow: 0.24
    property real liveShadowStrength: 0.30

    // Lente de vidro: refracta o wallpaper no rebordo. Ver DockGlassLens.qml.
    property bool liveGlassLens: true
    property real liveGlassLensIntensity: 0.55
    property int liveAppMenuIconSize: 84
    property int liveAnimationProfile: 0 // 0 suave, 1 rapido, 2 elastico, 3 sem animacao
    property real liveWaveRadiusFactor: 3.15
    property real liveWaveFalloff: 1.0
    property int liveWaveInertia: 1 // 0: Rápida/macOS, 1: Suave (Padrão), 2: Amanteigada
    property real liveLaunchBounceIntensity: 1.0
    property bool liveAutoThemeByActiveApp: false
    property bool liveFollowSystemTheme: false
    property bool liveDockEditMode: false
    property int liveDockEdge: 0 // 0 baixo, 1 topo, 2 esquerda, 3 direita
    property string liveDockScreenName: "" // "" = Principal, "__active__" = Monitor ativo, ou nome do output
    readonly property bool dockLayoutVertical: liveDockEdge === 2 || liveDockEdge === 3
    property int draggingPinnedIndex: -1
    property int draggingTargetIndex: -1
    property real liveDockOffsetX: 0
    property real liveDockOffsetY: 0
    property int liveLeftClickAction: 0 // 0 padrao, 1 menu, 2 nova janela
    property int liveMiddleClickAction: 2 // 0 padrao, 1 fechar, 2 nova janela, 3 minimizar
    property int liveRightClickAction: 1 // 0 padrao, 1 menu
    property string liveToggleDockShortcut: "Ctrl+Alt+D"
    property string liveOpenSettingsShortcut: "Meta+D"
    property int liveScrollWheelAction: 0
    property int liveDownloadProgressDisplayMode: 2 // 0 navegador, 1 pasta, 2 macOS (ícone do arquivo)
    property bool liveScheduleThemeEnabled: false
    property int liveDayThemeMode: 1
    property int liveNightThemeMode: 0
    property int liveNightStartHour: 18
    property int liveDayStartHour: 7
    property string liveProfilesJson: "{}"
    property string liveWidgetsJson: "[]"
    property string livePresetName: "Dark Glass"
    property bool settingsApplied: false
    property var customizationUndoStack: []
    property var customizationRedoStack: []

    // ── Propriedades de tema derivadas de DockTheme (singleton) ──
    readonly property var themeColors: DockTheme.themePalette(liveThemeMode)
    readonly property var accentColors: (liveAccentMode === 5 && typeof wallpaperSource !== "undefined" && wallpaperSource)
                                        ? { idle: wallpaperSource.accentColor, focus: wallpaperSource.accentFocusColor }
                                        : DockTheme.accentPalette(liveAccentMode)
    readonly property color accentFocus: accentColors.focus
    readonly property color accentIdle: accentColors.idle
    readonly property color accentGlow: accentFocus
    readonly property color themeTextPrimary: themeColors.textPrimary
    readonly property color themeTextSecondary: themeColors.textSecondary
    readonly property color themeDivider: themeColors.divider
    readonly property color themeMenuBg: themeColors.menuBg
    readonly property color themeMenuBorder: themeColors.menuBorder
    readonly property color themeMenuHover: themeColors.menuHover
    readonly property color themeTipBg: themeColors.tipBg
    readonly property color themeTipBorder: themeColors.tipBorder
    readonly property color themeDockBorder: themeColors.dockBorder
    readonly property color themeDockTopLine: themeColors.dockTopLine

    function animationDuration(baseMs) {
        return DockTheme.animationDuration(baseMs, liveAnimationProfile)
    }

    function applyThemeForCommand(cmd) {
        if (!liveAutoThemeByActiveApp) return
        var rule = appRuleForCommand(cmd)
        if (rule && rule.themeMode !== undefined) {
            liveThemeMode = rule.themeMode
        }
        if (rule && rule.accentMode !== undefined) {
            liveAccentMode = rule.accentMode
        }
    }

    DockAppRules {
        id: appRules
        dockRoot: root
    }

    DockModelsStore {
        id: modelsStore
        dockRoot: root
    }

    DockPhysicsState {
        id: physicsState
        dockRoot: root
        globalHover: globalHover
    }

    readonly property alias dockBg: dockContainer.dockBgRef

    readonly property alias appRules: appRules
    property alias liveAppRulesJson: appRules.liveAppRulesJson
    property alias liveCustomCommandsJson: appRules.liveCustomCommandsJson

    readonly property alias modelsStore: modelsStore
    readonly property alias launcherModel: modelsStore.launcherModel
    readonly property alias appModel: modelsStore.appModel
    readonly property alias dynamicModel: modelsStore.dynamicModel
    readonly property alias minimizedModel: modelsStore.minimizedModel
    readonly property alias systemModel: modelsStore.systemModel
    readonly property int systemPreMinCount: modelsStore.systemPreMinCount
    readonly property int systemTrashCount: modelsStore.systemTrashCount
    readonly property alias ghostClearTimer: modelsStore.ghostClearTimer

    function isTrashSystemEntry(item) { return modelsStore.isTrashSystemEntry(item) }
    function systemPreRank(sysIndex) { return modelsStore.systemPreRank(sysIndex) }
    function systemTrashRank(sysIndex) { return modelsStore.systemTrashRank(sysIndex) }

    readonly property alias physicsState: physicsState
    property alias dockMouseX: physicsState.dockMouseX
    property alias dockMouseY: physicsState.dockMouseY
    property alias logicalMouseX: physicsState.logicalMouseX
    property alias dockHovered: physicsState.dockHovered
    property alias waveAmplitude: physicsState.waveAmplitude
    property alias dockRetracted: physicsState.dockRetracted

    // Altura da superficie LayerShell. NAO acompanha o dockRetracted de imediato.
    //
    // Antes, a altura da janela era ligada direto ao dockRetracted, e por isso
    // mudava de 207px para 41px no MESMO instante em que o deslize comecava: a
    // doca era cortada de golpe e so' depois "deslizava" dentro de uma janela
    // que ja' nao a continha. Era a saida seca.
    //
    // Agora a ordem e' a do macOS:
    //   revelar  -> a superficie cresce PRIMEIRO, depois a doca desliza para dentro
    //   ocultar  -> a doca desliza para fora PRIMEIRO, a superficie encolhe no fim
    // Quem devolve este valor ao fim do deslize e' o Behavior em DockContainer.qml.
    property bool dockSurfaceRetracted: false

    property alias dockAutoHideLatched: physicsState.dockAutoHideLatched
    property alias waveBlurAnimating: physicsState.waveBlurAnimating
    property alias waveActiveMotion: physicsState.waveActiveMotion
    property alias waveAmpAnim: physicsState.waveAmpAnim
    property alias autoHideDockTimer: physicsState.autoHideDockTimer
    property alias waveCollapseTimer: physicsState.waveCollapseTimer
    property alias isDraggingOverDock: physicsState.isDraggingOverDock

    function _processHoverPoint(px, py) { physicsState._processHoverPoint(px, py) }
    function setWaveAnchorLogicalX(x) { physicsState.setWaveAnchorLogicalX(x) }
    function applyDockRetractedState() { physicsState.applyDockRetractedState() }
    function restartAutoHideTimer() { physicsState.restartAutoHideTimer() }
    function dockRevealEdgeHovered() { return physicsState.dockRevealEdgeHovered() }

    function unpinApp(indexToRemove) { return modelsStore.unpinApp(indexToRemove) }
    function populatePinnedAppsFromJson(rawJson) { return modelsStore.populatePinnedAppsFromJson(rawJson) }
    function finalizeDynamicRemove(cmd) { return modelsStore.finalizeDynamicRemove(cmd) }
    function saveLastSeenDynamic() { return modelsStore.saveLastSeenDynamic() }
    function loadLastSeenDynamic() { return modelsStore.loadLastSeenDynamic() }
    function clearGhostApps() { return modelsStore.clearGhostApps() }
    function clearDynamicModel() { return modelsStore.clearDynamicModel() }
    function clearMinimizedModel() { return modelsStore.clearMinimizedModel() }
    function finalizeMinimizedRemove(uuid) { return modelsStore.finalizeMinimizedRemove(uuid) }
    function updateMinimizedWindows() { return modelsStore.updateMinimizedWindows() }
    function reloadCustomWidgets() { return modelsStore.reloadCustomWidgets() }
    function isCommandPinned(cmd) { return modelsStore.isCommandPinned(cmd) }
    function updateDynamicApps() { return modelsStore.updateDynamicApps() }
    function saveApps() { return modelsStore.saveApps() }
    function systemModelContainsCmd(cmd) { return modelsStore.systemModelContainsCmd(cmd) }
    function addPinnedAppFromDesktopUrl(urlStr) { return modelsStore.addPinnedAppFromDesktopUrl(urlStr) }
    function addWidgetShortcutFromDesktopUrlInfo(info) { return modelsStore.addWidgetShortcutFromDesktopUrlInfo(info) }
    function addWidgetShortcutFromDesktopUrl(urlStr) { return modelsStore.addWidgetShortcutFromDesktopUrl(urlStr) }
    function addFolderStackFromUrl(urlStr) { return modelsStore.addFolderStackFromUrl(urlStr) }
    function addPlasmoidFromDropInfo(info) { return modelsStore.addPlasmoidFromDropInfo(info) }
    function isItemInDock(info) { return modelsStore.isItemInDock(info) }
    function removeAppOrWidget(info) { return modelsStore.removeAppOrWidget(info) }

    function customCommandsFor(cmd) { return appRules.customCommandsFor(cmd) }
    function normalizeAppCommandKey(cmd) { return appRules.normalizeAppCommandKey(cmd) }
    function appRuleForCommand(cmd) { return appRules.appRuleForCommand(cmd) }
    function effectiveLeftClickAction(cmd) { return appRules.effectiveLeftClickAction(cmd) }
    function effectiveMiddleClickAction(cmd) { return appRules.effectiveMiddleClickAction(cmd) }
    function effectiveRightClickAction(cmd) { return appRules.effectiveRightClickAction(cmd) }
    function setAppClickRule(cmd, field, value) { return appRules.setAppClickRule(cmd, field, value) }
    function migrateAppRulesJson() { return appRules.migrateAppRulesJson() }

    function openSettingsGlobal() {
        settingsUnloadTimer.stop()
        if (!settingsWinLoader.active) {
            settingsWinLoader.active = true
        } else if (settingsWinLoader.item) {
            settingsWinLoader.item.show()
            settingsWinLoader.item.raise()
            settingsWinLoader.item.requestActivate()
        }
    }

    function toggleDockGlobal() {
        root.visible = !root.visible
        if (root.visible) {
            root.raise()
            root.requestActivate()
        }
    }

    function syncGlobalShortcuts() {
        if (typeof globalShortcuts !== "undefined" && globalShortcuts) {
            globalShortcuts.setOpenSettingsShortcut(liveOpenSettingsShortcut)
            globalShortcuts.setToggleDockShortcut(liveToggleDockShortcut)
        }
    }

    function pushCustomizationHistory() {
        let snap = JSON.stringify({
            scale: liveScaleFactor, spacing: liveIconSpacing, margin: liveDockMargin, opacity: liveBgOpacity,
            min: liveMinIconSize, max: liveMaxIconSize, theme: liveThemeMode, accent: liveAccentMode,
            wave: liveWaveIntensity, radius: liveDockRadius, bgStyle: liveBg3dStyle, gradA: liveGradientColorA,
            gradB: liveGradientColorB, gradC: liveGradientColorC, gradMix: liveGradientMix, borderW: liveBorderWidth,
            borderGlow: liveBorderGlow, shadow: liveShadowStrength, indStyle: liveIndicatorStyle,
            mono: liveMonochromeIcons, edge: liveDockEdge, offX: liveDockOffsetX, offY: liveDockOffsetY
        })
        customizationUndoStack.push(snap)
        if (customizationUndoStack.length > DockConstants.maxUndoStackDepth) customizationUndoStack.shift()
        customizationRedoStack = []
    }

    function restoreCustomizationSnapshot(snap, fromUndo) {
        try {
            let s = JSON.parse(snap)
            if (fromUndo) {
                customizationRedoStack.push(JSON.stringify({
                    scale: liveScaleFactor, spacing: liveIconSpacing, margin: liveDockMargin, opacity: liveBgOpacity,
                    min: liveMinIconSize, max: liveMaxIconSize, theme: liveThemeMode, accent: liveAccentMode,
                    wave: liveWaveIntensity, radius: liveDockRadius, bgStyle: liveBg3dStyle, gradA: liveGradientColorA,
                    gradB: liveGradientColorB, gradC: liveGradientColorC, gradMix: liveGradientMix, borderW: liveBorderWidth,
                    borderGlow: liveBorderGlow, shadow: liveShadowStrength, indStyle: liveIndicatorStyle,
                    mono: liveMonochromeIcons, edge: liveDockEdge, offX: liveDockOffsetX, offY: liveDockOffsetY
                }))
            } else {
                customizationUndoStack.push(JSON.stringify({
                    scale: liveScaleFactor, spacing: liveIconSpacing, margin: liveDockMargin, opacity: liveBgOpacity,
                    min: liveMinIconSize, max: liveMaxIconSize, theme: liveThemeMode, accent: liveAccentMode,
                    wave: liveWaveIntensity, radius: liveDockRadius, bgStyle: liveBg3dStyle, gradA: liveGradientColorA,
                    gradB: liveGradientColorB, gradC: liveGradientColorC, gradMix: liveGradientMix, borderW: liveBorderWidth,
                    borderGlow: liveBorderGlow, shadow: liveShadowStrength, indStyle: liveIndicatorStyle,
                    mono: liveMonochromeIcons, edge: liveDockEdge, offX: liveDockOffsetX, offY: liveDockOffsetY
                }))
            }
            liveScaleFactor = s.scale; liveIconSpacing = s.spacing; liveDockMargin = s.margin; liveBgOpacity = s.opacity
            liveMinIconSize = s.min; liveMaxIconSize = s.max
            clampMaxIconSizeForZoomCap()
            liveThemeMode = s.theme; liveAccentMode = s.accent
            liveWaveIntensity = s.wave; liveDockRadius = s.radius; liveBg3dStyle = normalizeBg3dStyle(s.bgStyle)
            liveGradientColorA = s.gradA; liveGradientColorB = s.gradB; liveGradientColorC = s.gradC
            liveGradientMix = s.gradMix; liveBorderWidth = s.borderW; liveBorderGlow = s.borderGlow
            liveShadowStrength = s.shadow; liveIndicatorStyle = s.indStyle; liveMonochromeIcons = s.mono
            liveDockEdge = s.edge; liveDockOffsetX = s.offX; liveDockOffsetY = s.offY
            updateZone()
        } catch (e) {
            taskBackend.debugLog("ui", "Falha ao restaurar snapshot de customização.")
        }
    }

    function undoCustomization() {
        if (customizationUndoStack.length === 0) return
            let snap = customizationUndoStack.pop()
            restoreCustomizationSnapshot(snap, true)
    }

    function redoCustomization() {
        if (customizationRedoStack.length === 0) return
            let snap = customizationRedoStack.pop()
            restoreCustomizationSnapshot(snap, false)
    }

    function applyAppearancePreset(presetName) {
        // Os valores vivem em DockTheme.appearancePresets(). Antes eram cinco
        // ramos de if/else aqui e cinco botoes escritos a mao na janela de
        // configuracoes: acrescentar um tema obrigava a editar os dois.
        const t = DockTheme.presetById(presetName)
        if (!t)
            return

        pushCustomizationHistory()
        livePresetName = presetName

        if (!liveFollowSystemTheme) {
            liveThemeMode = t.themeMode
        } else {
            syncThemeWithSystem()
        }
        liveAccentMode = t.accent
        liveBg3dStyle = t.bg3d
        liveIndicatorStyle = t.indicator
        liveMonochromeIcons = t.mono
        liveBgOpacity = t.opacity
        liveGradientMix = t.mix
        liveBorderGlow = t.glow
        liveShadowStrength = t.shadow
        liveGradientColorA = t.a
        liveGradientColorB = t.b
        liveGradientColorC = t.c
        updateZone()
        dockBg.syncBlurAfterStyleChange()
    }

    function applyScheduledThemeByClock() {
        if (liveFollowSystemTheme) {
            syncThemeWithSystem()
            return
        }
        if (!liveScheduleThemeEnabled) return
            const hour = (new Date()).getHours()
            const isNight = (hour >= liveNightStartHour || hour < liveDayStartHour)
            liveThemeMode = isNight ? liveNightThemeMode : liveDayThemeMode
    }

    function syncThemeWithSystem() {
        if (!liveFollowSystemTheme || typeof taskBackend === "undefined" || !taskBackend) {
            return
        }
        if (taskBackend.systemPrefersDark) {
            if (liveThemeMode === 1) {
                liveThemeMode = (liveNightThemeMode === 1) ? 0 : liveNightThemeMode
            }
        } else {
            liveThemeMode = 1
        }
    }

    // Cópias “live” só para a janela de configurações
    property bool liveBehaviorAutoHide: false
    property bool liveBehaviorDodgeWindows: false
    property bool liveBehaviorHideInFullscreen: true
    property bool liveBehaviorKeepAppsFocused: false
    property bool liveBehaviorWindowOverviewOnRefocus: true
    property bool liveBehaviorShowUnpinnedApps: true
    property bool liveBehaviorRememberRecentApps: false
    property bool liveBehaviorFilterCurrentDesktop: false
    property int liveBehaviorAutoHideDelayMs: 900
    property int liveMinimizedWindowsPosition: 2 // 0 = desativado, 1 = esquerda, 2 = direita (macOS)
    property bool liveShowWindowPreviews: false

    // Barra Superior Liquid Glass (integrada)
    property bool liveTopBarEnabled: true
    property int liveTopBarStyle: 0 // 0 = Clássica (macOS Full-Width), 1 = Flutuante (Ilha)
    property int liveTopBarHeight: 26
    property real liveTopBarOpacity: 0.24
    property int liveTopBarClockPosition: 0 // 0 = Direita (macOS), 1 = Centro
    property bool liveTopBarShowGlobalMenu: true
    property bool liveTopBarShowTray: true
    property bool liveTopBarShowMedia: true
    property bool liveTopBarShowWorkspaces: true
    property bool liveTopBarShowSeconds: false
    property bool liveTopBarHideInFullscreen: true
    property bool liveTopBarDodgeMaximized: false
    property bool liveTopBarAutoHide: false
    property bool liveTopBarDoNotDisturb: false
    property bool liveTopBarShowSearch: true
    property bool liveTopBarShowNotifications: true
    property bool liveTopBarAdaptiveContrast: true
    property int liveTopBarRevealDelayMs: 180
    property bool liveTopBarShowHardwareMonitor: true
    property bool liveTopBarShowOsd: true
    property bool liveTopBarShowWeather: false
    property string liveTopBarWeatherCity: ""

    readonly property bool dockHiddenForFullscreen: root.liveBehaviorHideInFullscreen
        && typeof taskBackend !== "undefined" && taskBackend !== null
        && taskBackend.activeWindowFullscreen
        && !(settingsWin && settingsWin.visible)
        && !root.isAppMenuOpen
        && !root.isWidgetPickerOpen

    function computeDesiredExclusiveZonePx() {
        var pureAutoHide = root.liveBehaviorAutoHide && !root.liveBehaviorDodgeWindows
        var dodgingMaximized = root.liveBehaviorAutoHide && root.liveBehaviorDodgeWindows
            && typeof taskBackend !== "undefined" && taskBackend !== null
            && taskBackend.activeWindowMaximized
        var dodgingActive = !root.liveBehaviorAutoHide && root.liveBehaviorDodgeWindows
            && typeof taskBackend !== "undefined" && taskBackend !== null
            && taskBackend.activeWindowCoversWorkArea
        if (root.dockRetracted || pureAutoHide || root.dockHiddenForFullscreen || dodgingMaximized || dodgingActive) {
            return 0
        }
        return Math.round(root.effectiveBarThickness + root.liveDockMargin * root.liveScaleFactor)
    }

    Timer {
        id: fullscreenRestoreSettleTimer
        interval: 80
        repeat: false
        onTriggered: {
            if (!root.dockHiddenForFullscreen) {
                root.updateZone()
                root.refreshPointerInputMask()
                root.refreshDockBlur()
            }
        }
    }

    onDockHiddenForFullscreenChanged: {
        if (typeof taskBackend === "undefined" || !taskBackend) {
            return
        }
        if (dockHiddenForFullscreen) {
            fullscreenRestoreSettleTimer.stop()
            hideDockIconTip()
            hideWindowPreviewImmediate()
            if (iconContextMenu && iconContextMenu.visible) {
                iconContextMenu.closeMenu()
            }
            if (folderStackLoader.active && folderStackLoader.item && folderStackLoader.item.visible) {
                folderStackLoader.item.closeStack()
            }
            root.dockRetracted = true
            taskBackend.setDockFullscreenHidden(true, 0)
        } else {
            applyDockRetractedState()
            var restoreZone = computeDesiredExclusiveZonePx()
            taskBackend.setDockFullscreenHidden(false, restoreZone)
            updateZone()
            refreshPointerInputMask()
            Qt.callLater(refreshDockBlur)
            fullscreenRestoreSettleTimer.restart()
        }
    }

    onLiveTopBarEnabledChanged: {
        if (typeof topBarBackend !== "undefined" && topBarBackend) {
            topBarBackend.enabled = liveTopBarEnabled
        }
    }
    onLiveTopBarShowGlobalMenuChanged: {
        if (typeof topBarBackend !== "undefined" && topBarBackend) {
            topBarBackend.globalMenuEnabled = liveTopBarShowGlobalMenu
        }
    }
    onLiveTopBarShowHardwareMonitorChanged: {
        if (typeof topBarBackend !== "undefined" && topBarBackend) {
            topBarBackend.hardwareMonitorEnabled = liveTopBarShowHardwareMonitor
        }
    }
    onLiveTopBarShowOsdChanged: {
        if (typeof topBarBackend !== "undefined" && topBarBackend) {
            topBarBackend.osdEnabled = liveTopBarShowOsd
        }
    }
    onLiveTopBarShowWeatherChanged: {
        if (typeof topBarBackend !== "undefined" && topBarBackend) {
            topBarBackend.weatherEnabled = liveTopBarShowWeather
        }
    }
    onLiveTopBarWeatherCityChanged: {
        if (typeof topBarBackend !== "undefined" && topBarBackend) {
            topBarBackend.weatherManualCity = liveTopBarWeatherCity
        }
    }

    onLiveFollowSystemThemeChanged: syncThemeWithSystem()
    onLiveBehaviorFilterCurrentDesktopChanged: {
        if (typeof taskBackend !== "undefined" && taskBackend) {
            taskBackend.filterByCurrentDesktop = liveBehaviorFilterCurrentDesktop
        }
        updateDynamicApps()
        updateMinimizedWindows()
    }

    onLiveBehaviorKeepAppsFocusedChanged: applyLayerShellFromSettings()
    onLiveBehaviorDodgeWindowsChanged: applyDockRetractedState()
    onLiveBehaviorAutoHideChanged: {
        restartAutoHideTimer()
        applyDockRetractedState()
    }
    onLiveBehaviorAutoHideDelayMsChanged: restartAutoHideTimer()

    property bool dockContextMenuOpen: false

    onDockRetractedChanged: {
        // Ao revelar, a superficie precisa de espaco ANTES de a doca entrar;
        // ao ocultar, quem encolhe e' o fim do deslize (DockContainer.qml).
        if (!root.dockRetracted) {
            root.dockSurfaceRetracted = false
            applyPointerInputMaskNow()
        }
    }

    onLiveDockEditModeChanged: {
        // Legado: preferência antiga; reordenação é sempre por arrasto (estilo macOS).
        if (liveDockEditMode) {
            liveDockEditMode = false
            dockSettings.dockEditMode = false
        }
    }

    function showIconContextMenu(anchorItem, data) {
        hideWindowPreviewImmediate()
        iconContextMenuUnloadTimer.stop()
        if (folderStackLoader.active && folderStackLoader.item && folderStackLoader.item.visible) {
            folderStackLoader.item.closeStack()
        }
        if (iconContextMenuLoader.active && iconContextMenuLoader.item) {
            iconContextMenuLoader.item.openForIcon(anchorItem, data)
            return
        }
        _pendingIconCtxArgs = { kind: "icon", anchorItem: anchorItem, data: data }
        iconContextMenuLoader.active = true
    }

    function showDockSurfaceContextMenu(anchorItem, globalX, globalY) {
        hideWindowPreviewImmediate()
        iconContextMenuUnloadTimer.stop()
        if (folderStackLoader.active && folderStackLoader.item && folderStackLoader.item.visible) {
            folderStackLoader.item.closeStack()
        }
        if (iconContextMenuLoader.active && iconContextMenuLoader.item) {
            iconContextMenuLoader.item.openForSurface(anchorItem, globalX, globalY)
            return
        }
        _pendingIconCtxArgs = { kind: "surface", anchorItem: anchorItem, globalX: globalX, globalY: globalY }
        iconContextMenuLoader.active = true
    }

    function setDockEdge(edge) {
        var clamped = Math.max(0, Math.min(3, edge))
        liveDockEdge = clamped
        dockSettings.dockEdge = clamped
        if (typeof dockSettings.sync === "function")
            dockSettings.sync()
        updateZone()
    }



    function lockDockForContextMenu(locked, anchorLogicalX) {
        dockContextMenuOpen = locked
        if (locked) {
            waveCollapseTimer.stop()
            waveAmplitude = 0
            if (anchorLogicalX !== undefined && !isNaN(anchorLogicalX) && anchorLogicalX >= 0) {
                setWaveAnchorLogicalX(anchorLogicalX)
            }
            hideDockIconTip()
            applyPointerInputMaskNow()
        } else {
            if (dockHovered) {
                waveAmplitude = 1.0
            } else {
                waveCollapseTimer.restart()
            }
            applyPointerInputMaskNow()
        }
    }

    onLiveDockOffsetXChanged: pointerMaskDebouncer.restart()
    onLiveDockOffsetYChanged: pointerMaskDebouncer.restart()

    onLiveScaleFactorChanged: {
        if ((settingsWin && settingsWin.visible) || root.isAppMenuOpen) {
            root.dockRetracted = false
            root.dockAutoHideLatched = false
            autoHideDockTimer.stop()
        }
        updateZone()
        dockBg.invalidateBlurGeometry()
    }
    onLiveDockMarginChanged: {
        updateZone()
        dockBg.invalidateBlurGeometry()
    }
    onLiveDockThicknessChanged: {
        updateZone()
        dockBg.invalidateBlurGeometry()
    }

    onLiveMaxIconSizeChanged: {
        updateZone()
        dockBg.invalidateBlurGeometry()
    }
    onLiveIconSpacingChanged: {
        updateZone()
        dockBg.invalidateBlurGeometry()
        pointerMaskDebouncer.restart()
    }
    onLiveWaveIntensityChanged: dockBg.invalidateBlurGeometry()
    onLiveWaveRadiusFactorChanged: dockBg.invalidateBlurGeometry()
    onLiveBg3dStyleChanged: Qt.callLater(function() { dockBg.syncBlurAfterStyleChange() })

    // --- MAPA MATEMÁTICO BÁSICO ---
    readonly property real _rawBaseMinSize: root.liveMinIconSize * root.liveScaleFactor
    readonly property real _rawBaseSpacing: root.liveIconSpacing * root.liveScaleFactor
    readonly property real _rawBaseItemPadding: DockConstants.baseItemPaddingPx * root.liveScaleFactor
    readonly property real _rawBaseItemWidth: _rawBaseMinSize + _rawBaseItemPadding
    readonly property real _rawBaseStride: _rawBaseItemWidth + _rawBaseSpacing
    readonly property real _rawDividerWidth: _rawBaseStride * DockConstants.dividerWidthRatio
    readonly property real _rawEstTotalSpan: (totalItemsCount * _rawBaseItemWidth)
        + (Math.max(0, totalItemsCount + totalDivCount - 1) * _rawBaseSpacing)
        + (totalDivCount * _rawDividerWidth)
        + (24 * root.liveScaleFactor)
    // Autoajuste estilo macOS: só reduz suavemente quando há ícones demais para o comprimento da borda
    // (ex.: 20 ícones na doca vertical em 960 px lógicos), evitando cortar ícones e estourar o blur.
    readonly property real axisFitFactor: {
        var usable = Math.max(240, (dockLayoutVertical ? maxWinHeight : maxWinWidth) - 28)
        if (_rawEstTotalSpan <= usable) return 1.0
        return Math.max(0.45, usable / _rawEstTotalSpan)
    }

    property real baseMinSize: _rawBaseMinSize * axisFitFactor
    property real baseSpacing: _rawBaseSpacing * axisFitFactor
    readonly property real trashPreSpacing: systemTrashCount > 0
        ? Math.max(baseSpacing, 8.0 * liveScaleFactor * axisFitFactor)
        : 0
    readonly property real trashGapExtraPx: systemTrashCount > 0
        ? Math.max(0, trashPreSpacing - baseSpacing)
        : 0
    property real baseItemPadding: _rawBaseItemPadding * axisFitFactor
    property real baseItemWidth: baseMinSize + baseItemPadding
    property real baseStride: baseItemWidth + baseSpacing
    readonly property real effectiveBarThickness: Math.round(root.dockBarHeightPx * root.liveScaleFactor * axisFitFactor)

    property real dividerWidth: baseStride * DockConstants.dividerWidthRatio
    property real dividerStride: dividerWidth + baseSpacing
    property int div1Count: dynamicModel.count > 0 ? 1 : 0
    property int div2Count: systemModel.count > 0 ? 1 : 0
    property int leftMinCount: liveMinimizedWindowsPosition === 1 ? modelsStore.activeMinimizedCount : 0
    property int rightMinCount: liveMinimizedWindowsPosition === 2 ? modelsStore.activeMinimizedCount : 0
    property int leftMinDivCount: leftMinCount > 0 ? 1 : 0
    // Estilo macOS: quando já existe a divisória da zona direita (Downloads/Lixeira), as miniaturas
    // ficam entre Downloads e Lixeira sem criar uma segunda divisória.
    property int rightMinDivCount: (rightMinCount > 0 && systemModel.count === 0) ? 1 : 0
    // Contagens animadas na mesma curva do slot: evitam que Downloads/Reciclagem e a onda
    // teletransportem no frame 0 ao clicar numa miniatura para restaurar a janela.
    property real animatedLeftMinCount: leftMinCount
    property real animatedRightMinCount: rightMinCount
    property real animatedLeftMinDivCount: leftMinDivCount
    property real animatedRightMinDivCount: rightMinDivCount

    Behavior on animatedLeftMinCount {
        enabled: root.liveAnimationProfile !== 3 && !(settingsWin && settingsWin.visible)
        NumberAnimation {
            duration: root.animationDuration(DockConstants.dockSlotOpenDurationMs)
            easing.type: Easing.Bezier
            easing.bezierCurve: DockConstants.dockSlotOpenBezier
        }
    }
    Behavior on animatedRightMinCount {
        enabled: root.liveAnimationProfile !== 3 && !(settingsWin && settingsWin.visible)
        NumberAnimation {
            duration: root.animationDuration(DockConstants.dockSlotOpenDurationMs)
            easing.type: Easing.Bezier
            easing.bezierCurve: DockConstants.dockSlotOpenBezier
        }
    }
    Behavior on animatedLeftMinDivCount {
        enabled: root.liveAnimationProfile !== 3 && !(settingsWin && settingsWin.visible)
        NumberAnimation {
            duration: root.animationDuration(DockConstants.dockSlotOpenDurationMs)
            easing.type: Easing.Bezier
            easing.bezierCurve: DockConstants.dockSlotOpenBezier
        }
    }
    Behavior on animatedRightMinDivCount {
        enabled: root.liveAnimationProfile !== 3 && !(settingsWin && settingsWin.visible)
        NumberAnimation {
            duration: root.animationDuration(DockConstants.dockSlotOpenDurationMs)
            easing.type: Easing.Bezier
            easing.bezierCurve: DockConstants.dockSlotOpenBezier
        }
    }

    property real leftMinOffsetPx: (animatedLeftMinCount * baseStride) + (animatedLeftMinDivCount * dividerStride)
    property int totalDivCount: div1Count + div2Count + leftMinDivCount + rightMinDivCount
    property real dividersWidth: totalDivCount * dividerWidth

    property int totalItemsCount: modelsStore.totalItemsCount
    property int nonMinItemsCount: launcherModel.count + appModel.count + dynamicModel.count + systemModel.count
    property int nonMinDivCount: div1Count + div2Count
    property real nonMinBaseRowWidth: (nonMinItemsCount * baseItemWidth)
        + (Math.max(0, nonMinItemsCount + nonMinDivCount - 1) * baseSpacing)
        + (nonMinDivCount * dividerWidth)
        + trashGapExtraPx
    property real baseRowWidth: (totalItemsCount * baseItemWidth) + (Math.max(0, totalItemsCount + totalDivCount - 1) * baseSpacing) + dividersWidth + trashGapExtraPx
    readonly property real logicalRowSpan: nonMinBaseRowWidth
        + ((animatedLeftMinCount + animatedRightMinCount) * baseStride)
        + ((animatedLeftMinDivCount + animatedRightMinDivCount) * dividerStride)
    property real animatedNonMinBaseRowWidth: nonMinBaseRowWidth
    property int activeMinimizedAnimCount: 0
    readonly property bool minimizedSlotAnimating: activeMinimizedAnimCount > 0 || dockContainer.minimizedDivAnimating
    readonly property bool rowSpanAnimating: baseRowSpanAnim.running || minimizedSlotAnimating

    function beginMinimizedSlotAnim() {
        activeMinimizedAnimCount += 1
    }

    function endMinimizedSlotAnim() {
        activeMinimizedAnimCount = Math.max(0, activeMinimizedAnimCount - 1)
    }

    onMinimizedSlotAnimatingChanged: {
        if (!minimizedSlotAnimating) {
            dockBg.syncBlurAfterStyleChange()
            pointerMaskDebouncer.restart()
            Qt.callLater(function() { root.syncMinimizedZoneGeometry(true) })
            root.scheduleWinSpanShrinkIfNeeded()
        }
    }

    Behavior on animatedNonMinBaseRowWidth {
        enabled: root.liveAnimationProfile !== 3 && !(settingsWin && settingsWin.visible)
        NumberAnimation {
            id: baseRowSpanAnim
            duration: root.animationDuration(280)
            easing.type: Easing.OutCubic
            onRunningChanged: {
                if (!running) {
                    dockBg.syncBlurAfterStyleChange()
                    pointerMaskDebouncer.restart()
                    Qt.callLater(function() { root.syncMinimizedZoneGeometry(true) })
                    root.scheduleWinSpanShrinkIfNeeded()
                }
            }
        }
    }

    readonly property alias mainRowRef: dockContainer.mainRowRef
    readonly property alias mainColumnRef: dockContainer.mainColumnRef



    readonly property int maxWinWidth: root.screen ? root.screen.width : DockConstants.fallbackScreenWidthPx
    readonly property int maxWinHeight: root.screen ? root.screen.height : DockConstants.fallbackScreenHeightPx

    readonly property real wavePeakDeltaPx: Math.max(0, root.liveMaxIconSize - root.liveMinIconSize)
    property real maxIconsExpansion: root.wavePeakDeltaPx * DockConstants.waveExpansionMultiplier * root.liveScaleFactor * root.axisFitFactor

    readonly property real dockIconTopOverflowPx: Math.max(
        0,
        (Math.max(root.liveMinIconSize, root.liveMaxIconSize) * root.liveScaleFactor * root.axisFitFactor)
        - root.effectiveBarThickness
        + (DockConstants.dockTopOverflowOffsetPx * root.liveScaleFactor)
    )

    readonly property real dockVerticalMotionSlopPx: DockConstants.motionSlopBufferPx * root.liveScaleFactor

    // Matemática global blindada contra retornos `undefined` durante animações
    property real dividerExtraHitArea: Math.max(0, (Math.max(root.liveMinIconSize, root.liveMaxIconSize) * root.liveScaleFactor * root.axisFitFactor * root.waveAmplitude) - root.effectiveBarThickness + (DockConstants.dockTopOverflowOffsetPx * root.liveScaleFactor))

    // Janela Layer Shell: folga estabilizada em degraus (evita redimensionar a superfície Wayland
    // e realocar buffers EGL 4K ao minimizar/restaurar janelas; cliques fora da barra atravessam via input region).
    readonly property real winEdgeSlopPx: Math.max(
        DockConstants.minWinEdgeSlopPx * root.liveScaleFactor,
        root.wavePeakDeltaPx * root.liveScaleFactor * DockConstants.wavePeakSlopMultiplier,
        root.baseStride * DockConstants.strideSlopRatio
    )

    readonly property real requiredWinSpan: Math.max(
        DockConstants.minDockWindowDimensionPx,
        baseRowWidth + maxIconsExpansion + (winEdgeSlopPx * 2)
    )
    readonly property int maxAxisWinSpan: dockLayoutVertical ? maxWinHeight : maxWinWidth
    readonly property int winSpanBucketStepPx: Math.max(192, Math.round(baseStride * 4))
    readonly property int _initialBucketedWinSpan: {
        var cap = Math.max(DockConstants.minDockWindowDimensionPx, Math.floor(maxAxisWinSpan / 2) * 2)
        var padded = requiredWinSpan + (winSpanBucketStepPx * 0.8)
        var bucketed = Math.ceil(padded / winSpanBucketStepPx) * winSpanBucketStepPx
        return Math.min(cap, Math.max(DockConstants.minDockWindowDimensionPx, Math.round(bucketed / 2) * 2))
    }
    property int _latchedWinSpan: 0
    readonly property int effectiveWinSpan: {
        var cap = Math.max(DockConstants.minDockWindowDimensionPx, Math.floor(maxAxisWinSpan / 2) * 2)
        var needed = Math.min(cap, Math.max(DockConstants.minDockWindowDimensionPx, Math.ceil(requiredWinSpan / 2) * 2))
        var cur = _latchedWinSpan > 0 ? Math.min(cap, _latchedWinSpan) : _initialBucketedWinSpan
        return Math.max(cur, needed)
    }

    function scheduleWinSpanShrinkIfNeeded() {
        var cap = Math.max(DockConstants.minDockWindowDimensionPx, Math.floor(maxAxisWinSpan / 2) * 2)
        var needed = Math.min(cap, Math.max(DockConstants.minDockWindowDimensionPx, Math.ceil(requiredWinSpan / 2) * 2))
        if (_latchedWinSpan <= 0) {
            _latchedWinSpan = _initialBucketedWinSpan
            return
        }
        if (needed > _latchedWinSpan) {
            winSpanShrinkTimer.stop()
            _latchedWinSpan = _initialBucketedWinSpan
            return
        }
        if ((_latchedWinSpan - needed) > (winSpanBucketStepPx * 1.5)) {
            winSpanShrinkTimer.restart()
        } else {
            winSpanShrinkTimer.stop()
        }
    }

    onRequiredWinSpanChanged: {
        scheduleWinSpanShrinkIfNeeded()
        if (!rowSpanAnimating) {
            pointerMaskDebouncer.restart()
        }
    }
    onMaxAxisWinSpanChanged: {
        winSpanShrinkTimer.stop()
        _latchedWinSpan = _initialBucketedWinSpan
    }
    onDockLayoutVerticalChanged: {
        winSpanShrinkTimer.stop()
        _latchedWinSpan = _initialBucketedWinSpan
    }

    Timer {
        id: winSpanShrinkTimer
        interval: 2500
        repeat: false
        onTriggered: {
            if (root.rowSpanAnimating || root.waveBlurAnimating || root.dockHovered) {
                restart()
                return
            }
            root._latchedWinSpan = root._initialBucketedWinSpan
        }
    }

    readonly property real dockExpandedHeight: Math.round(
        root.effectiveBarThickness
        + (root.liveDockMargin * root.liveScaleFactor)
        + root.dockIconTopOverflowPx
        + root.dockVerticalMotionSlopPx
    )

    // Simétrica à altura horizontal: garante espaço suficiente para a onda, tooltips laterais e máscara de ponteiro.
    readonly property int dockExpandedVerticalWidth: Math.min(
        maxWinWidth,
        Math.max(DockConstants.minVerticalDockWidthPx, root.dockExpandedHeight)
    )
    width: dockLayoutVertical
    ? (root.dockSurfaceRetracted ? root.dockPeekHeight : root.dockExpandedVerticalWidth)
    : root.effectiveWinSpan

    // Faixa fina (5px lógicos) quando retraída: permite clicar livremente na barra inferior do Dolphin/navegador
    // e revela a doca instantaneamente ao encostar o cursor na borda do monitor (estilo macOS).
    readonly property real dockPeekHeight: Math.max(4, Math.round(6 * root.liveScaleFactor))

    // Deslocamento visual ao recolher (Translate no dockContainer); garante saída 100% fora da tela.
    readonly property real dockRetractSlidePixels: Math.max(
        0,
        (dockLayoutVertical ? root.dockExpandedVerticalWidth : root.dockExpandedHeight) - root.dockPeekHeight,
        Math.round(root.effectiveBarThickness + (root.liveDockMargin * root.liveScaleFactor)) + 14
    )

    height: dockLayoutVertical
    ? root.effectiveWinSpan
    : (root.dockSurfaceRetracted ? root.dockPeekHeight : root.dockExpandedHeight)

    onHeightChanged: {
        pointerMaskDebouncer.restart()
    }
    onWidthChanged: {
        pointerMaskDebouncer.restart()
    }

    // A altura da superficie e o deslize do conteudo animam AO MESMO TEMPO e
    // desenham, juntos, a mesma coisa aos olhos: a borda superior da doca.
    // Enquanto cada um usava a sua curva -- aqui OutCubic, ali OutBack -- a
    // posicao visivel era a soma de duas curvas diferentes, e o movimento saia
    // tremido. Agora ambos seguem o mesmo easing e a mesma duracao, por perfil.
    //
    // O overshoot fica de fora da altura de proposito: no perfil elastico, uma
    // ultrapassagem para baixo encolheria a janela abaixo da faixa de espreita
    // e cortaria a doca. O ressalto vive no deslize, que e' onde se ve.
    Behavior on height {
        // Desligado quando a duracao e' 0: sem isto ficava a maquinaria de
        // animacao a correr para nada a cada mudanca de altura.
        enabled: DockConstants.dockHeightAnimDurationMs > 0
                 && !(settingsWin && settingsWin.visible)
        NumberAnimation {
            duration: DockTheme.animationDuration(DockConstants.dockHeightAnimDurationMs,
                                                  root.liveAnimationProfile)
            easing.type: DockTheme.slideEasingType(root.liveAnimationProfile)
            easing.bezierCurve: DockConstants.dockSlideSmoothBezier
        }
    }

    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnBottomHint

    Component.onDestruction: {
        console.log(qsTr("Doca a fechar; a gravar a lista de aplicações."))
        saveApps()
        if (root.liveBehaviorRememberRecentApps)
            saveLastSeenDynamic()
    }

    onLiveBehaviorShowUnpinnedAppsChanged: {
        if (!liveBehaviorShowUnpinnedApps) {
            ghostClearTimer.stop()
            clearDynamicModel()
        } else {
            updateDynamicApps()
        }
        updateZone()
    }

    onLiveBehaviorRememberRecentAppsChanged: {
        if (!liveBehaviorRememberRecentApps) {
            ghostClearTimer.stop()
            clearGhostApps()
            taskBackend.writeUserJsonFile("last_seen_dynamic.json", "[]")
        }
    }

    onLiveMinimizedWindowsPositionChanged: {
        updateMinimizedWindows()
        updateZone()
        dockBg.invalidateBlurGeometry()
        Qt.callLater(syncMinimizedZoneGeometry)
    }

    onLiveShowWindowPreviewsChanged: {
        if (!liveShowWindowPreviews) {
            hideWindowPreviewImmediate()
        }
    }

    HoverHandler {
        id: globalHover

        // Sincroniza entrada/saída imediatamente para evitar coordenadas antigas
        // de uma passagem anterior dispararem a onda no ícone errado.
        onHoveredChanged: {
            if (hovered) {
                root._processHoverPoint(globalHover.point.position.x, globalHover.point.position.y)
            } else {
                root.physicsState.clearHoverCoordinates()
            }
        }

        // Registra a coordenada bruta sem atraso extra de Qt.callLater; o waveFollowClock
        // (FrameAnimation) consome o alvo mais recente 1x por VSync.
        onPointChanged: {
            if (hovered) {
                root._processHoverPoint(globalHover.point.position.x, globalHover.point.position.y)
            }
        }
    }



    Timer {
        id: edgeSwitchSettleTimer
        interval: 60
        repeat: false
        onTriggered: {
            root.updateZone()
            root.applyPointerInputMaskNow()
            dockBg.syncBlurAfterStyleChange()
            root.syncMinimizedZoneGeometry(true)
            edgeSwitchFinalSettleTimer.restart()
        }
    }

    Timer {
        id: edgeSwitchFinalSettleTimer
        interval: 140
        repeat: false
        onTriggered: {
            root.applyPointerInputMaskNow()
            dockBg.syncBlurAfterStyleChange()
            root.syncMinimizedZoneGeometry(true)
        }
    }

    onLiveDockEdgeChanged: {
        hideDockIconTip()
        hideWindowPreviewImmediate()
        physicsState.clearHoverCoordinates()
        waveCollapseTimer.stop()
        waveAmplitude = 0
        dockBg.resetBlurCache()
        taskBackend.clearBlurRegion()
        winSpanShrinkTimer.stop()
        _latchedWinSpan = _initialBucketedWinSpan
        // Aguarda QML atualizar width/height, dockBg e mainRow/mainColumn antes de remapear a superfície LayerShell.
        Qt.callLater(function() {
            taskBackend.applyLayerShellEdge(root.liveDockEdge)
            root.updateZone()
            root.applyPointerInputMaskNow()
            dockBg.syncBlurAfterStyleChange()
            edgeSwitchSettleTimer.restart()
        })
    }
    onLiveDockScreenNameChanged: {
        taskBackend.applyLayerShellScreen(root.liveDockScreenName)
        updateZone()
        Qt.callLater(refreshDockBlur)
    }
    onLiveDownloadProgressDisplayModeChanged: taskBackend.setDownloadProgressDisplayMode(root.liveDownloadProgressDisplayMode)

    function applyLayerShellFromSettings() {
        var mode = root.liveBehaviorKeepAppsFocused ? 0 : 2
        taskBackend.applyLayerShellKeyboardMode(mode)
        taskBackend.setLayerShellActivateOnShow(!root.liveBehaviorKeepAppsFocused)
        taskBackend.applyLayerShellEdge(root.liveDockEdge)
        taskBackend.applyLayerShellScreen(root.liveDockScreenName)
    }



    Settings {
        id: dockSettings
        category: "General"
        property real scaleFactor: 1.0
        property real iconSpacing: 10.0
        property real bgOpacity: 0.66
        property real dockMargin: 5.0
        property real minIconSize: 45.0
        property real maxIconSize: 75.0
        property int themeMode: 0
        property int accentMode: 0
        property real waveIntensity: 1.0
        property real dockRadius: 22.0
        property real dockThickness: 68.0
        property bool monochromeIcons: false
        property int indicatorStyle: 0
        property real indicatorScale: 1.0
        property int bg3dStyle: 3
        property string gradientColorA: "#111111"
        property string gradientColorB: "#191D22"
        property string gradientColorC: "#1E1E1E"
        property real gradientMix: 0.65
        property real borderWidth: 1.0
        property real borderGlow: 0.24
        property real shadowStrength: 0.30
        property bool glassLens: true
        property real glassLensIntensity: 0.55
        property int appMenuIconSize: 84
        property int animationProfile: 0
        property real waveRadiusFactor: 3.15
        property real waveFalloff: 1.0
        property int waveInertia: 1
        property real launchBounceIntensity: 1.0
        property bool autoThemeByActiveApp: false
        property bool followSystemTheme: false
        property bool dockEditMode: false
        property int dockEdge: 0
        property string dockScreenName: ""
        property real dockOffsetX: 0
        property real dockOffsetY: 0
        property int leftClickAction: 0
        property int middleClickAction: 2
        property int rightClickAction: 1
        property string toggleDockShortcut: "Ctrl+Alt+D"
        property string openSettingsShortcut: "Meta+D"
        property bool scheduleThemeEnabled: false
        property int dayThemeMode: 1
        property int nightThemeMode: 0
        property int nightStartHour: 18
        property int dayStartHour: 7
        property string profilesJson: "{}"
        property string appRulesJson: "{}"
        property string customCommandsJson: "{}"
        property string userWidgetsJson: "[]"
        property string presetName: "Dark Glass"
        property string dockApps: ""
        property bool behaviorAutoHide: false
        property bool behaviorDodgeWindows: false
        property bool behaviorHideInFullscreen: true
        property bool behaviorKeepAppsFocused: false
        property bool behaviorWindowOverviewOnRefocus: true
        property bool behaviorShowUnpinnedApps: true
        property bool behaviorRememberRecentApps: false
        property bool behaviorFilterCurrentDesktop: false
        property int behaviorAutoHideDelayMs: 900
        property int scrollWheelAction: 0
        property int downloadProgressDisplayMode: 2
        property int minimizedWindowsPosition: 2
        property bool showWindowPreviews: false
        property bool topBarEnabled: true
        property int topBarStyle: 0
        property int topBarHeight: 26
        property real topBarOpacity: 0.24
        property int topBarClockPosition: 0
        property bool topBarShowGlobalMenu: true
        property bool topBarShowTray: true
        property bool topBarShowMedia: true
        property bool topBarShowWorkspaces: true
        property bool topBarShowSeconds: false
        property bool topBarHideInFullscreen: true
        property bool topBarDodgeMaximized: false
        property bool topBarAutoHide: false
        property bool topBarDoNotDisturb: false
        property bool topBarShowSearch: true
        property bool topBarShowNotifications: true
        property bool topBarAdaptiveContrast: true
        property int topBarRevealDelayMs: 180
        property bool topBarShowHardwareMonitor: true
        property bool topBarShowOsd: true
        property bool topBarShowWeather: false
        property string topBarWeatherCity: ""
        property bool folderStackGridMode: false
    }

    function applyImportedBackup(importRes) {
        if (!importRes || importRes.ok !== true) {
            return false
        }
        const map = importRes.settings || ({})
        for (let key in map) {
            if (dockSettings[key] !== undefined) {
                try {
                    dockSettings[key] = map[key]
                } catch (e) {}
            }
        }
        const snap = String(importRes.dockAppsSnapshot || map.dockApps || "")
        if (snap.length > 0 && populatePinnedAppsFromJson(snap) && appModel.count > 0) {
            dockSettings.dockApps = snap
        }
        if (typeof dockSettings.sync === "function") {
            dockSettings.sync()
        }
        reloadCustomWidgets()
        updateDynamicApps()
        updateMinimizedWindows()
        updateZone()
        applyLayerShellFromSettings()
        applyDockRetractedState()
        Qt.callLater(refreshDockBlur)
        return true
    }

    property alias appSettings: dockSettings

    Timer {
        id: zoneDebouncer
        interval: DockConstants.zoneUpdateDebounceMs
        repeat: false
        onTriggered: {
            taskBackend.updateExclusiveZone(root.computeDesiredExclusiveZonePx())
        }
    }

    readonly property bool pointerMaskWaveExpanded: root.dockHovered || root.waveAmplitude >= 0.05
    onPointerMaskWaveExpandedChanged: {
        if (!root.dockRetracted && !root.dockContextMenuOpen) {
            root.applyPointerInputMaskNow()
        }
    }

    function applyPointerInputMaskNow() {
        if (root.dockRetracted || root.dockContextMenuOpen) {
            taskBackend.setPointerInputRect(0, 0, 0, 0)
            return
        }
        var winW = Math.round(root.width)
        var winH = Math.round(root.height)
        if (winW <= 10 || winH <= 10) {
            taskBackend.setPointerInputRect(0, 0, 0, 0)
            return
        }

        // Em repouso, a região clicável da camada LayerTop acompanha apenas a pílula visível da doca:
        // evita que a folga transparente dos ícones ampliados (+30-40 px acima da barra) roube
        // cliques do rodapé de janelas como Preferências ("Aplicar & Fechar") ou barras inferiores de apps.
        var sidePad = 24 * root.liveScaleFactor * root.axisFitFactor
        var expanded = root.pointerMaskWaveExpanded
        var activeAxisSpan = expanded
            ? Math.ceil(root.baseRowWidth + sidePad + Math.max(88 * root.liveScaleFactor, root.maxIconsExpansion * 0.72))
            : Math.ceil(root.baseRowWidth + sidePad + (8 * root.liveScaleFactor))
        var axisOffsetDepth = root.dockLayoutVertical ? Math.abs(root.liveDockOffsetX) : Math.abs(root.liveDockOffsetY)
        var restReach = Math.ceil(root.effectiveBarThickness + ((root.liveDockMargin + 2) * root.liveScaleFactor) + axisOffsetDepth)
        var baseEx = Math.round(root.dockVerticalMotionSlopPx)
        var axisDepth = root.dockLayoutVertical ? winW : winH
        var ex = expanded ? baseEx : Math.max(baseEx, axisDepth - restReach)

        if (root.dockLayoutVertical) {
            var maskH = Math.min(winH, Math.max(DockConstants.pointerMaskMinMarginPx, activeAxisSpan))
            var maskY = Math.max(0, Math.min(winH - maskH, Math.round((winH - maskH) * 0.5 + root.liveDockOffsetY)))
            var maskX = 0
            var maskW = winW
            if (ex > 0 && winW >= ex + DockConstants.pointerMaskMinMarginPx) {
                if (root.liveDockEdge === 2) {
                    maskW = Math.max(10, winW - ex)
                } else if (root.liveDockEdge === 3) {
                    maskX = Math.min(winW - 10, ex)
                    maskW = winW - maskX
                }
            }
            taskBackend.setPointerInputRect(maskX, maskY, maskW, maskH)
            return
        }

        var hMaskW = Math.min(winW, Math.max(DockConstants.pointerMaskMinMarginPx, activeAxisSpan))
        var hMaskX = Math.max(0, Math.min(winW - hMaskW, Math.round((winW - hMaskW) * 0.5 + root.liveDockOffsetX)))
        var hMaskY = 0
        var hMaskH = winH
        if (ex > 0 && winH >= ex + DockConstants.pointerMaskMinMarginPx) {
            if (root.liveDockEdge === 1) {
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
        onTriggered: root.applyPointerInputMaskNow()
    }

    function updateZone() {
        zoneDebouncer.restart()
        pointerMaskDebouncer.restart()
    }

    function refreshPointerInputMask() {
        pointerMaskDebouncer.restart()
    }

    function refreshDockBlur() {
        dockBg.syncBlurAfterStyleChange()
    }

    function showDockIconTip(iconItem, name, statusLine, statusColor, hintLine, winData) {
        dockContainer.showDockIconTip(iconItem, name, statusLine, statusColor, hintLine, winData)
    }

    function hideDockIconTip() {
        dockContainer.hideDockIconTip()
    }

    function playMinimizeSuckAt(iconItem) {
        dockContainer.playMinimizeSuckAt(iconItem)
    }

    function minimizedZoneAnchorItem() {
        return dockContainer.minimizedZoneAnchorItem()
    }

    function syncMinimizedZoneGeometry(force) {
        dockContainer.syncMinimizedZoneGeometry(force === true)
    }

    Timer {
        id: startupZoneTimer
        interval: DockConstants.startupZoneDelayMs
        running: true
        repeat: false
        onTriggered: {
            updateZone()
            syncMinimizedZoneGeometry(true)
        }
    }

    Timer {
        id: scheduledThemeTimer
        interval: DockConstants.themeScheduleCheckIntervalMs
        running: true
        repeat: true
        onTriggered: root.applyScheduledThemeByClock()
    }



    Connections {
        target: taskBackend
        function onWindowsUpdated() {
            updateDynamicApps()
            updateMinimizedWindows()
            Qt.callLater(syncMinimizedZoneGeometry)
        }
        function onActiveWindowCoversWorkAreaChanged() {
            applyDockRetractedState()
        }
        function onActiveWindowMaximizedChanged() {
            applyDockRetractedState()
            taskBackend.updateExclusiveZone(root.computeDesiredExclusiveZonePx())
        }
        function onActiveWindowFullscreenChanged() {
            applyDockRetractedState()
        }
        function onSystemPrefersDarkChanged() {
            root.syncThemeWithSystem()
        }
        function onScreensChanged() {
            root.updateZone()
            Qt.callLater(root.refreshDockBlur)
        }
    }

    Component.onCompleted: {
        root.liveScaleFactor  = dockSettings.scaleFactor
        root.liveIconSpacing  = dockSettings.iconSpacing
        root.liveDockMargin   = dockSettings.dockMargin
        root.liveBgOpacity    = dockSettings.bgOpacity
        root.liveMinIconSize  = dockSettings.minIconSize
        root.liveMaxIconSize  = Math.max(dockSettings.minIconSize, dockSettings.maxIconSize)
        root.clampMaxIconSizeForZoomCap()
        root.liveThemeMode    = dockSettings.themeMode
        root.liveAccentMode   = dockSettings.accentMode
        root.liveWaveIntensity = Math.max(0.6, Math.min(1.0, dockSettings.waveIntensity))
        root.liveDockRadius   = Math.max(DockConstants.minDockRadiusPx, Math.min(DockConstants.maxDockRadiusPx, dockSettings.dockRadius !== undefined ? dockSettings.dockRadius : 22.0))
        root.liveDockThickness = Math.max(DockConstants.minDockThicknessPx, Math.min(DockConstants.maxDockThicknessPx, dockSettings.dockThickness !== undefined && !isNaN(dockSettings.dockThickness) ? dockSettings.dockThickness : 68.0))
        root.liveMonochromeIcons = dockSettings.monochromeIcons
        root.liveIndicatorStyle = dockSettings.indicatorStyle
        root.liveIndicatorScale = dockSettings.indicatorScale
        root.liveBg3dStyle = root.normalizeBg3dStyle(dockSettings.bg3dStyle)
        root.liveGradientColorA = dockSettings.gradientColorA
        root.liveGradientColorB = dockSettings.gradientColorB
        root.liveGradientColorC = dockSettings.gradientColorC
        root.liveGradientMix = dockSettings.gradientMix
        // gradientAngle: propriedade removida — sem efeito visual
        root.liveBorderWidth = dockSettings.borderWidth
        root.liveBorderGlow = dockSettings.borderGlow
        root.liveShadowStrength = dockSettings.shadowStrength
        root.liveGlassLens = dockSettings.glassLens
        root.liveGlassLensIntensity = dockSettings.glassLensIntensity
        root.liveAppMenuIconSize = dockSettings.appMenuIconSize
        root.liveAnimationProfile = dockSettings.animationProfile
        root.liveWaveRadiusFactor = dockSettings.waveRadiusFactor
        root.liveWaveFalloff = dockSettings.waveFalloff
        root.liveWaveInertia = dockSettings.waveInertia !== undefined ? dockSettings.waveInertia : 1
        root.liveLaunchBounceIntensity = dockSettings.launchBounceIntensity
        root.liveAutoThemeByActiveApp = dockSettings.autoThemeByActiveApp
        root.liveFollowSystemTheme = dockSettings.followSystemTheme === true
        root.liveDockEditMode = dockSettings.dockEditMode
        root.liveDockEdge = Math.max(0, Math.min(3, dockSettings.dockEdge !== undefined ? dockSettings.dockEdge : 0))
        root.liveDockScreenName = dockSettings.dockScreenName !== undefined ? String(dockSettings.dockScreenName) : ""
        root.liveDockOffsetX = dockSettings.dockOffsetX
        root.liveDockOffsetY = dockSettings.dockOffsetY
        root.liveLeftClickAction = dockSettings.leftClickAction
        root.liveMiddleClickAction = dockSettings.middleClickAction
        root.liveRightClickAction = dockSettings.rightClickAction
        root.liveToggleDockShortcut = dockSettings.toggleDockShortcut
        root.liveOpenSettingsShortcut = dockSettings.openSettingsShortcut
        root.liveScheduleThemeEnabled = dockSettings.scheduleThemeEnabled
        root.liveDayThemeMode = dockSettings.dayThemeMode
        root.liveNightThemeMode = dockSettings.nightThemeMode
        root.liveNightStartHour = dockSettings.nightStartHour
        root.liveDayStartHour = dockSettings.dayStartHour
        root.liveProfilesJson = dockSettings.profilesJson
        root.liveAppRulesJson = dockSettings.appRulesJson
        root.liveCustomCommandsJson = dockSettings.customCommandsJson
        root.liveWidgetsJson = dockSettings.userWidgetsJson
        root.livePresetName = dockSettings.presetName
        root.settingsApplied = true
        if (root.liveProfilesJson === "{}") {
            const persistedProfiles = taskBackend.readUserJsonFile("profiles.json")
            if (persistedProfiles !== "") root.liveProfilesJson = persistedProfiles
        }
        if (root.liveAppRulesJson === "{}") {
            const persistedRules = taskBackend.readUserJsonFile("app_rules.json")
            if (persistedRules !== "") root.liveAppRulesJson = persistedRules
        }
        migrateAppRulesJson()
        if (root.liveCustomCommandsJson === "{}") {
            const persistedCommands = taskBackend.readUserJsonFile("custom_commands.json")
            if (persistedCommands !== "") root.liveCustomCommandsJson = persistedCommands
        }
        if (root.liveWidgetsJson === "[]") {
            const persistedWidgets = taskBackend.readUserJsonFile("widgets.json")
            if (persistedWidgets !== "") root.liveWidgetsJson = persistedWidgets
        }
        dockSettings.profilesJson = root.liveProfilesJson
        dockSettings.appRulesJson = root.liveAppRulesJson
        dockSettings.customCommandsJson = root.liveCustomCommandsJson
        dockSettings.userWidgetsJson = root.liveWidgetsJson

        root.liveBehaviorAutoHide = dockSettings.behaviorAutoHide
        root.liveBehaviorDodgeWindows = dockSettings.behaviorDodgeWindows
        root.liveBehaviorHideInFullscreen = dockSettings.behaviorHideInFullscreen !== undefined ? dockSettings.behaviorHideInFullscreen : true
        root.liveBehaviorKeepAppsFocused = dockSettings.behaviorKeepAppsFocused
        root.liveBehaviorWindowOverviewOnRefocus = dockSettings.behaviorWindowOverviewOnRefocus
        root.liveBehaviorShowUnpinnedApps = dockSettings.behaviorShowUnpinnedApps
        root.liveBehaviorRememberRecentApps = dockSettings.behaviorRememberRecentApps
        root.liveBehaviorFilterCurrentDesktop = dockSettings.behaviorFilterCurrentDesktop === true
        root.liveBehaviorAutoHideDelayMs = dockSettings.behaviorAutoHideDelayMs
        root.liveScrollWheelAction = dockSettings.scrollWheelAction
        root.liveDownloadProgressDisplayMode = dockSettings.downloadProgressDisplayMode
        root.liveMinimizedWindowsPosition = dockSettings.minimizedWindowsPosition !== undefined ? dockSettings.minimizedWindowsPosition : 2
        root.liveShowWindowPreviews = dockSettings.showWindowPreviews !== undefined ? dockSettings.showWindowPreviews : false
        root.liveTopBarEnabled = dockSettings.topBarEnabled !== undefined ? dockSettings.topBarEnabled : true
        root.liveTopBarStyle = dockSettings.topBarStyle !== undefined ? dockSettings.topBarStyle : 0
        root.liveTopBarHeight = Math.max(22, Math.min(44, dockSettings.topBarHeight !== undefined ? dockSettings.topBarHeight : 26))
        root.liveTopBarOpacity = Math.max(0.08, Math.min(0.96, dockSettings.topBarOpacity !== undefined ? dockSettings.topBarOpacity : 0.24))
        root.liveTopBarClockPosition = dockSettings.topBarClockPosition !== undefined ? dockSettings.topBarClockPosition : 0
        root.liveTopBarShowGlobalMenu = dockSettings.topBarShowGlobalMenu !== undefined ? dockSettings.topBarShowGlobalMenu : true
        root.liveTopBarShowTray = dockSettings.topBarShowTray !== undefined ? dockSettings.topBarShowTray : true
        root.liveTopBarShowMedia = dockSettings.topBarShowMedia !== undefined ? dockSettings.topBarShowMedia : true
        root.liveTopBarShowWorkspaces = dockSettings.topBarShowWorkspaces !== undefined ? dockSettings.topBarShowWorkspaces : true
        root.liveTopBarShowSeconds = dockSettings.topBarShowSeconds === true
        root.liveTopBarHideInFullscreen = dockSettings.topBarHideInFullscreen !== undefined ? dockSettings.topBarHideInFullscreen : true
        root.liveTopBarDodgeMaximized = dockSettings.topBarDodgeMaximized === true
        root.liveTopBarAutoHide = dockSettings.topBarAutoHide === true
        root.liveTopBarDoNotDisturb = dockSettings.topBarDoNotDisturb === true
        root.liveTopBarShowSearch = dockSettings.topBarShowSearch !== undefined ? dockSettings.topBarShowSearch : true
        root.liveTopBarShowNotifications = dockSettings.topBarShowNotifications !== undefined ? dockSettings.topBarShowNotifications : true
        root.liveTopBarAdaptiveContrast = dockSettings.topBarAdaptiveContrast !== undefined ? dockSettings.topBarAdaptiveContrast : true
        root.liveTopBarRevealDelayMs = Math.max(0, Math.min(500, dockSettings.topBarRevealDelayMs !== undefined ? dockSettings.topBarRevealDelayMs : 180))
        root.liveTopBarShowHardwareMonitor = dockSettings.topBarShowHardwareMonitor !== undefined ? dockSettings.topBarShowHardwareMonitor : true
        root.liveTopBarShowOsd = dockSettings.topBarShowOsd !== undefined ? dockSettings.topBarShowOsd : true
        root.liveTopBarShowWeather = dockSettings.topBarShowWeather === true
        root.liveTopBarWeatherCity = dockSettings.topBarWeatherCity !== undefined ? String(dockSettings.topBarWeatherCity) : ""
        if (typeof topBarBackend !== "undefined" && topBarBackend) {
            topBarBackend.globalMenuEnabled = root.liveTopBarShowGlobalMenu
            topBarBackend.hardwareMonitorEnabled = root.liveTopBarShowHardwareMonitor
            topBarBackend.osdEnabled = root.liveTopBarShowOsd
            topBarBackend.weatherManualCity = root.liveTopBarWeatherCity
            topBarBackend.weatherEnabled = root.liveTopBarShowWeather
            topBarBackend.doNotDisturb = root.liveTopBarDoNotDisturb
            topBarBackend.enabled = root.liveTopBarEnabled
        }
        taskBackend.windowOverviewOnRefocus = root.liveBehaviorWindowOverviewOnRefocus
        taskBackend.filterByCurrentDesktop = root.liveBehaviorFilterCurrentDesktop
        taskBackend.setDownloadProgressDisplayMode(root.liveDownloadProgressDisplayMode)
        syncGlobalShortcuts()

        applyScheduledThemeByClock()
        syncThemeWithSystem()
        updateZone()
        let savedData = dockSettings.dockApps
        let success = populatePinnedAppsFromJson(savedData)
        if (!success || appModel.count === 0) {
            const recovered = taskBackend.loadDockAppsSnapshot()
            if (recovered !== "" && populatePinnedAppsFromJson(recovered) && appModel.count > 0) {
                dockSettings.dockApps = recovered
                if (typeof dockSettings.sync === "function") dockSettings.sync()
                console.warn(qsTr("Configuração recuperada do backup local de segurança."))
            }
        }

        if (appModel.count === 0) {
            const defaults = taskBackend.defaultFirstRunApps() || []
            for (let di = 0; di < defaults.length; ++di) {
                const defApp = defaults[di]
                if (defApp && defApp.name && defApp.cmd) {
                    appModel.append({
                        name: defApp.name,
                        icon: defApp.icon || "application-x-executable",
                        cmd: defApp.cmd
                    })
                }
            }
            if (appModel.count === 0) {
                appModel.append({name: qsTr("Ficheiros"), icon: "system-file-manager", cmd: "dolphin"})
                appModel.append({name: qsTr("Terminal"), icon: "utilities-terminal", cmd: "konsole"})
            }
            saveApps()
        } else {
            taskBackend.saveDockAppsSnapshot(dockSettings.dockApps)
        }

        systemModel.clear()
        systemModel.append({name: qsTr("Transferências"), icon: "folder-downloads", cmd: "dolphin ~/Downloads", isSystem: true})
        systemModel.append({name: qsTr("Reciclagem"), icon: "user-trash", cmd: "dolphin trash:/", isSystem: true})
        reloadCustomWidgets()
        if (root.liveBehaviorRememberRecentApps) {
            loadLastSeenDynamic()
            ghostClearTimer.start()
        }
        if (root.liveBehaviorShowUnpinnedApps)
            updateDynamicApps()
        updateMinimizedWindows()
        _latchedWinSpan = _initialBucketedWinSpan
        Qt.callLater(syncMinimizedZoneGeometry)
    }



    DockContainer {
        id: dockContainer
        dockRoot: root
    }

    property var _pendingIconCtxArgs: null
    readonly property var iconContextMenu: iconContextMenuLoader.item

    Timer {
        id: iconContextMenuUnloadTimer
        interval: 6000
        repeat: false
        onTriggered: {
            if (iconContextMenuLoader.active && (!iconContextMenuLoader.item || !iconContextMenuLoader.item.visible)) {
                iconContextMenuLoader.active = false
                gc()
                taskBackend.trimMemory()
            }
        }
    }

    Loader {
        id: iconContextMenuLoader
        active: false
        sourceComponent: DockIconContextMenu {
            dock: root
            onVisibleChanged: {
                if (visible) iconContextMenuUnloadTimer.stop()
                else iconContextMenuUnloadTimer.restart()
            }
        }
        onLoaded: {
            if (item && root._pendingIconCtxArgs) {
                var a = root._pendingIconCtxArgs
                root._pendingIconCtxArgs = null
                if (a.kind === "icon") {
                    item.openForIcon(a.anchorItem, a.data)
                } else if (a.kind === "surface") {
                    item.openForSurface(a.anchorItem, a.globalX, a.globalY)
                }
            }
        }
    }

    property var _pendingAppMenuArgs: null
    readonly property var appMenuWindow: appMenuLoader.item

    Timer {
        id: appMenuUnloadTimer
        interval: 6000
        repeat: false
        onTriggered: {
            if (appMenuLoader.active && (!appMenuLoader.item || (!appMenuLoader.item.visible && !appMenuLoader.item.menuOpen))) {
                appMenuLoader.active = false
                gc()
                taskBackend.trimMemory()
            }
        }
    }

    Loader {
        id: appMenuLoader
        active: false
        sourceComponent: DockAppMenuWindow {
            dock: root
            onVisibleChanged: {
                if (visible || menuOpen) appMenuUnloadTimer.stop()
                else appMenuUnloadTimer.restart()
            }
            onMenuOpenChanged: {
                if (visible || menuOpen) appMenuUnloadTimer.stop()
                else appMenuUnloadTimer.restart()
            }
        }
        onLoaded: {
            if (item && root._pendingAppMenuArgs) {
                var a = root._pendingAppMenuArgs
                root._pendingAppMenuArgs = null
                item.openMenu(a.anchorItem, a.globalX, a.globalY)
            }
        }
    }

    Loader {
        id: topBarLoader
        active: root.liveTopBarEnabled && typeof topBarBackend !== "undefined" && topBarBackend !== null
        sourceComponent: DockTopBarWindow {
            dock: root
        }
    }

    property var _pendingStackArgs: null

    Timer {
        id: folderStackUnloadTimer
        interval: 6000
        repeat: false
        onTriggered: {
            if (folderStackLoader.active && (!folderStackLoader.item || !folderStackLoader.item.visible)) {
                folderStackLoader.active = false
                gc()
                taskBackend.trimMemory()
            }
        }
    }

    Loader {
        id: folderStackLoader
        active: false
        sourceComponent: DockFolderStackWindow {
            dock: root
            onVisibleChanged: {
                if (visible) {
                    folderStackUnloadTimer.stop()
                    root.dockAutoHideLatched = false
                    autoHideDockTimer.stop()
                    root.dockRetracted = false
                    root.updateZone()
                } else {
                    folderStackUnloadTimer.restart()
                    if (root.liveBehaviorAutoHide) {
                        root.restartAutoHideTimer()
                    }
                    root.applyDockRetractedState()
                }
            }
        }
        onLoaded: {
            if (item && root._pendingStackArgs) {
                var a = root._pendingStackArgs
                root._pendingStackArgs = null
                item.openForIcon(a.anchor, a.title, a.cmd, a.iconName)
            }
        }
    }

    function toggleFolderStack(anchorItem, title, cmd, iconName) {
        hideWindowPreviewImmediate()
        folderStackUnloadTimer.stop()
        if (iconContextMenu && iconContextMenu.visible) {
            iconContextMenu.closeMenu()
        }
        if (appMenuWindow && (appMenuWindow.visible || appMenuWindow.menuOpen)) {
            appMenuWindow.closeMenu()
        }
        if (folderStackLoader.active && folderStackLoader.item) {
            if (folderStackLoader.item.visible && folderStackLoader.item.folderCmd === cmd) {
                folderStackLoader.item.closeStack()
            } else {
                folderStackLoader.item.openForIcon(anchorItem, title, cmd, iconName)
            }
            return
        }
        _pendingStackArgs = { anchor: anchorItem, title: title, cmd: cmd, iconName: iconName || "folder-downloads" }
        folderStackLoader.active = true
    }

    property var _pendingPreviewArgs: null

    Timer {
        id: windowPreviewHideTimer
        interval: 220
        repeat: false
        onTriggered: {
            if (windowPreviewLoader.active && windowPreviewLoader.item && !windowPreviewLoader.item.popupHovered) {
                windowPreviewLoader.item.closePreview()
            }
        }
    }

    Timer {
        id: windowPreviewUnloadTimer
        interval: 6000
        repeat: false
        onTriggered: {
            if (windowPreviewLoader.active && (!windowPreviewLoader.item || !windowPreviewLoader.item.visible)) {
                windowPreviewLoader.active = false
                gc()
                taskBackend.trimMemory()
            }
        }
    }

    Loader {
        id: windowPreviewLoader
        active: false
        sourceComponent: DockWindowPreviewWindow {
            dock: root
            onVisibleChanged: {
                if (visible) {
                    windowPreviewUnloadTimer.stop()
                    root.dockAutoHideLatched = false
                    autoHideDockTimer.stop()
                    root.dockRetracted = false
                } else {
                    windowPreviewUnloadTimer.restart()
                    if (root.liveBehaviorAutoHide) {
                        root.restartAutoHideTimer()
                    }
                    root.applyDockRetractedState()
                }
            }
        }
        onLoaded: {
            if (item && root._pendingPreviewArgs) {
                var p = root._pendingPreviewArgs
                root._pendingPreviewArgs = null
                item.openForApp(p.anchor, p.cmd, p.name, p.icon)
            }
        }
    }

    readonly property bool isWindowPreviewOpen: Boolean(windowPreviewLoader.active && windowPreviewLoader.item && windowPreviewLoader.item.visible)

    function showWindowPreview(anchorItem, cmd, name, icon) {
        if (!root.liveShowWindowPreviews || root.dockContextMenuOpen || root.isAppMenuOpen) {
            return
        }
        if (folderStackLoader.active && folderStackLoader.item && folderStackLoader.item.visible) {
            return
        }
        windowPreviewHideTimer.stop()
        windowPreviewUnloadTimer.stop()
        if (windowPreviewLoader.active && windowPreviewLoader.item) {
            windowPreviewLoader.item.openForApp(anchorItem, cmd, name, icon)
            return
        }
        _pendingPreviewArgs = { anchor: anchorItem, cmd: cmd, name: name, icon: icon }
        windowPreviewLoader.active = true
    }

    function scheduleWindowPreviewHide() {
        if (windowPreviewLoader.active && windowPreviewLoader.item && windowPreviewLoader.item.visible) {
            windowPreviewHideTimer.restart()
        }
    }

    function cancelWindowPreviewHide() {
        windowPreviewHideTimer.stop()
    }

    function hideWindowPreviewImmediate() {
        windowPreviewHideTimer.stop()
        _pendingPreviewArgs = null
        if (windowPreviewLoader.active && windowPreviewLoader.item && windowPreviewLoader.item.visible) {
            windowPreviewLoader.item.closePreview()
        }
    }

    Loader {
        id: widgetPickerLoader
        active: false
        sourceComponent: DockWidgetPickerWindow {
            dock: root
        }
        onLoaded: {
            if (item) {
                item.openPicker()
            }
        }
    }

    readonly property var widgetPickerWindow: widgetPickerLoader.item

    function openWidgetPickerGlobal() {
        widgetPickerUnloadTimer.stop()
        if (!widgetPickerLoader.active) {
            widgetPickerLoader.active = true
        } else if (widgetPickerLoader.item) {
            widgetPickerLoader.item.openPicker()
        }
    }

    readonly property bool isWidgetPickerOpen: Boolean(widgetPickerWindow && widgetPickerWindow.visible)

    readonly property bool isAppMenuOpen: Boolean(appMenuWindow && (appMenuWindow.visible || appMenuWindow.menuOpen))

    onIsAppMenuOpenChanged: {
        if (isAppMenuOpen) {
            root.dockAutoHideLatched = false
            autoHideDockTimer.stop()
            root.dockRetracted = false
            root.updateZone()
        } else {
            if (root.liveBehaviorAutoHide) {
                root.restartAutoHideTimer()
            }
            root.applyDockRetractedState()
        }
    }

    function toggleAppMenu(anchorItem, globalX, globalY) {
        hideWindowPreviewImmediate()
        appMenuUnloadTimer.stop()
        if (folderStackLoader.active && folderStackLoader.item && folderStackLoader.item.visible) {
            folderStackLoader.item.closeStack()
        }
        if (appMenuLoader.active && appMenuLoader.item) {
            if (appMenuLoader.item.visible && appMenuLoader.item.menuOpen) {
                appMenuLoader.item.closeMenu()
            } else {
                root.dockAutoHideLatched = false
                autoHideDockTimer.stop()
                root.dockRetracted = false
                root.updateZone()
                appMenuLoader.item.openMenu(anchorItem, globalX, globalY)
            }
            return
        }
        root.dockAutoHideLatched = false
        autoHideDockTimer.stop()
        root.dockRetracted = false
        root.updateZone()
        _pendingAppMenuArgs = { anchorItem: anchorItem, globalX: globalX, globalY: globalY }
        appMenuLoader.active = true
    }



    DropArea {
        id: edgeDragDropArea
        anchors.fill: parent
        z: DockConstants.zDropAreaLayer
        enabled: root.dockRetracted && !root.dockContextMenuOpen
        onContainsDragChanged: {
            if (containsDrag) {
                root.dockRetracted = false
                root.dockAutoHideLatched = false
                root.applyDockRetractedState()
            }
        }
        onEntered: {
            root.dockRetracted = false
            root.dockAutoHideLatched = false
            root.applyDockRetractedState()
        }
    }

    DropArea {
        id: mainDropArea
        anchors.fill: dockContainer
        z: -1
        enabled: !root.dockContextMenuOpen
        keys: ["text/uri-list", "text/plain", "application/x-desktop", "text/x-plasmoidservicename", "text/x-plasma-widget", "appItemDrag"]

        onEntered: function(drag) {
            if (drag.keys && drag.keys.indexOf("appItemDrag") >= 0) return
            drag.acceptProposedAction()
            root.dockRetracted = false
            root.dockAutoHideLatched = false
            root.applyDockRetractedState()
            
            root.isDraggingOverDock = true
            root.dockMouseX = drag.x
            root.dockMouseY = drag.y
            // Na doca vertical o eixo da onda e' o Y, mas a posicao continua a
            // viver em logicalMouseX -- nao existe nenhum logicalMouseY, e
            // escrever nele era um erro em tempo de execucao que deixava a onda
            // parada ao arrastar arquivos para uma doca lateral.
            if (!root.dockLayoutVertical) {
                root.setWaveAnchorLogicalX(drag.x - (mainRowRef ? mainRowRef.x : 0))
            } else {
                root.setWaveAnchorLogicalX(drag.y - (mainColumnRef ? mainColumnRef.y : 0))
            }
        }

        onPositionChanged: function(drag) {
            if (drag.keys && drag.keys.indexOf("appItemDrag") >= 0) return
            drag.acceptProposedAction()
            root.dockMouseX = drag.x
            root.dockMouseY = drag.y
            if (!root.dockLayoutVertical) {
                root.setWaveAnchorLogicalX(drag.x - (mainRowRef ? mainRowRef.x : 0))
            } else {
                root.setWaveAnchorLogicalX(drag.y - (mainColumnRef ? mainColumnRef.y : 0))
            }
        }

        onExited: {
            root.isDraggingOverDock = false
        }

        onContainsDragChanged: {
            if (containsDrag) {
                root.dockRetracted = false
                root.dockAutoHideLatched = false
                root.applyDockRetractedState()
            } else {
                root.isDraggingOverDock = false
            }
        }
        onDropped: function(drop) {
            root.isDraggingOverDock = false
            drop.acceptProposedAction()
            var plasmoidId = ""
            var hasPlasmoidFormat = drop.keys ? drop.keys.indexOf("text/x-plasmoidservicename") >= 0 : false
            var hasWidgetFormat = drop.keys ? drop.keys.indexOf("text/x-plasma-widget") >= 0 : false
            var hasDesktopFormat = drop.keys ? drop.keys.indexOf("application/x-desktop") >= 0 : false

            if (hasPlasmoidFormat) {
                plasmoidId = String(drop.getDataAsString("text/x-plasmoidservicename")).trim()
            } else if (hasWidgetFormat) {
                plasmoidId = String(drop.getDataAsString("text/x-plasma-widget")).trim()
            }

            if (!plasmoidId && drop.hasText) {
                var txt = String(drop.text).trim()
                if (txt.indexOf("org.kde.plasma.") >= 0) {
                    plasmoidId = txt
                }
            }

            if (plasmoidId) {
                let info = taskBackend.parsePlasmoidDropInfo(plasmoidId)
                if (info && info.name) {
                    root.addPlasmoidFromDropInfo(info)
                    return
                }
            }

            if (hasDesktopFormat) {
                var desktopPath = String(drop.getDataAsString("application/x-desktop")).trim()
                if (desktopPath) {
                    root.addPinnedAppFromDesktopUrl(desktopPath)
                    return
                }
            }

            if (drop.hasUrls && drop.urls.length > 0) {
                for (var i = 0; i < drop.urls.length; i++) {
                    var urlStr = drop.urls[i].toString()
                    
                    if (urlStr.indexOf("org.kde.plasma.") >= 0 || urlStr.indexOf("/plasma/plasmoids/") >= 0) {
                        let info = taskBackend.parsePlasmoidDropInfo(urlStr)
                        if (info && info.name) {
                            root.addPlasmoidFromDropInfo(info)
                            continue
                        }
                    }

                    if (taskBackend.isLocalDirectory(urlStr)) {
                        root.addFolderStackFromUrl(urlStr)
                        continue
                    }
                    
                    root.addPinnedAppFromDesktopUrl(urlStr)
                }
                return
            }

            if (drop.hasText && drop.text) {
                var textLines = String(drop.text).split("\n")
                for (var j = 0; j < textLines.length; j++) {
                    var line = textLines[j].trim()
                    if (line.length > 0) {
                        if (taskBackend.isLocalDirectory(line)) {
                            root.addFolderStackFromUrl(line)
                        } else {
                            root.addPinnedAppFromDesktopUrl(line)
                        }
                    }
                }
            }
        }
    }

    FileDialog {
        id: pinnedAppPicker
        title: qsTr("Escolher aplicativo para fixar na doca")
        nameFilters: [
            qsTr("Atalhos de aplicação (*.desktop)"),
            qsTr("Todos os ficheiros (*)")
        ]
        fileMode: FileDialog.OpenFile
        onAccepted: root.addPinnedAppFromDesktopUrl(selectedFile.toString())
    }

    FileDialog {
        id: systemShortcutPicker
        title: qsTr("Escolher atalho do sistema")
        nameFilters: [
            qsTr("Atalhos de aplicação (*.desktop)"),
            qsTr("Todos os ficheiros (*)")
        ]
        fileMode: FileDialog.OpenFile
        onAccepted: root.addWidgetShortcutFromDesktopUrl(selectedFile.toString())
    }

    FolderDialog {
        id: folderStackPicker
        title: qsTr("Escolher pasta para adicionar como pilha na doca")
        onAccepted: root.addFolderStackFromUrl(selectedFolder.toString())
    }

    function openPinnedAppPicker() {
        pinnedAppPicker.open()
    }

    function openFolderStackPicker() {
        folderStackPicker.open()
    }

    function openSystemShortcutPicker() {
        systemShortcutPicker.open()
    }

    Timer {
        id: settingsUnloadTimer
        interval: 6000
        repeat: false
        onTriggered: {
            if (settingsWinLoader.active && (!settingsWinLoader.item || !settingsWinLoader.item.visible)) {
                settingsWinLoader.active = false
                gc()
                taskBackend.trimMemory()
            }
        }
    }

    Timer {
        id: widgetPickerUnloadTimer
        interval: 6000
        repeat: false
        onTriggered: {
            if (widgetPickerLoader.active && (!widgetPickerLoader.item || !widgetPickerLoader.item.visible)) {
                widgetPickerLoader.active = false
                gc()
                taskBackend.trimMemory()
            }
        }
    }

    Loader {
        id: settingsWinLoader
        active: false
        sourceComponent: DockSettingsWindow {
            dock: root
            onVisibleChanged: {
                if (visible) {
                    settingsUnloadTimer.stop()
                    root.dockAutoHideLatched = false
                    autoHideDockTimer.stop()
                    root.dockRetracted = false
                    root.updateZone()
                    Qt.callLater(root.applyPointerInputMaskNow)
                } else {
                    settingsUnloadTimer.restart()
                    if (root.liveBehaviorAutoHide) {
                        root.restartAutoHideTimer()
                    }
                    root.applyDockRetractedState()
                }
            }
        }
        onLoaded: {
            if (item) {
                item.show()
                item.raise()
                item.requestActivate()
            }
        }
    }

    readonly property var settingsWin: settingsWinLoader.item

    Connections {
        target: widgetPickerWindow
        function onVisibleChanged() {
            if (widgetPickerWindow && widgetPickerWindow.visible) {
                widgetPickerUnloadTimer.stop()
                root.dockAutoHideLatched = false
                autoHideDockTimer.stop()
                root.dockRetracted = false
                root.updateZone()
            } else {
                widgetPickerUnloadTimer.restart()
                if (root.liveBehaviorAutoHide) {
                    root.restartAutoHideTimer()
                }
                root.applyDockRetractedState()
            }
        }
    }

    Connections {
        target: appMenuWindow
        function onVisibleChanged() {
            if (root.isAppMenuOpen) {
                root.dockAutoHideLatched = false
                autoHideDockTimer.stop()
                root.dockRetracted = false
                root.updateZone()
            } else {
                if (root.liveBehaviorAutoHide) {
                    root.restartAutoHideTimer()
                }
                root.applyDockRetractedState()
            }
        }
        function onMenuOpenChanged() {
            if (root.isAppMenuOpen) {
                root.dockAutoHideLatched = false
                autoHideDockTimer.stop()
                root.dockRetracted = false
                root.updateZone()
            } else {
                if (root.liveBehaviorAutoHide) {
                    root.restartAutoHideTimer()
                }
                root.applyDockRetractedState()
            }
        }
    }

    Shortcut {
        sequences: [StandardKey.Preferences, root.liveOpenSettingsShortcut]
        onActivated: root.openSettingsGlobal()
    }

    onLiveOpenSettingsShortcutChanged: syncGlobalShortcuts()
    onLiveToggleDockShortcutChanged: syncGlobalShortcuts()

    Shortcut {
        sequences: [root.liveToggleDockShortcut]
        onActivated: root.toggleDockGlobal()
    }
}
