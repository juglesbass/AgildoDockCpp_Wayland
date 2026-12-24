import QtQuick
import QtCore

// Persistência de configurações em Settings, histórico Undo/Redo e aplicação de presets/temas.
Item {
    id: persistRoot
    visible: false

    required property var dockRoot

    property var customizationUndoStack: []
    property var customizationRedoStack: []

    readonly property alias settings: dockSettings

    readonly property int defaultMinimizedWindowsPosition: (typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland) ? 0 : 2
    readonly property string defaultFullscreenBrowserClasses: "zen,zen-alpha,zen-browser,app.zen_browser.zen,firefox,firefox-esr,org.mozilla.firefox,chromium,google-chrome,brave-browser,vivaldi,vivaldi-stable,microsoft-edge,opera,librewolf,floorp"
    property bool presetTransitionActive: false

    Timer {
        id: presetTransitionTimer
        interval: 290
        repeat: false
        onTriggered: persistRoot.presetTransitionActive = false
    }

    function beginPresetTransition() {
        if (!dockRoot || dockRoot.liveAnimationProfile === 3) {
            presetTransitionActive = false
            presetTransitionTimer.stop()
            return
        }
        presetTransitionActive = true
        presetTransitionTimer.restart()
    }

    Settings {
        id: dockSettings
        category: "General"
        property real scaleFactor: 1.0
        property real iconSpacing: 6.0
        property real bgOpacity: 0.66
        property real dockMargin: 5.0
        property int dockExclusiveGap: 0
        property real minIconSize: 45.0
        property real maxIconSize: 67.5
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
        property int appMenuIconSize: 64
        property int animationProfile: 0
        property real waveRadiusFactor: 3.15
        property real waveFalloff: 1.0
        property int waveInertia: 1
        property real launchBounceIntensity: 1.0
        property bool autoThemeByActiveApp: false
        property bool followSystemTheme: false
        property bool hyprWallpaperTint: false
        property bool dockEditMode: false
        property int dockEdge: 0
        property bool dockTaskbarMode: false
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
        property bool behaviorAutoHide: true
        property bool behaviorDodgeWindows: true
        property bool behaviorHideInFullscreen: true
        property bool fullscreenRevealOverBrowsers: true
        property int fullscreenBrowserDwellMs: 280
        property string fullscreenBrowserClasses: persistRoot.defaultFullscreenBrowserClasses
        property bool behaviorKeepAppsFocused: false
        property bool behaviorWindowOverviewOnRefocus: true
        property bool behaviorShowUnpinnedApps: true
        property bool behaviorPinFileManager: true
        property bool behaviorRememberRecentApps: false
        property bool behaviorFilterCurrentDesktop: false
        property int behaviorAutoHideDelayMs: 900
        property int scrollWheelAction: 0
        property int downloadProgressDisplayMode: 2
        property int minimizedWindowsPosition: persistRoot.defaultMinimizedWindowsPosition
        property bool showWindowPreviews: false
        property bool topBarEnabled: true
        property int topBarStyle: 0
        property string topBarTheme: "follow_dock"
        property int topBarHeight: 26
        property int topBarExclusiveGap: 0
        property real topBarOpacity: 0.24
        property int topBarClockPosition: 0
        property bool topBarShowGlobalMenu: true
        property bool topBarShowTray: true
        property bool topBarShowMedia: true
        property bool topBarShowWorkspaces: true
        property bool topBarShowSeconds: false
        property int topBarClockFormat: 0
        property bool topBarHideInFullscreen: true
        property bool topBarDodgeMaximized: true
        property bool topBarDodgeActive: false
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

    function _captureSnapshot() {
        return JSON.stringify({
            scale: dockRoot.liveScaleFactor,
            spacing: dockRoot.liveIconSpacing,
            margin: dockRoot.liveDockMargin,
            dockExclusiveGap: dockRoot.liveDockExclusiveGap,
            opacity: dockRoot.liveBgOpacity,
            min: dockRoot.liveMinIconSize,
            max: dockRoot.liveMaxIconSize,
            theme: dockRoot.liveThemeMode,
            accent: dockRoot.liveAccentMode,
            wave: dockRoot.liveWaveIntensity,
            radius: dockRoot.liveDockRadius,
            bgStyle: dockRoot.liveBg3dStyle,
            gradA: dockRoot.liveGradientColorA,
            gradB: dockRoot.liveGradientColorB,
            gradC: dockRoot.liveGradientColorC,
            gradMix: dockRoot.liveGradientMix,
            borderW: dockRoot.liveBorderWidth,
            borderGlow: dockRoot.liveBorderGlow,
            shadow: dockRoot.liveShadowStrength,
            indStyle: dockRoot.liveIndicatorStyle,
            mono: dockRoot.liveMonochromeIcons,
            edge: dockRoot.liveDockEdge,
            taskbarMode: dockRoot.liveDockTaskbarMode,
            offX: dockRoot.liveDockOffsetX,
            offY: dockRoot.liveDockOffsetY,
            topBarExclusiveGap: dockRoot.liveTopBarExclusiveGap,
            hyprWallpaperTint: dockRoot.liveHyprWallpaperTint
        })
    }

    function pushCustomizationHistory() {
        customizationUndoStack.push(_captureSnapshot())
        if (customizationUndoStack.length > DockConstants.maxUndoStackDepth) {
            customizationUndoStack.shift()
        }
        customizationRedoStack = []
    }

    function restoreCustomizationSnapshot(snap, fromUndo) {
        try {
            const s = JSON.parse(snap)
            if (fromUndo) {
                customizationRedoStack.push(_captureSnapshot())
            } else {
                customizationUndoStack.push(_captureSnapshot())
            }
            dockRoot.liveScaleFactor = s.scale
            dockRoot.liveIconSpacing = s.spacing
            dockRoot.liveDockMargin = s.margin
            if (s.dockExclusiveGap !== undefined) {
                dockRoot.liveDockExclusiveGap = Math.max(0, Math.min(24, Math.round(Number(s.dockExclusiveGap))))
            }
            dockRoot.liveBgOpacity = s.opacity
            dockRoot.liveMinIconSize = s.min
            dockRoot.liveMaxIconSize = s.max
            dockRoot.clampMaxIconSizeForZoomCap()
            dockRoot.liveThemeMode = s.theme
            dockRoot.liveAccentMode = s.accent
            dockRoot.liveWaveIntensity = s.wave
            dockRoot.liveDockRadius = s.radius
            dockRoot.liveBg3dStyle = dockRoot.normalizeBg3dStyle(s.bgStyle)
            dockRoot.liveGradientColorA = s.gradA
            dockRoot.liveGradientColorB = s.gradB
            dockRoot.liveGradientColorC = s.gradC
            dockRoot.liveGradientMix = s.gradMix
            dockRoot.liveBorderWidth = s.borderW
            dockRoot.liveBorderGlow = s.borderGlow
            dockRoot.liveShadowStrength = s.shadow
            dockRoot.liveIndicatorStyle = s.indStyle
            dockRoot.liveMonochromeIcons = s.mono
            dockRoot.liveDockEdge = s.edge
            dockRoot.liveDockTaskbarMode = s.taskbarMode === true
            dockRoot.liveDockOffsetX = s.offX
            dockRoot.liveDockOffsetY = s.offY
            if (s.topBarExclusiveGap !== undefined) {
                dockRoot.liveTopBarExclusiveGap = Math.max(0, Math.min(24, Math.round(Number(s.topBarExclusiveGap))))
            }
            if (s.hyprWallpaperTint !== undefined) {
                dockRoot.liveHyprWallpaperTint = s.hyprWallpaperTint === true
            }
            dockRoot.updateZone()
        } catch (e) {
            taskBackend.debugLog("ui", "Falha ao restaurar snapshot de customização.")
        }
    }

    function undoCustomization() {
        if (customizationUndoStack.length === 0) return
        const snap = customizationUndoStack.pop()
        restoreCustomizationSnapshot(snap, true)
    }

    function redoCustomization() {
        if (customizationRedoStack.length === 0) return
        const snap = customizationRedoStack.pop()
        restoreCustomizationSnapshot(snap, false)
    }

    function applyAppearancePreset(presetName) {
        const t = DockTheme.presetById(presetName)
        if (!t) return

        beginPresetTransition()
        pushCustomizationHistory()
        dockRoot.livePresetName = presetName

        if (!dockRoot.liveFollowSystemTheme) {
            dockRoot.liveThemeMode = t.themeMode
        } else {
            syncThemeWithSystem()
        }
        dockRoot.liveAccentMode = t.accent
        dockRoot.liveBg3dStyle = (dockRoot.liveBg3dStyle === 4 && t.bg3d === 3) ? 4 : t.bg3d
        if (t.bg3d === 5) {
            dockRoot.liveDockMargin = 0
            dockRoot.liveTopBarStyle = 3
        }
        dockRoot.liveIndicatorStyle = t.indicator
        dockRoot.liveMonochromeIcons = t.mono
        dockRoot.liveBgOpacity = t.opacity
        dockRoot.liveGradientMix = t.mix
        dockRoot.liveBorderGlow = t.glow
        dockRoot.liveShadowStrength = t.shadow
        dockRoot.liveGradientColorA = t.a
        dockRoot.liveGradientColorB = t.b
        dockRoot.liveGradientColorC = t.c
        dockRoot.updateZone()
        dockRoot.dockBg.syncBlurAfterStyleChange()
    }

    function applyLayoutPreset(layoutId) {
        const l = DockTheme.layoutPresetById(layoutId)
        if (!l) return

        beginPresetTransition()
        dockRoot.liveBg3dStyle = (l.bg3dStyle !== undefined) ? dockRoot.normalizeBg3dStyle(l.bg3dStyle) : 3
        applyAppearancePreset(l.preset)
        if (l.bg3dStyle !== undefined) {
            dockRoot.liveBg3dStyle = dockRoot.normalizeBg3dStyle(l.bg3dStyle)
        }
        if (l.bgOpacity !== undefined) {
            dockRoot.liveBgOpacity = l.bgOpacity
        }
        if (l.borderGlow !== undefined) {
            dockRoot.liveBorderGlow = l.borderGlow
        }
        dockRoot.liveDockEdge = l.edge
        dockRoot.liveDockMargin = l.margin
        dockRoot.liveDockThickness = l.thickness
        dockRoot.liveDockRadius = l.radius
        dockRoot.liveMinIconSize = l.minIconSize
        dockRoot.setLiveMaxIconZoomPercent(l.zoomPercent)
        dockRoot.liveIconSpacing = l.iconSpacing
        dockRoot.liveIndicatorStyle = l.indicator
        dockRoot.liveTopBarEnabled = l.topBarEnabled
        dockRoot.liveTopBarStyle = l.topBarStyle
        if (l.topBarClockPos !== undefined) {
            dockRoot.liveTopBarClockPosition = l.topBarClockPos
        }
        dockRoot.liveDockTaskbarMode = l.taskbarMode === true
        if (l.autoHide !== undefined) {
            dockRoot.liveBehaviorAutoHide = l.autoHide === true
        }
        if (l.dodgeWindows !== undefined) {
            dockRoot.liveBehaviorDodgeWindows = l.dodgeWindows === true
        }
        if (l.topBarDodgeMaximized !== undefined) {
            dockRoot.liveTopBarDodgeMaximized = l.topBarDodgeMaximized === true
        }
        dockRoot.liveMinimizedWindowsPosition = (dockRoot.liveDockTaskbarMode || persistRoot.defaultMinimizedWindowsPosition === 0)
            ? 0
            : l.minimizedPos
        if (l.showWindowPreviews !== undefined) {
            dockRoot.liveShowWindowPreviews = l.showWindowPreviews === true
        }
        dockRoot.liveAppMenuIconSize = l.appMenuIconSize
        dockRoot.liveDockOffsetX = 0
        dockRoot.liveDockOffsetY = 0
        dockRoot.applyDockRetractedState()
        dockRoot.applyLayerShellFromSettings()
        dockRoot.updateZone()
        dockRoot.dockBg.syncBlurAfterStyleChange()
    }

    function applyScheduledThemeByClock() {
        if (dockRoot.liveFollowSystemTheme) {
            syncThemeWithSystem()
            return
        }
        if (!dockRoot.liveScheduleThemeEnabled) return
        const hour = (new Date()).getHours()
        const isNight = (hour >= dockRoot.liveNightStartHour || hour < dockRoot.liveDayStartHour)
        dockRoot.liveThemeMode = isNight ? dockRoot.liveNightThemeMode : dockRoot.liveDayThemeMode
    }

    function syncThemeWithSystem() {
        if (!dockRoot.liveFollowSystemTheme || typeof taskBackend === "undefined" || !taskBackend) {
            return
        }
        if (taskBackend.systemPrefersDark) {
            if (dockRoot.liveThemeMode === 1) {
                dockRoot.liveThemeMode = (dockRoot.liveNightThemeMode === 1) ? 0 : dockRoot.liveNightThemeMode
            }
        } else {
            dockRoot.liveThemeMode = 1
        }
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
        if (snap.length > 0 && dockRoot.populatePinnedAppsFromJson(snap) && dockRoot.appModel.count > 0) {
            dockSettings.dockApps = snap
        }
        if (dockRoot.appModel.count > 0) {
            dockRoot.ensurePermanentFileManagerPinned(true)
        }
        if (typeof dockSettings.sync === "function") {
            dockSettings.sync()
        }
        dockRoot.reloadCustomWidgets()
        dockRoot.updateDynamicApps()
        dockRoot.updateMinimizedWindows()
        dockRoot.updateZone()
        dockRoot.applyLayerShellFromSettings()
        dockRoot.applyDockRetractedState()
        Qt.callLater(dockRoot.refreshDockBlur)
        return true
    }

    function loadInitialState() {
        dockRoot.liveScaleFactor = dockSettings.scaleFactor
        dockRoot.liveIconSpacing = dockSettings.iconSpacing
        dockRoot.liveDockMargin = dockSettings.dockMargin
        dockRoot.liveDockExclusiveGap = Math.max(0, Math.min(24, Math.round(Number(dockSettings.dockExclusiveGap !== undefined ? dockSettings.dockExclusiveGap : 0))))
        dockRoot.liveBgOpacity = dockSettings.bgOpacity
        dockRoot.liveMinIconSize = dockSettings.minIconSize
        dockRoot.liveMaxIconSize = Math.max(dockSettings.minIconSize, dockSettings.maxIconSize)
        dockRoot.clampMaxIconSizeForZoomCap()
        dockRoot.liveThemeMode = dockSettings.themeMode
        dockRoot.liveAccentMode = dockSettings.accentMode
        dockRoot.liveWaveIntensity = Math.max(0.6, Math.min(1.0, dockSettings.waveIntensity))
        dockRoot.liveDockRadius = Math.max(DockConstants.minDockRadiusPx, Math.min(DockConstants.maxDockRadiusPx, dockSettings.dockRadius !== undefined ? dockSettings.dockRadius : 22.0))
        dockRoot.liveDockThickness = Math.max(DockConstants.minDockThicknessPx, Math.min(DockConstants.maxDockThicknessPx, dockSettings.dockThickness !== undefined && !isNaN(dockSettings.dockThickness) ? dockSettings.dockThickness : 68.0))
        dockRoot.liveMonochromeIcons = dockSettings.monochromeIcons
        dockRoot.liveIndicatorStyle = dockSettings.indicatorStyle
        dockRoot.liveIndicatorScale = dockSettings.indicatorScale
        dockRoot.liveBg3dStyle = dockRoot.normalizeBg3dStyle(dockSettings.bg3dStyle)
        dockRoot.liveGradientColorA = dockSettings.gradientColorA
        dockRoot.liveGradientColorB = dockSettings.gradientColorB
        dockRoot.liveGradientColorC = dockSettings.gradientColorC
        dockRoot.liveGradientMix = dockSettings.gradientMix
        dockRoot.liveBorderWidth = dockSettings.borderWidth
        dockRoot.liveBorderGlow = dockSettings.borderGlow
        dockRoot.liveShadowStrength = dockSettings.shadowStrength
        dockRoot.liveGlassLens = dockSettings.glassLens
        dockRoot.liveGlassLensIntensity = dockSettings.glassLensIntensity
        dockRoot.liveAppMenuIconSize = dockSettings.appMenuIconSize
        dockRoot.liveAnimationProfile = dockSettings.animationProfile
        dockRoot.liveWaveRadiusFactor = dockSettings.waveRadiusFactor
        dockRoot.liveWaveFalloff = dockSettings.waveFalloff
        dockRoot.liveWaveInertia = dockSettings.waveInertia !== undefined ? dockSettings.waveInertia : 1
        dockRoot.liveLaunchBounceIntensity = dockSettings.launchBounceIntensity
        dockRoot.liveAutoThemeByActiveApp = dockSettings.autoThemeByActiveApp
        dockRoot.liveFollowSystemTheme = dockSettings.followSystemTheme === true
        dockRoot.liveHyprWallpaperTint = dockSettings.hyprWallpaperTint === true
        dockRoot.liveDockEditMode = dockSettings.dockEditMode
        dockRoot.liveDockEdge = Math.max(0, Math.min(3, dockSettings.dockEdge !== undefined ? dockSettings.dockEdge : 0))
        dockRoot.liveDockTaskbarMode = dockSettings.dockTaskbarMode === true
        dockRoot.liveDockScreenName = dockSettings.dockScreenName !== undefined ? String(dockSettings.dockScreenName) : ""
        dockRoot.liveDockOffsetX = dockSettings.dockOffsetX
        dockRoot.liveDockOffsetY = dockSettings.dockOffsetY
        dockRoot.liveLeftClickAction = dockSettings.leftClickAction
        dockRoot.liveMiddleClickAction = dockSettings.middleClickAction
        dockRoot.liveRightClickAction = dockSettings.rightClickAction
        dockRoot.liveToggleDockShortcut = dockSettings.toggleDockShortcut
        dockRoot.liveOpenSettingsShortcut = dockSettings.openSettingsShortcut
        dockRoot.liveScheduleThemeEnabled = dockSettings.scheduleThemeEnabled
        dockRoot.liveDayThemeMode = dockSettings.dayThemeMode
        dockRoot.liveNightThemeMode = dockSettings.nightThemeMode
        dockRoot.liveNightStartHour = dockSettings.nightStartHour
        dockRoot.liveDayStartHour = dockSettings.dayStartHour
        dockRoot.liveProfilesJson = dockSettings.profilesJson
        dockRoot.liveAppRulesJson = dockSettings.appRulesJson
        dockRoot.liveCustomCommandsJson = dockSettings.customCommandsJson
        dockRoot.liveWidgetsJson = dockSettings.userWidgetsJson
        dockRoot.livePresetName = dockSettings.presetName
        if (dockRoot.liveProfilesJson === "{}") {
            const persistedProfiles = taskBackend.readUserJsonFile("profiles.json")
            if (persistedProfiles !== "") dockRoot.liveProfilesJson = persistedProfiles
        }
        if (dockRoot.liveAppRulesJson === "{}") {
            const persistedRules = taskBackend.readUserJsonFile("app_rules.json")
            if (persistedRules !== "") dockRoot.liveAppRulesJson = persistedRules
        }
        dockRoot.migrateAppRulesJson()
        if (dockRoot.liveCustomCommandsJson === "{}") {
            const persistedCommands = taskBackend.readUserJsonFile("custom_commands.json")
            if (persistedCommands !== "") dockRoot.liveCustomCommandsJson = persistedCommands
        }
        if (dockRoot.liveWidgetsJson === "[]") {
            const persistedWidgets = taskBackend.readUserJsonFile("widgets.json")
            if (persistedWidgets !== "") dockRoot.liveWidgetsJson = persistedWidgets
        }
        dockSettings.profilesJson = dockRoot.liveProfilesJson
        dockSettings.appRulesJson = dockRoot.liveAppRulesJson
        dockSettings.customCommandsJson = dockRoot.liveCustomCommandsJson
        dockSettings.userWidgetsJson = dockRoot.liveWidgetsJson

        dockRoot.liveBehaviorAutoHide = dockSettings.behaviorAutoHide
        dockRoot.liveBehaviorDodgeWindows = dockSettings.behaviorDodgeWindows
        dockRoot.liveBehaviorHideInFullscreen = dockSettings.behaviorHideInFullscreen !== undefined ? dockSettings.behaviorHideInFullscreen : true
        dockRoot.liveFullscreenRevealOverBrowsers = dockSettings.fullscreenRevealOverBrowsers !== undefined ? dockSettings.fullscreenRevealOverBrowsers : true
        dockRoot.liveFullscreenBrowserDwellMs = Math.max(100, Math.min(600, dockSettings.fullscreenBrowserDwellMs !== undefined ? Math.round(Number(dockSettings.fullscreenBrowserDwellMs)) : 280))
        dockRoot.liveFullscreenBrowserClasses = (dockSettings.fullscreenBrowserClasses !== undefined && String(dockSettings.fullscreenBrowserClasses).trim().length > 0)
            ? String(dockSettings.fullscreenBrowserClasses).trim()
            : persistRoot.defaultFullscreenBrowserClasses
        dockRoot.liveBehaviorKeepAppsFocused = dockSettings.behaviorKeepAppsFocused
        dockRoot.liveBehaviorWindowOverviewOnRefocus = dockSettings.behaviorWindowOverviewOnRefocus
        dockRoot.liveBehaviorShowUnpinnedApps = dockSettings.behaviorShowUnpinnedApps
        dockRoot.liveBehaviorPinFileManager = dockSettings.behaviorPinFileManager !== undefined ? dockSettings.behaviorPinFileManager : true
        dockRoot.liveBehaviorRememberRecentApps = dockSettings.behaviorRememberRecentApps
        dockRoot.liveBehaviorFilterCurrentDesktop = dockSettings.behaviorFilterCurrentDesktop === true
        dockRoot.liveBehaviorAutoHideDelayMs = dockSettings.behaviorAutoHideDelayMs
        dockRoot.liveScrollWheelAction = dockSettings.scrollWheelAction
        dockRoot.liveDownloadProgressDisplayMode = dockSettings.downloadProgressDisplayMode
        dockRoot.liveMinimizedWindowsPosition = dockRoot.liveDockTaskbarMode
            ? 0
            : (dockSettings.minimizedWindowsPosition !== undefined
                ? dockSettings.minimizedWindowsPosition
                : persistRoot.defaultMinimizedWindowsPosition)
        dockRoot.liveShowWindowPreviews = dockSettings.showWindowPreviews !== undefined ? dockSettings.showWindowPreviews : false
        dockRoot.liveTopBarEnabled = dockSettings.topBarEnabled !== undefined ? dockSettings.topBarEnabled : true
        dockRoot.liveTopBarStyle = dockSettings.topBarStyle !== undefined ? dockSettings.topBarStyle : 0
        dockRoot.liveTopBarTheme = (dockSettings.topBarTheme && String(dockSettings.topBarTheme).length > 0) ? String(dockSettings.topBarTheme) : "follow_dock"
        dockRoot.liveTopBarHeight = Math.max(22, Math.min(52, dockSettings.topBarHeight !== undefined ? dockSettings.topBarHeight : 26))
        dockRoot.liveTopBarExclusiveGap = Math.max(0, Math.min(24, Math.round(Number(dockSettings.topBarExclusiveGap !== undefined ? dockSettings.topBarExclusiveGap : 0))))
        dockRoot.liveTopBarOpacity = Math.max(0.08, Math.min(0.96, dockSettings.topBarOpacity !== undefined ? dockSettings.topBarOpacity : 0.24))
        dockRoot.liveTopBarClockPosition = dockSettings.topBarClockPosition !== undefined ? dockSettings.topBarClockPosition : 0
        dockRoot.liveTopBarShowGlobalMenu = dockSettings.topBarShowGlobalMenu !== undefined ? dockSettings.topBarShowGlobalMenu : true
        dockRoot.liveTopBarShowTray = dockSettings.topBarShowTray !== undefined ? dockSettings.topBarShowTray : true
        dockRoot.liveTopBarShowMedia = dockSettings.topBarShowMedia !== undefined ? dockSettings.topBarShowMedia : true
        dockRoot.liveTopBarShowWorkspaces = dockSettings.topBarShowWorkspaces !== undefined ? dockSettings.topBarShowWorkspaces : true
        dockRoot.liveTopBarShowSeconds = dockSettings.topBarShowSeconds === true
        dockRoot.liveTopBarClockFormat = Math.max(0, Math.min(2, Math.round(Number(dockSettings.topBarClockFormat || 0))))
        dockRoot.liveTopBarHideInFullscreen = dockSettings.topBarHideInFullscreen !== undefined ? dockSettings.topBarHideInFullscreen : true
        dockRoot.liveTopBarDodgeMaximized = dockSettings.topBarDodgeMaximized !== undefined ? dockSettings.topBarDodgeMaximized : true
        dockRoot.liveTopBarDodgeActive = dockSettings.topBarDodgeActive === true
        dockRoot.liveTopBarAutoHide = dockSettings.topBarAutoHide === true
        dockRoot.liveTopBarDoNotDisturb = dockSettings.topBarDoNotDisturb === true
        dockRoot.liveTopBarShowSearch = dockSettings.topBarShowSearch !== undefined ? dockSettings.topBarShowSearch : true
        dockRoot.liveTopBarShowNotifications = dockSettings.topBarShowNotifications !== undefined ? dockSettings.topBarShowNotifications : true
        dockRoot.liveTopBarAdaptiveContrast = dockSettings.topBarAdaptiveContrast !== undefined ? dockSettings.topBarAdaptiveContrast : true
        dockRoot.liveTopBarRevealDelayMs = Math.max(0, Math.min(500, dockSettings.topBarRevealDelayMs !== undefined ? dockSettings.topBarRevealDelayMs : 180))
        dockRoot.liveTopBarShowHardwareMonitor = dockSettings.topBarShowHardwareMonitor !== undefined ? dockSettings.topBarShowHardwareMonitor : true
        dockRoot.liveTopBarShowOsd = dockSettings.topBarShowOsd !== undefined ? dockSettings.topBarShowOsd : true
        dockRoot.liveTopBarShowWeather = dockSettings.topBarShowWeather === true
        dockRoot.liveTopBarWeatherCity = dockSettings.topBarWeatherCity !== undefined ? String(dockSettings.topBarWeatherCity) : ""
        if (typeof topBarBackend !== "undefined" && topBarBackend) {
            topBarBackend.globalMenuEnabled = dockRoot.liveTopBarEnabled && dockRoot.liveTopBarShowGlobalMenu
            topBarBackend.hardwareMonitorEnabled = dockRoot.liveTopBarShowHardwareMonitor
            topBarBackend.osdEnabled = dockRoot.liveTopBarShowOsd
            topBarBackend.weatherManualCity = dockRoot.liveTopBarWeatherCity
            topBarBackend.weatherEnabled = dockRoot.liveTopBarShowWeather
            topBarBackend.doNotDisturb = dockRoot.liveTopBarDoNotDisturb
            topBarBackend.enabled = dockRoot.liveTopBarEnabled || dockRoot.liveDockTaskbarMode
        }
        taskBackend.windowOverviewOnRefocus = dockRoot.liveBehaviorWindowOverviewOnRefocus
        taskBackend.filterByCurrentDesktop = dockRoot.liveBehaviorFilterCurrentDesktop
        taskBackend.fullscreenBrowserClasses = dockRoot.liveFullscreenBrowserClasses
        taskBackend.autoCaptureMinimizedThumbnails = (dockRoot.liveMinimizedWindowsPosition !== 0)
        taskBackend.setDownloadProgressDisplayMode(dockRoot.liveDownloadProgressDisplayMode)
        dockRoot.syncGlobalShortcuts()

        applyScheduledThemeByClock()
        syncThemeWithSystem()
        dockRoot.settingsApplied = true
        dockRoot.updateZone()
        const savedData = dockSettings.dockApps
        const success = dockRoot.populatePinnedAppsFromJson(savedData)
        if (!success || dockRoot.appModel.count === 0) {
            const recovered = taskBackend.loadDockAppsSnapshot()
            if (recovered !== "" && dockRoot.populatePinnedAppsFromJson(recovered) && dockRoot.appModel.count > 0) {
                dockSettings.dockApps = recovered
                if (typeof dockSettings.sync === "function") dockSettings.sync()
                console.warn(qsTr("Configuração recuperada do backup local de segurança."))
            }
        }

        if (dockRoot.appModel.count === 0) {
            const defaults = taskBackend.defaultFirstRunApps() || []
            for (let di = 0; di < defaults.length; ++di) {
                const defApp = defaults[di]
                if (defApp && defApp.name && defApp.cmd) {
                    dockRoot.appModel.append({
                        name: defApp.name,
                        icon: defApp.icon || "application-x-executable",
                        cmd: defApp.cmd
                    })
                }
            }
            if (dockRoot.appModel.count === 0) {
                dockRoot.appModel.append({name: qsTr("Ficheiros"), icon: "system-file-manager", cmd: "dolphin"})
                dockRoot.appModel.append({name: qsTr("Terminal"), icon: "utilities-terminal", cmd: "konsole"})
            }
            dockRoot.saveApps()
        } else {
            taskBackend.saveDockAppsSnapshot(dockSettings.dockApps)
        }
        dockRoot.ensurePermanentFileManagerPinned(true)

        dockRoot.systemModel.clear()
        dockRoot.systemModel.append({name: qsTr("Transferências"), icon: "folder-downloads", cmd: "dolphin ~/Downloads", isSystem: true})
        dockRoot.systemModel.append({name: qsTr("Reciclagem"), icon: "user-trash", cmd: "dolphin trash:/", isSystem: true})
        dockRoot.reloadCustomWidgets()
        if (dockRoot.liveBehaviorRememberRecentApps) {
            dockRoot.loadLastSeenDynamic()
            dockRoot.ghostClearTimer.start()
        }
        if (dockRoot.liveBehaviorShowUnpinnedApps) {
            dockRoot.updateDynamicApps()
        }
        dockRoot.updateMinimizedWindows()
    }
}
