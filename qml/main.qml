import QtQuick
import QtQuick.Window

Window {
    id: root
    visible: false

    // Accessible: só em tipos derivados de Item — ver dockContainer.

    // Métricas nomeadas (geometria da onda e da barra)
    readonly property real dockWaveRadiusStrideFactor: liveWaveRadiusFactor
    readonly property real dockBarHeightPx: liveDockThickness
    readonly property real dockRevealBandPx: 36

    property real liveScaleFactor: 1.0
    property real liveIconSpacing: 6.0
    property real liveDockMargin: 5.0
    property int liveDockExclusiveGap: 0
    property real liveBgOpacity: 0.66
    property real liveMinIconSize: 45.0
    property real liveMaxIconSize: 67.5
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

    onLiveMinIconSizeChanged: {
        clampMaxIconSizeForZoomCap()
        scheduleIconGeometrySync()
    }
    property int liveThemeMode: 0 // 0 Escuro, 1 Claro, 2 Noite Azul, 3 Ametista
    property int liveAccentMode: 0 // 0 Ciano, 1 Roxo, 2 Verde, 3 Laranja, 4 Rosa
    property real liveWaveIntensity: 1.0 // 0.6..1.0 (máx. 100%)
    property real liveDockRadius: 22.0 // px base antes da escala
    property real liveDockThickness: 68.0
    property bool liveMonochromeIcons: false
    property int liveIndicatorStyle: 0 // 0 ponto, 1 linha, 2 barra, 3 sublinhado, 4 pulso
    property real liveIndicatorScale: 1.0
    property int liveBg3dStyle: 3 // 0 padrão, 3 vidro, 4 prateleira 3D, 5 hyprland (1/2 legado migrado para 3)

    function normalizeBg3dStyle(style) {
        if (style === 4 || style === 5)
            return style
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
    property int liveAppMenuIconSize: 64
    property int liveAnimationProfile: 0 // 0 suave, 1 rapido, 2 elastico, 3 sem animacao
    property real liveWaveRadiusFactor: 3.15
    property real liveWaveFalloff: 1.0
    property int liveWaveInertia: 1 // 0: Rápida/macOS, 1: Suave (Padrão), 2: Amanteigada
    property real liveLaunchBounceIntensity: 1.0
    property bool liveAutoThemeByActiveApp: false
    property bool liveFollowSystemTheme: false
    property bool liveHyprWallpaperTint: false
    property bool liveDockEditMode: false
    property int liveDockEdge: 0 // 0 baixo, 1 topo, 2 esquerda, 3 direita
    property string liveDockScreenName: "" // "" = Principal, "__active__" = Monitor ativo, ou nome do output
    readonly property bool dockLayoutVertical: liveDockEdge === 2 || liveDockEdge === 3
    property bool liveDockTaskbarMode: false
    readonly property bool isTaskbarMode: liveDockTaskbarMode && !dockLayoutVertical
    readonly property real taskbarRightSpan: dockContainer.taskbarRightSpan
    readonly property bool isTaskbarPopupOpen: dockContainer.isTaskbarPopupOpen
    readonly property bool taskbarTrayHovered: dockContainer.taskbarTrayHovered
    function closeTaskbarPopups() { dockContainer.closeTaskbarPopups() }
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
    property bool startupRevealStarted: false
    signal startupRevealTriggered()

    Timer {
        id: startupRevealTimer
        interval: 115
        repeat: false
        onTriggered: {
            if (!root.startupRevealStarted) {
                root.startupRevealStarted = true
                root.startupRevealTriggered()
            }
        }
    }

    onSettingsAppliedChanged: {
        if (settingsApplied && !startupRevealStarted) {
            if (liveAnimationProfile === 3) {
                startupRevealStarted = true
                startupRevealTriggered()
            } else {
                startupRevealTimer.restart()
            }
        }
    }

    onVisibleChanged: {
        if (visible && settingsApplied && !startupRevealStarted) {
            if (liveAnimationProfile === 3) {
                startupRevealStarted = true
                startupRevealTriggered()
            } else {
                startupRevealTimer.restart()
            }
        }
    }

    // ── Propriedades de tema derivadas de DockTheme (singleton) ──
    readonly property var themeColors: DockTheme.themePalette(liveThemeMode)
    readonly property var accentColors: ((liveAccentMode === 5 || (liveHyprWallpaperTint && liveBg3dStyle === 5)) && typeof wallpaperSource !== "undefined" && wallpaperSource)
                                        ? { idle: wallpaperSource.accentColor, focus: wallpaperSource.accentFocusColor }
                                        : DockTheme.accentPalette(liveAccentMode)
    readonly property var hyprWallpaperColors: (typeof wallpaperSource !== "undefined" && wallpaperSource)
                                               ? DockTheme.hyprlandWallpaperPalette(wallpaperSource.accentColor, wallpaperSource.accentFocusColor)
                                               : DockTheme.hyprlandWallpaperPalette("#00E5FF", "#00FFCC")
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
    readonly property bool dockSlideAnimating: dockContainer.slideAnimating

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
    function resetWaveCollapsedImmediate() { physicsState.resetWaveCollapsedImmediate() }
    function forceDockRowLayout() { if (dockContainer) dockContainer.forceDockRowLayout() }
    function restartAutoHideTimer() { physicsState.restartAutoHideTimer() }
    function dockRevealEdgeHovered() { return physicsState.dockRevealEdgeHovered() }

    function isPermanentFileManagerCmd(cmd) { return modelsStore.isPermanentFileManagerCmd(cmd) }
    function isPermanentPinnedIndex(idx) { return modelsStore.isPermanentPinnedIndex(idx) }
    function isPermanentPinnedCommand(cmd) { return modelsStore.isPermanentPinnedCommand(cmd) }
    function ensurePermanentFileManagerPinned(persistIfChanged) { return modelsStore.ensurePermanentFileManagerPinned(persistIfChanged) }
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


    DockPersistenceController {
        id: persistence
        dockRoot: root
    }

    DockWindowRegionController {
        id: regionCtrl
        dockRoot: root
    }

    DockPopupsHost {
        id: popupsHost
        dockRoot: root
    }

    property alias customizationUndoStack: persistence.customizationUndoStack
    property alias customizationRedoStack: persistence.customizationRedoStack
    readonly property alias appSettings: persistence.settings
    readonly property var dockSettings: persistence.settings
    readonly property alias pointerMaskDebouncer: regionCtrl.pointerMaskDebouncer

    readonly property alias iconContextMenu: popupsHost.iconContextMenu
    readonly property alias appMenuWindow: popupsHost.appMenuWindow
    readonly property alias widgetPickerWindow: popupsHost.widgetPickerWindow
    readonly property alias settingsWin: popupsHost.settingsWin
    readonly property alias isWindowPreviewOpen: popupsHost.isWindowPreviewOpen
    readonly property alias isFolderStackOpen: popupsHost.isFolderStackOpen
    readonly property alias isWidgetPickerOpen: popupsHost.isWidgetPickerOpen
    readonly property alias isAppMenuOpen: popupsHost.isAppMenuOpen

    readonly property alias presetTransitionActive: persistence.presetTransitionActive
    function beginPresetTransition() { persistence.beginPresetTransition() }
    function pushCustomizationHistory() { persistence.pushCustomizationHistory() }
    function restoreCustomizationSnapshot(snap, fromUndo) { persistence.restoreCustomizationSnapshot(snap, fromUndo) }
    function undoCustomization() { persistence.undoCustomization() }
    function redoCustomization() { persistence.redoCustomization() }
    function applyAppearancePreset(presetName) { persistence.applyAppearancePreset(presetName) }
    function applyLayoutPreset(layoutId) { persistence.applyLayoutPreset(layoutId) }
    function applyScheduledThemeByClock() { persistence.applyScheduledThemeByClock() }
    function syncThemeWithSystem() { persistence.syncThemeWithSystem() }
    function applyImportedBackup(importRes) { return persistence.applyImportedBackup(importRes) }

    function computeDesiredExclusiveZonePx() { return regionCtrl.computeDesiredExclusiveZonePx() }
    function applyExclusiveZoneNow() { regionCtrl.applyExclusiveZoneNow() }
    function applyPointerInputMaskNow() { regionCtrl.applyPointerInputMaskNow() }
    function updateZone() { regionCtrl.updateZone() }
    function refreshPointerInputMask() { regionCtrl.refreshPointerInputMask() }

    function openSettingsGlobal() { popupsHost.openSettingsGlobal() }
    function showIconContextMenu(anchorItem, data) { popupsHost.showIconContextMenu(anchorItem, data) }
    function showMinimizedWindowContextMenu(anchorItem, data) { popupsHost.showMinimizedWindowContextMenu(anchorItem, data) }
    function showDockSurfaceContextMenu(anchorItem, globalX, globalY) { popupsHost.showDockSurfaceContextMenu(anchorItem, globalX, globalY) }
    function handleBuiltinWidgetCommand(cmd) { return popupsHost.handleBuiltinWidgetCommand(cmd) }
    function toggleFolderStack(anchorItem, title, cmd, iconName) { popupsHost.toggleFolderStack(anchorItem, title, cmd, iconName) }
    function showWindowPreview(anchorItem, cmd, name, icon) { popupsHost.showWindowPreview(anchorItem, cmd, name, icon) }
    function scheduleWindowPreviewHide() { popupsHost.scheduleWindowPreviewHide() }
    function cancelWindowPreviewHide() { popupsHost.cancelWindowPreviewHide() }
    function hideWindowPreviewImmediate() { popupsHost.hideWindowPreviewImmediate() }
    function openWidgetPickerGlobal() { popupsHost.openWidgetPickerGlobal() }
    function toggleAppMenu(anchorItem, globalX, globalY) { popupsHost.toggleAppMenu(anchorItem, globalX, globalY) }
    function toggleAppMenuGlobal() { popupsHost.toggleAppMenu(null, 0, 0) }
    function openPinnedAppPicker() { popupsHost.openPinnedAppPicker() }
    function openFolderStackPicker() { popupsHost.openFolderStackPicker() }
    function openSystemShortcutPicker() { popupsHost.openSystemShortcutPicker() }
    function toggleDockGlobal() {
        // Alterna ocultação lógica mantendo a superfície LayerShell viva (preserva blur,
        // input_region Wayland e FrameAnimation) e revela imediatamente se estava retraída.
        if (!root.visible) {
            physicsState.userForcedHidden = false
            root.dockRetracted = false
            root.dockSurfaceRetracted = false
            root.show()
            root.updateZone()
            Qt.callLater(root.applyPointerInputMaskNow)
            Qt.callLater(root.refreshDockBlur)
            return
        }
        if (physicsState.userForcedHidden || root.dockRetracted) {
            physicsState.userForcedHidden = false
            root.dockAutoHideLatched = false
            physicsState.dodgeLeaveTimer.stop()
            physicsState.autoHideDockTimer.stop()
            physicsState.revealGraceTimer.restart()
            root.dockRetracted = false
            root.updateZone()
        } else {
            hideDockIconTip()
            popupsHost.closePopupsForFullscreen()
            physicsState.userForcedHidden = true
            applyDockRetractedState()
            applyExclusiveZoneNow()
        }
    }

    function syncGlobalShortcuts() {
        if (typeof globalShortcuts !== "undefined" && globalShortcuts) {
            globalShortcuts.setOpenSettingsShortcut(liveOpenSettingsShortcut)
            globalShortcuts.setToggleDockShortcut(liveToggleDockShortcut)
        }
    }

    // Cópias “live” só para a janela de configurações
    property bool liveBehaviorAutoHide: true
    property bool liveBehaviorDodgeWindows: true
    property bool liveBehaviorHideInFullscreen: true
    property bool liveFullscreenRevealOverBrowsers: true
    property int liveFullscreenBrowserDwellMs: 280
    property string liveFullscreenBrowserClasses: persistence.defaultFullscreenBrowserClasses
    onLiveFullscreenBrowserClassesChanged: {
        if (typeof taskBackend !== "undefined" && taskBackend) {
            taskBackend.fullscreenBrowserClasses = liveFullscreenBrowserClasses
        }
    }
    property bool liveBehaviorKeepAppsFocused: false
    property bool liveBehaviorWindowOverviewOnRefocus: true
    property bool liveBehaviorShowUnpinnedApps: true
    property bool liveBehaviorPinFileManager: true
    onLiveBehaviorPinFileManagerChanged: {
        if (liveBehaviorPinFileManager && appModel.count > 0) {
            ensurePermanentFileManagerPinned(true)
        }
    }
    property bool liveBehaviorRememberRecentApps: false
    property bool liveBehaviorFilterCurrentDesktop: false
    property int liveBehaviorAutoHideDelayMs: 900
    property int liveMinimizedWindowsPosition: (typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland) ? 0 : 2 // 0 = no ícone (padrão Hyprland/Win11), 1 = esquerda, 2 = direita (padrão KDE)
    property bool liveShowWindowPreviews: false

    // Barra Superior Liquid Glass (integrada)
    property bool liveTopBarEnabled: true
    property int liveTopBarStyle: 0 // 0 = Clássica (macOS Full-Width), 1 = Flutuante (Barra Única), 2 = Ilhas (Liquid Glass), 3 = Hyprland (Notch)
    property string liveTopBarTheme: "follow_dock"
    property int liveTopBarHeight: 26
    property int liveTopBarExclusiveGap: 0
    property real liveTopBarOpacity: 0.24
    property int liveTopBarClockPosition: 0 // 0 = Direita (macOS), 1 = Centro
    property bool liveTopBarShowGlobalMenu: true
    property bool liveTopBarShowTray: true
    property bool liveTopBarShowMedia: true
    property bool liveTopBarShowWorkspaces: true
    property bool liveTopBarShowSeconds: false
    property int liveTopBarClockFormat: 0 // 0 = Automático (Sistema), 1 = 24 horas, 2 = 12 horas
    property bool liveTopBarHideInFullscreen: true
    property bool liveTopBarDodgeMaximized: true
    property bool liveTopBarDodgeActive: false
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

    readonly property bool fullscreenBrowserRevealActive: root.liveFullscreenRevealOverBrowsers
        && typeof taskBackend !== "undefined" && taskBackend !== null
        && taskBackend.isHyprland
        && taskBackend.fullscreenBrowserOnMonitor

    readonly property bool dockHiddenForFullscreen: root.liveBehaviorHideInFullscreen
        && typeof taskBackend !== "undefined" && taskBackend !== null
        && taskBackend.fullscreenOnMonitor
        && !root.fullscreenBrowserRevealActive
        && !(settingsWin && settingsWin.visible)
        && !root.isAppMenuOpen
        && !root.isFolderStackOpen
        && !root.isWidgetPickerOpen
        && !root.isTaskbarPopupOpen

    onFullscreenBrowserRevealActiveChanged: {
        if (fullscreenBrowserRevealActive) {
            hideDockIconTip()
        }
        physicsState.cancelEdgeRevealDwell()
        applyDockRetractedState()
        applyExclusiveZoneNow()
        Qt.callLater(applyPointerInputMaskNow)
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
            popupsHost.closePopupsForFullscreen()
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
            topBarBackend.enabled = liveTopBarEnabled || liveDockTaskbarMode
            topBarBackend.globalMenuEnabled = liveTopBarEnabled && liveTopBarShowGlobalMenu
        }
    }
    onLiveTopBarShowGlobalMenuChanged: {
        if (typeof topBarBackend !== "undefined" && topBarBackend) {
            topBarBackend.globalMenuEnabled = liveTopBarEnabled && liveTopBarShowGlobalMenu
        }
    }
    onLiveDockTaskbarModeChanged: {
        if (liveDockTaskbarMode && liveMinimizedWindowsPosition !== 0) {
            liveMinimizedWindowsPosition = 0
        }
        if (typeof topBarBackend !== "undefined" && topBarBackend) {
            topBarBackend.enabled = liveTopBarEnabled || liveDockTaskbarMode
            topBarBackend.globalMenuEnabled = liveTopBarEnabled && liveTopBarShowGlobalMenu
        }
    }
    onIsTaskbarModeChanged: {
        dockBg.resetBlurCache()
        winSpanShrinkTimer.stop()
        _latchedWinSpan = _initialBucketedWinSpan
        Qt.callLater(function() {
            root.updateZone()
            root.applyPointerInputMaskNow()
            dockBg.syncBlurAfterStyleChange()
            edgeSwitchSettleTimer.restart()
            root.scheduleIconGeometrySync()
        })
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
    property int launchingAppsCount: 0

    onDockRetractedChanged: {
        // Ao revelar, torna o conteúdo visível ANTES do primeiro quadro do deslize;
        // ao ocultar, quem oculta o conteúdo e' o fim do deslize (DockContainer.qml).
        // A máscara de entrada troca de forma atômica no mesmo tick (via Qt.callLater)
        // para que m_dockWaveAnimating já esteja ativo e o commit ocorra no VSync.
        if (!root.dockRetracted) {
            root.dockSurfaceRetracted = false
        }
        Qt.callLater(root.applyPointerInputMaskNow)
    }

    onLiveDockEditModeChanged: {
        // Legado: preferência antiga; reordenação é sempre por arrasto (estilo macOS).
        if (liveDockEditMode) {
            liveDockEditMode = false
            dockSettings.dockEditMode = false
        }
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

    onLiveDockOffsetXChanged: updateZone()
    onLiveDockOffsetYChanged: updateZone()

    onLiveScaleFactorChanged: {
        if ((settingsWin && settingsWin.visible) || root.isAppMenuOpen) {
            root.dockRetracted = false
            root.dockAutoHideLatched = false
            autoHideDockTimer.stop()
        }
        updateZone()
        dockBg.invalidateBlurGeometry()
        scheduleIconGeometrySync()
    }
    onLiveDockMarginChanged: {
        updateZone()
        dockBg.invalidateBlurGeometry()
        scheduleIconGeometrySync()
    }
    onLiveDockExclusiveGapChanged: {
        updateZone()
    }
    onLiveDockThicknessChanged: {
        updateZone()
        dockBg.invalidateBlurGeometry()
        scheduleIconGeometrySync()
    }

    onLiveMaxIconSizeChanged: {
        updateZone()
        dockBg.invalidateBlurGeometry()
    }
    onLiveIconSpacingChanged: {
        updateZone()
        dockBg.invalidateBlurGeometry()
        pointerMaskDebouncer.restart()
        scheduleIconGeometrySync()
    }
    onLiveWaveIntensityChanged: dockBg.invalidateBlurGeometry()
    onLiveWaveRadiusFactorChanged: dockBg.invalidateBlurGeometry()
    onLiveBg3dStyleChanged: Qt.callLater(function() {
        dockBg.syncBlurAfterStyleChange()
        refreshPointerInputMask()
    })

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
        var sideReserve = isTaskbarMode ? Math.max(0, (taskbarRightSpan + 24) * 2) : 0
        var usable = Math.max(240, (dockLayoutVertical ? maxWinHeight : maxWinWidth) - 28 - sideReserve)
        if (_rawEstTotalSpan <= usable) return 1.0
        return Math.max(0.45, usable / _rawEstTotalSpan)
    }

    property real baseMinSize: _rawBaseMinSize * axisFitFactor
    property real baseSpacing: _rawBaseSpacing * axisFitFactor
    property real baseItemPadding: _rawBaseItemPadding * axisFitFactor
    property real baseItemWidth: baseMinSize + baseItemPadding
    property real baseStride: baseItemWidth + baseSpacing
    readonly property real effectiveBarThickness: Math.round(root.dockBarHeightPx * root.liveScaleFactor * axisFitFactor)

    property real dividerWidth: baseStride * DockConstants.dividerWidthRatio
    property real dividerStride: dividerWidth + baseSpacing
    property int activeDynamicCount: modelsStore.activeDynamicCount
    property int div1Count: activeDynamicCount > 0 ? 1 : 0
    property int div2Count: systemModel.count > 0 ? 1 : 0
    property int leftMinCount: liveMinimizedWindowsPosition === 1 ? modelsStore.activeMinimizedCount : 0
    property int rightMinCount: liveMinimizedWindowsPosition === 2 ? modelsStore.activeMinimizedCount : 0
    property int leftMinDivCount: leftMinCount > 0 ? 1 : 0
    // Estilo macOS: quando já existe a divisória da zona direita (Downloads/Lixeira), as miniaturas
    // ficam entre Downloads e Lixeira sem criar uma segunda divisória.
    property int rightMinDivCount: (rightMinCount > 0 && systemModel.count === 0) ? 1 : 0
    // Contagens animadas na mesma curva do slot: evitam que Downloads/Reciclagem e a onda
    // teletransportem no frame 0 ao abrir/fechar apps dinâmicos ou ao restaurar miniaturas.
    property real animatedDynamicCount: activeDynamicCount
    property real animatedDiv1Count: div1Count
    property real animatedLeftMinCount: leftMinCount
    property real animatedRightMinCount: rightMinCount
    property real animatedLeftMinDivCount: leftMinDivCount
    property real animatedRightMinDivCount: rightMinDivCount

    Behavior on animatedDynamicCount {
        enabled: root.liveAnimationProfile !== 3 && !(settingsWin && settingsWin.visible)
        NumberAnimation {
            duration: root.animationDuration(DockConstants.dockSlotOpenDurationMs)
            easing.type: Easing.Bezier
            easing.bezierCurve: DockConstants.dockSlotOpenBezier
        }
    }
    Behavior on animatedDiv1Count {
        enabled: root.liveAnimationProfile !== 3 && !(settingsWin && settingsWin.visible)
        NumberAnimation {
            duration: root.animationDuration(DockConstants.dockSlotOpenDurationMs)
            easing.type: Easing.Bezier
            easing.bezierCurve: DockConstants.dockSlotOpenBezier
        }
    }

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
    property int nonMinItemsCount: launcherModel.count + appModel.count + systemModel.count
    property int nonMinDivCount: div2Count
    property real nonMinBaseRowWidth: (nonMinItemsCount * baseItemWidth)
        + (Math.max(0, nonMinItemsCount + nonMinDivCount - 1) * baseSpacing)
        + (nonMinDivCount * dividerWidth)
    property real baseRowWidth: (totalItemsCount * baseItemWidth) + (Math.max(0, totalItemsCount + totalDivCount - 1) * baseSpacing) + dividersWidth
    readonly property real logicalRowSpan: nonMinBaseRowWidth
        + ((animatedDynamicCount + animatedLeftMinCount + animatedRightMinCount) * baseStride)
        + ((animatedDiv1Count + animatedLeftMinDivCount + animatedRightMinDivCount) * dividerStride)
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
            root.scheduleIconGeometrySync()
            root.scheduleWinSpanShrinkIfNeeded()
        }
    }

    Behavior on animatedNonMinBaseRowWidth {
        enabled: root.liveAnimationProfile !== 3 && (root.presetTransitionActive || !(settingsWin && settingsWin.visible))
        NumberAnimation {
            id: baseRowSpanAnim
            duration: root.animationDuration(280)
            easing.type: Easing.OutCubic
            onRunningChanged: {
                if (!running) {
                    dockBg.syncBlurAfterStyleChange()
                    pointerMaskDebouncer.restart()
                    Qt.callLater(function() { root.syncMinimizedZoneGeometry(true) })
                    root.scheduleIconGeometrySync()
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
        if (root.isTaskbarMode) {
            return Math.max(DockConstants.minDockWindowDimensionPx, maxWinWidth)
        }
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
    // Mantém a superfície LayerShell sempre no tamanho expandido entre retraído e visível:
    // evita zwlr_layer_surface_v1.set_size, round-trip de configure e realocação de buffers EGL 4K
    // no quadro 0 da revelação (causa da tremidinha inicial). Quando recolhida, DockContainer fica
    // invisível (0 draw calls / 0 blur) e wl_surface.set_input_region restringe o ponteiro à faixa
    // fina dockPeekHeight na borda da tela.
    width: dockLayoutVertical
    ? root.dockExpandedVerticalWidth
    : root.effectiveWinSpan

    // Faixa fina contínua (6 px lógicos) ao longo da doca quando retraída:
    // revela com confiança mesmo sobre janelas maximizadas (estilo macOS).
    readonly property real dockPeekHeight: Math.max(6, Math.round(6 * root.liveScaleFactor))

    // Deslocamento visual exato para limpar barra + tiles + ícones ampliados 100% para fora da borda da tela
    // com opacity 1.0 desde o quadro 0 da subida (evita corte ou sobra de 1 px na borda).
    readonly property real dockRetractSlidePixels: {
        const maxIconPx = Math.ceil(Math.max(root.liveMinIconSize, root.liveMaxIconSize) * root.liveScaleFactor * root.axisFitFactor)
        const maxVisualDepth = Math.max(
            root.effectiveBarThickness,
            Math.ceil(maxIconPx * 1.08) + Math.round(12 * root.liveScaleFactor)
        )
        const edgeMargin = (root.liveBg3dStyle === 5 && !root.isTaskbarMode)
            ? 0
            : Math.round(root.liveDockMargin * root.liveScaleFactor)
        const axisOffset = Math.abs(Math.round(dockLayoutVertical ? root.liveDockOffsetX : root.liveDockOffsetY))
        return Math.max(24, Math.round(maxVisualDepth + edgeMargin + axisOffset + Math.ceil(6 * root.liveScaleFactor)))
    }

    height: dockLayoutVertical
    ? root.effectiveWinSpan
    : root.dockExpandedHeight

    onHeightChanged: {
        Qt.callLater(applyPointerInputMaskNow)
        scheduleIconGeometrySync()
    }
    onWidthChanged: {
        Qt.callLater(applyPointerInputMaskNow)
        scheduleIconGeometrySync()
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
        if (typeof taskBackend !== "undefined" && taskBackend) {
            taskBackend.autoCaptureMinimizedThumbnails = (liveMinimizedWindowsPosition !== 0)
        }
        if (liveMinimizedWindowsPosition === 0 && typeof taskBackend !== "undefined" && taskBackend) {
            taskBackend.clearMinimizedZoneFallbackGeometry()
            scheduleIconGeometrySync()
        } else {
            Qt.callLater(syncMinimizedZoneGeometry)
        }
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
                root.physicsState.cancelEdgeRevealDwell()
                if (!root.physicsState.revealGraceTimer.running) {
                    root.physicsState.clearHoverCoordinates()
                }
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
            root.scheduleIconGeometrySync()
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
            root.scheduleIconGeometrySync()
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

    property int iconGeometrySyncRevision: 0

    function scheduleIconGeometrySync() {
        iconGeomSyncTimer.restart()
    }

    Timer {
        id: iconGeomSyncTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (!root.waveBlurAnimating && !root.rowSpanAnimating
                    && !dockContainer.slideAnimating && !dockContainer.startupAnimating) {
                if (root.liveMinimizedWindowsPosition === 0) {
                    root.iconGeometrySyncRevision += 1
                } else {
                    root.syncMinimizedZoneGeometry(true)
                }
            }
        }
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
            scheduleIconGeometrySync()
        }
    }

    Timer {
        id: scheduledThemeTimer
        interval: DockConstants.themeScheduleCheckIntervalMs
        running: root.liveFollowSystemTheme || root.liveScheduleThemeEnabled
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
            root.applyExclusiveZoneNow()
        }
        function onActiveWindowFullscreenChanged() {
            applyDockRetractedState()
        }
        function onKwinOverviewExited() {
            Qt.callLater(root.refreshDockBlur)
            root.refreshPointerInputMask()
        }
        function onSystemPrefersDarkChanged() {
            root.syncThemeWithSystem()
        }
        function onScreensChanged() {
            root.updateZone()
            Qt.callLater(root.refreshDockBlur)
        }
        function onMainWindowPointerLeft() {
            root.physicsState.cancelEdgeRevealDwell()
            if (!root.physicsState.revealGraceTimer.running) {
                root.physicsState.clearHoverCoordinates()
            }
        }
    }

    Component.onCompleted: {
        persistence.loadInitialState()
        _latchedWinSpan = _initialBucketedWinSpan
        Qt.callLater(syncMinimizedZoneGeometry)
    }

    DockContainer {
        id: dockContainer
        dockRoot: root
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

    DockDropHandler {
        id: mainDropArea
        dockRoot: root
        anchors.fill: dockContainer
        z: -1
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
