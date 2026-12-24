import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Window
import org.kde.kirigami as Kirigami

// Janela de configurações completa — estilo moderno inspirado no Latte Dock.
Window {
    id: settingsWin

    required property var dock

    readonly property bool isHyprland: typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland

    visible: false
    width: 900
    height: Math.min(720, Math.max(620, Screen.desktopAvailableHeight > 0 ? Screen.desktopAvailableHeight - 96 : 720))
    minimumWidth: 740
    maximumWidth: 1300
    minimumHeight: 620
    maximumHeight: 1000
    title: qsTr("Configurações — AgildoDock")

    readonly property bool settingsDark: dock.liveThemeMode === 0 || dock.liveThemeMode === 2 || dock.liveThemeMode === 3
    readonly property color uiBgColor: settingsDark ? "#DF0B0E15" : "#EAF3F6FA"
    readonly property color uiHeaderBg: settingsDark ? "#5207090F" : "#66E5E9F1"
    readonly property color uiCardBg: settingsDark ? "#85141823" : "#ADFFFFFF"
    readonly property color uiCardBorder: settingsDark ? "#1EFFFFFF" : "#22000000"
    readonly property color uiGlassBorder: settingsDark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.14)
    readonly property color uiTextPrimary: settingsDark ? "#F4F6FA" : "#111827"
    readonly property color uiTextSecondary: settingsDark ? "#9CA4B4" : "#64748B"

    readonly property color uiAccent: dock.accentIdle
    readonly property color uiAccentSoft: dock.accentFocus
    readonly property real uiAccentLum: (0.299 * uiAccent.r) + (0.587 * uiAccent.g) + (0.114 * uiAccent.b)
    readonly property color uiAccentActiveText: uiAccentLum > 0.52 ? "#0A0C12" : "#FFFFFF"

    // ---- Escala tipografica -------------------------------------------------
    // Havia 32 usos de 12px e 11 de 14px: praticamente dois niveis para titulo,
    // rotulo, valor e descricao, todos a competir. Tres degraus claros bastam.
    readonly property int fsTitle: 15    // titulo de seccao
    readonly property int fsBody: 13     // rotulo de controlo
    readonly property int fsHint: 12     // descricao, valores, auxiliar

    // Cantos mais macios e sombra em vez de borda dura.
    readonly property int uiCardRadius: 14

    // ---- Escala de espaco (grid de 4px) -----------------------------------
    // Antes os valores 4/8/10/12/16/20/24 estavam espalhados sem regra; uma
    // escala pequena mantem ritmo visual e torna ajustes futuros triviais.
    readonly property int spaceXs: 4
    readonly property int spaceSm: 8
    readonly property int spaceMd: 12
    readonly property int spaceLg: 16
    readonly property int spaceXl: 20
    // padding interno dos cards e espaco entre elementos dentro deles
    readonly property int cardPadding: spaceMd
    readonly property int cardSpacing: 10
    // cantos pequenos (botoes, campos, selos) vs cantos de card
    readonly property int radiusSm: 6
    readonly property int radiusMd: spaceSm

    // ---- Cores de estado (semanticas, nao cravadas no uso) ----------------
    readonly property color uiSuccess: "#22C55E"
    readonly property color uiDanger: "#EF4444"
    readonly property color uiWarning: "#F59E0B"

    color: isHyprland ? "transparent" : uiBgColor
    flags: isHyprland ? (Qt.Window | Qt.FramelessWindowHint) : (Qt.Window | Qt.WindowTitleHint | Qt.WindowCloseButtonHint)
    transientParent: null

    palette.window: uiBgColor
    palette.windowText: uiTextPrimary
    palette.base: settingsDark ? "#181C26" : "#FFFFFF"
    palette.text: uiTextPrimary
    palette.button: settingsDark ? "#1E2432" : "#E5E7EB"
    palette.buttonText: uiTextPrimary
    palette.highlight: uiAccent
    palette.highlightedText: uiAccentActiveText
    palette.mid: uiCardBorder

    function syncWindowBlur() {
        if (!visible || typeof taskBackend === "undefined" || !taskBackend) {
            return
        }
        taskBackend.enableWindowBlur(settingsWin, true)
    }

    Timer {
        id: settingsBlurSettleTimer
        interval: 50
        repeat: false
        onTriggered: settingsWin.syncWindowBlur()
    }

    Component.onCompleted: {
        if (visible) {
            syncWindowBlur()
            Qt.callLater(syncWindowBlur)
            settingsBlurSettleTimer.restart()
        }
    }

    onActiveChanged: if (active && visible) syncWindowBlur()
    onWidthChanged: if (visible) syncWindowBlur()
    onHeightChanged: if (visible) syncWindowBlur()

    property bool _closingByApply: false

    onClosing: {
        // Fechar pelo X ou por "Cancelar" descarta alterações não aplicadas;
        // apenas "Aplicar & Fechar" grava antes de fechar.
        if (!_closingByApply) {
            carregarValores()
        }
        _closingByApply = false
    }

    // 0: Comportamento, 1: Aparência, 2: Ajustes & Efeitos, 3: Barra Superior
    property int activeTab: 0
    onActiveTabChanged: tabFadeAnim.restart()
    readonly property var sidebarCategories: [
        { label: qsTr("Comportamento"), icon: "settings-configure-symbolic" },
        { label: qsTr("Aparência"), icon: "draw-brush-symbolic" },
        { label: qsTr("Ajustes & Efeitos"), icon: "speedometer-symbolic" },
        { label: qsTr("Barra Superior"), icon: "video-display-symbolic" }
    ]

    // ---- Busca -------------------------------------------------------------
    // Sao 54 controlos espalhados por quatro abas, mais os que o modo avancado
    // revela. Sem busca, encontrar uma opcao concreta obrigava a percorrer tudo.
    property string searchText: ""
    readonly property bool searching: searchText.trim().length > 0

    // Enquanto se procura, as quatro abas ficam visiveis ao mesmo tempo: a
    // opcao pode estar em qualquer uma, e obrigar a adivinhar qual derrotava o efeito.
    function cardMatch(terms) {
        if (!searching)
            return true
        const q = searchText.trim().toLowerCase()
        return terms.toLowerCase().indexOf(q) !== -1
    }
    property bool advancedMode: false


    function dockMarginLabelText() {
        switch (dock.liveDockEdge) {
        case 1: return qsTr("Margem superior")
        case 2: return qsTr("Margem esquerda")
        case 3: return qsTr("Margem direita")
        default: return qsTr("Margem inferior")
        }
    }

    readonly property var screenOptionsModel: {
        var opts = [
            { value: "", label: qsTr("Monitor Principal (Automático)") },
            { value: "__active__", label: qsTr("Seguir Monitor Ativo") }
        ]
        var list = (typeof taskBackend !== "undefined" && taskBackend && taskBackend.availableScreens) ? taskBackend.availableScreens : []
        for (var i = 0; i < list.length; ++i) {
            var sc = list[i]
            if (!sc || !sc.name) continue
            var res = (sc.width > 0 && sc.height > 0) ? (" (" + sc.width + "×" + sc.height + ")") : ""
            var prim = sc.primary === true ? (" — " + qsTr("Principal")) : ""
            opts.push({ value: String(sc.name), label: String(sc.name) + res + prim })
        }
        return opts
    }

    function carregarValores() {
        dock.liveScaleFactor = dock.appSettings.scaleFactor
        dock.liveIconSpacing = dock.appSettings.iconSpacing
        dock.liveDockMargin = dock.appSettings.dockMargin
        dock.liveDockExclusiveGap = Math.max(0, Math.min(24, Math.round(Number(dock.appSettings.dockExclusiveGap !== undefined ? dock.appSettings.dockExclusiveGap : 0))))
        dock.liveBgOpacity = dock.appSettings.bgOpacity
        dock.liveGlassLens = dock.appSettings.glassLens
        dock.liveGlassLensIntensity = dock.appSettings.glassLensIntensity
        dock.liveAppMenuIconSize = dock.appSettings.appMenuIconSize
        dock.liveMinIconSize = dock.appSettings.minIconSize
        dock.liveMaxIconSize = Math.max(dock.appSettings.minIconSize, dock.appSettings.maxIconSize)
        dock.clampMaxIconSizeForZoomCap()
        dock.liveThemeMode = dock.appSettings.themeMode
        dock.liveAccentMode = dock.appSettings.accentMode
        dock.liveWaveIntensity = Math.max(0.6, Math.min(1.0, dock.appSettings.waveIntensity))
        dock.liveDockRadius = dock.appSettings.dockRadius
        dock.liveDockThickness = dock.appSettings.dockThickness !== undefined ? dock.appSettings.dockThickness : 68.0
        dock.liveMonochromeIcons = dock.appSettings.monochromeIcons
        dock.liveIndicatorStyle = dock.appSettings.indicatorStyle
        dock.liveIndicatorScale = dock.appSettings.indicatorScale
        dock.liveBg3dStyle = dock.normalizeBg3dStyle(dock.appSettings.bg3dStyle)
        dock.liveGradientColorA = dock.appSettings.gradientColorA
        dock.liveGradientColorB = dock.appSettings.gradientColorB
        dock.liveGradientColorC = dock.appSettings.gradientColorC
        dock.liveGradientMix = dock.appSettings.gradientMix
        dock.liveBorderWidth = dock.appSettings.borderWidth
        dock.liveBorderGlow = dock.appSettings.borderGlow
        dock.liveShadowStrength = dock.appSettings.shadowStrength
        dock.liveAnimationProfile = dock.appSettings.animationProfile
        dock.liveWaveRadiusFactor = dock.appSettings.waveRadiusFactor
        dock.liveWaveFalloff = dock.appSettings.waveFalloff
        dock.liveWaveInertia = dock.appSettings.waveInertia !== undefined ? dock.appSettings.waveInertia : 1
        dock.liveLaunchBounceIntensity = dock.appSettings.launchBounceIntensity
        dock.liveAutoThemeByActiveApp = dock.appSettings.autoThemeByActiveApp
        dock.liveFollowSystemTheme = dock.appSettings.followSystemTheme === true
        dock.liveHyprWallpaperTint = dock.appSettings.hyprWallpaperTint === true
        dock.liveDockEditMode = dock.appSettings.dockEditMode
        dock.liveDockEdge = dock.appSettings.dockEdge
        dock.liveDockTaskbarMode = dock.appSettings.dockTaskbarMode === true
        dock.liveDockScreenName = dock.appSettings.dockScreenName !== undefined ? String(dock.appSettings.dockScreenName) : ""
        dock.liveDockOffsetX = dock.appSettings.dockOffsetX
        dock.liveDockOffsetY = dock.appSettings.dockOffsetY
        dock.liveLeftClickAction = dock.appSettings.leftClickAction
        dock.liveMiddleClickAction = dock.appSettings.middleClickAction
        dock.liveRightClickAction = dock.appSettings.rightClickAction
        dock.liveToggleDockShortcut = dock.appSettings.toggleDockShortcut
        dock.liveOpenSettingsShortcut = dock.appSettings.openSettingsShortcut
        dock.liveScheduleThemeEnabled = dock.appSettings.scheduleThemeEnabled
        dock.liveDayThemeMode = dock.appSettings.dayThemeMode
        dock.liveNightThemeMode = dock.appSettings.nightThemeMode
        dock.liveNightStartHour = dock.appSettings.nightStartHour
        dock.liveDayStartHour = dock.appSettings.dayStartHour
        dock.liveProfilesJson = dock.appSettings.profilesJson
        dock.liveAppRulesJson = dock.appSettings.appRulesJson
        dock.liveCustomCommandsJson = dock.appSettings.customCommandsJson
        dock.liveWidgetsJson = dock.appSettings.userWidgetsJson
        dock.livePresetName = dock.appSettings.presetName

        dock.liveBehaviorAutoHide = dock.appSettings.behaviorAutoHide
        dock.liveBehaviorDodgeWindows = dock.appSettings.behaviorDodgeWindows
        dock.liveBehaviorHideInFullscreen = dock.appSettings.behaviorHideInFullscreen !== undefined ? dock.appSettings.behaviorHideInFullscreen : true
        dock.liveFullscreenRevealOverBrowsers = dock.appSettings.fullscreenRevealOverBrowsers !== undefined ? dock.appSettings.fullscreenRevealOverBrowsers : true
        dock.liveFullscreenBrowserDwellMs = Math.max(100, Math.min(600, dock.appSettings.fullscreenBrowserDwellMs !== undefined ? Math.round(Number(dock.appSettings.fullscreenBrowserDwellMs)) : 280))
        dock.liveFullscreenBrowserClasses = (dock.appSettings.fullscreenBrowserClasses !== undefined && String(dock.appSettings.fullscreenBrowserClasses).trim().length > 0)
            ? String(dock.appSettings.fullscreenBrowserClasses).trim()
            : "zen,zen-alpha,zen-browser,app.zen_browser.zen,firefox,firefox-esr,org.mozilla.firefox,chromium,google-chrome,brave-browser,vivaldi,vivaldi-stable,microsoft-edge,opera,librewolf,floorp"
        dock.liveBehaviorKeepAppsFocused = dock.appSettings.behaviorKeepAppsFocused
        dock.liveBehaviorWindowOverviewOnRefocus = dock.appSettings.behaviorWindowOverviewOnRefocus
        dock.liveBehaviorShowUnpinnedApps = dock.appSettings.behaviorShowUnpinnedApps
        dock.liveBehaviorPinFileManager = dock.appSettings.behaviorPinFileManager !== undefined ? dock.appSettings.behaviorPinFileManager : true
        dock.liveBehaviorRememberRecentApps = dock.appSettings.behaviorRememberRecentApps
        dock.liveBehaviorFilterCurrentDesktop = dock.appSettings.behaviorFilterCurrentDesktop === true
        dock.liveBehaviorAutoHideDelayMs = dock.appSettings.behaviorAutoHideDelayMs
        dock.liveScrollWheelAction = dock.appSettings.scrollWheelAction
        dock.liveDownloadProgressDisplayMode = dock.appSettings.downloadProgressDisplayMode
        dock.liveMinimizedWindowsPosition = dock.appSettings.minimizedWindowsPosition !== undefined
            ? dock.appSettings.minimizedWindowsPosition
            : ((typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland) ? 0 : 2)
        dock.liveShowWindowPreviews = dock.appSettings.showWindowPreviews !== undefined ? dock.appSettings.showWindowPreviews : false
        dock.liveTopBarEnabled = dock.appSettings.topBarEnabled !== undefined ? dock.appSettings.topBarEnabled : true
        dock.liveTopBarStyle = dock.appSettings.topBarStyle !== undefined ? dock.appSettings.topBarStyle : 0
        dock.liveTopBarTheme = (dock.appSettings.topBarTheme && String(dock.appSettings.topBarTheme).length > 0) ? String(dock.appSettings.topBarTheme) : "follow_dock"
        dock.liveTopBarHeight = dock.appSettings.topBarHeight !== undefined ? dock.appSettings.topBarHeight : 26
        dock.liveTopBarExclusiveGap = Math.max(0, Math.min(24, Math.round(Number(dock.appSettings.topBarExclusiveGap !== undefined ? dock.appSettings.topBarExclusiveGap : 0))))
        dock.liveTopBarOpacity = dock.appSettings.topBarOpacity !== undefined ? dock.appSettings.topBarOpacity : 0.24
        dock.liveTopBarClockPosition = dock.appSettings.topBarClockPosition !== undefined ? dock.appSettings.topBarClockPosition : 0
        dock.liveTopBarShowGlobalMenu = dock.appSettings.topBarShowGlobalMenu !== undefined ? dock.appSettings.topBarShowGlobalMenu : true
        dock.liveTopBarShowTray = dock.appSettings.topBarShowTray !== undefined ? dock.appSettings.topBarShowTray : true
        dock.liveTopBarShowMedia = dock.appSettings.topBarShowMedia !== undefined ? dock.appSettings.topBarShowMedia : true
        dock.liveTopBarShowWorkspaces = dock.appSettings.topBarShowWorkspaces !== undefined ? dock.appSettings.topBarShowWorkspaces : true
        dock.liveTopBarShowSeconds = dock.appSettings.topBarShowSeconds === true
        dock.liveTopBarClockFormat = Math.max(0, Math.min(2, Math.round(Number(dock.appSettings.topBarClockFormat || 0))))
        dock.liveTopBarHideInFullscreen = dock.appSettings.topBarHideInFullscreen !== undefined ? dock.appSettings.topBarHideInFullscreen : true
        dock.liveTopBarDodgeMaximized = dock.appSettings.topBarDodgeMaximized !== undefined ? dock.appSettings.topBarDodgeMaximized : true
        dock.liveTopBarDodgeActive = dock.appSettings.topBarDodgeActive === true
        dock.liveTopBarAutoHide = dock.appSettings.topBarAutoHide === true
        dock.liveTopBarShowSearch = dock.appSettings.topBarShowSearch !== undefined ? dock.appSettings.topBarShowSearch : true
        dock.liveTopBarShowNotifications = dock.appSettings.topBarShowNotifications !== undefined ? dock.appSettings.topBarShowNotifications : true
        dock.liveTopBarAdaptiveContrast = dock.appSettings.topBarAdaptiveContrast !== undefined ? dock.appSettings.topBarAdaptiveContrast : true
        dock.liveTopBarRevealDelayMs = Math.max(0, Math.min(500, dock.appSettings.topBarRevealDelayMs !== undefined ? dock.appSettings.topBarRevealDelayMs : 180))
        dock.liveTopBarShowHardwareMonitor = dock.appSettings.topBarShowHardwareMonitor !== undefined ? dock.appSettings.topBarShowHardwareMonitor : true
        dock.liveTopBarShowOsd = dock.appSettings.topBarShowOsd !== undefined ? dock.appSettings.topBarShowOsd : true
        dock.liveTopBarShowWeather = dock.appSettings.topBarShowWeather === true
        dock.liveTopBarWeatherCity = dock.appSettings.topBarWeatherCity !== undefined ? String(dock.appSettings.topBarWeatherCity) : ""
        taskBackend.windowOverviewOnRefocus = dock.liveBehaviorWindowOverviewOnRefocus
        taskBackend.filterByCurrentDesktop = dock.liveBehaviorFilterCurrentDesktop
        taskBackend.fullscreenBrowserClasses = dock.liveFullscreenBrowserClasses
        taskBackend.setDownloadProgressDisplayMode(dock.liveDownloadProgressDisplayMode)
        dock.syncGlobalShortcuts()
    }

    // Separado do aplicarValores() para existir um "Aplicar" que nao fecha.
    // O corpo e' o mesmo; a diferenca e' so' o fecho no fim daquele.
    function gravarValores() {
        try {
            var minSz = dock.liveMinIconSize
            var maxSz = Math.max(minSz, Math.min(dock.liveMaxIconSize, minSz * 2.0))
            dock.liveMaxIconSize = maxSz

            dock.appSettings.scaleFactor = dock.liveScaleFactor
            dock.appSettings.iconSpacing = dock.liveIconSpacing
            dock.appSettings.dockMargin = dock.liveDockMargin
            dock.appSettings.dockExclusiveGap = Math.max(0, Math.min(24, Math.round(dock.liveDockExclusiveGap)))
            dock.appSettings.bgOpacity = dock.liveBgOpacity
            dock.appSettings.glassLens = dock.liveGlassLens
            dock.appSettings.glassLensIntensity = dock.liveGlassLensIntensity
            dock.appSettings.appMenuIconSize = dock.liveAppMenuIconSize
            dock.appSettings.minIconSize = minSz
            dock.appSettings.maxIconSize = maxSz
            dock.appSettings.themeMode = dock.liveThemeMode
            dock.appSettings.accentMode = dock.liveAccentMode
            dock.appSettings.waveIntensity = dock.liveWaveIntensity
            dock.appSettings.dockRadius = dock.liveDockRadius
            dock.appSettings.dockThickness = dock.liveDockThickness
            dock.appSettings.monochromeIcons = dock.liveMonochromeIcons
            dock.appSettings.indicatorStyle = dock.liveIndicatorStyle
            dock.appSettings.indicatorScale = dock.liveIndicatorScale
            dock.appSettings.bg3dStyle = dock.liveBg3dStyle
            dock.appSettings.gradientColorA = dock.liveGradientColorA
            dock.appSettings.gradientColorB = dock.liveGradientColorB
            dock.appSettings.gradientColorC = dock.liveGradientColorC
            dock.appSettings.gradientMix = dock.liveGradientMix
            dock.appSettings.borderWidth = dock.liveBorderWidth
            dock.appSettings.borderGlow = dock.liveBorderGlow
            dock.appSettings.shadowStrength = dock.liveShadowStrength
            dock.appSettings.animationProfile = dock.liveAnimationProfile
            dock.appSettings.waveRadiusFactor = dock.liveWaveRadiusFactor
            dock.appSettings.waveFalloff = dock.liveWaveFalloff
            dock.appSettings.waveInertia = dock.liveWaveInertia
            dock.appSettings.launchBounceIntensity = dock.liveLaunchBounceIntensity
            dock.appSettings.autoThemeByActiveApp = dock.liveAutoThemeByActiveApp
            dock.appSettings.followSystemTheme = dock.liveFollowSystemTheme
            dock.appSettings.hyprWallpaperTint = dock.liveHyprWallpaperTint
            dock.appSettings.dockEditMode = dock.liveDockEditMode
            dock.appSettings.dockEdge = dock.liveDockEdge
            dock.appSettings.dockTaskbarMode = dock.liveDockTaskbarMode
            dock.appSettings.dockScreenName = dock.liveDockScreenName
            dock.appSettings.dockOffsetX = dock.liveDockOffsetX
            dock.appSettings.dockOffsetY = dock.liveDockOffsetY
            dock.appSettings.leftClickAction = dock.liveLeftClickAction
            dock.appSettings.middleClickAction = dock.liveMiddleClickAction
            dock.appSettings.rightClickAction = dock.liveRightClickAction
            dock.appSettings.toggleDockShortcut = dock.liveToggleDockShortcut
            dock.appSettings.openSettingsShortcut = dock.liveOpenSettingsShortcut
            dock.appSettings.scheduleThemeEnabled = dock.liveScheduleThemeEnabled
            dock.appSettings.dayThemeMode = dock.liveDayThemeMode
            dock.appSettings.nightThemeMode = dock.liveNightThemeMode
            dock.appSettings.nightStartHour = dock.liveNightStartHour
            dock.appSettings.dayStartHour = dock.liveDayStartHour
            dock.appSettings.profilesJson = dock.liveProfilesJson
            dock.appSettings.appRulesJson = dock.liveAppRulesJson
            dock.appSettings.customCommandsJson = dock.liveCustomCommandsJson
            dock.appSettings.userWidgetsJson = dock.liveWidgetsJson
            dock.appSettings.presetName = dock.livePresetName

            dock.appSettings.behaviorAutoHide = dock.liveBehaviorAutoHide
            dock.appSettings.behaviorDodgeWindows = dock.liveBehaviorDodgeWindows
            dock.appSettings.behaviorHideInFullscreen = dock.liveBehaviorHideInFullscreen
            dock.appSettings.fullscreenRevealOverBrowsers = dock.liveFullscreenRevealOverBrowsers
            dock.appSettings.fullscreenBrowserDwellMs = Math.max(100, Math.min(600, Math.round(dock.liveFullscreenBrowserDwellMs)))
            dock.appSettings.fullscreenBrowserClasses = String(dock.liveFullscreenBrowserClasses || "").trim()
            dock.appSettings.behaviorKeepAppsFocused = dock.liveBehaviorKeepAppsFocused
            dock.appSettings.behaviorWindowOverviewOnRefocus = dock.liveBehaviorWindowOverviewOnRefocus
            dock.appSettings.behaviorShowUnpinnedApps = dock.liveBehaviorShowUnpinnedApps
            dock.appSettings.behaviorPinFileManager = dock.liveBehaviorPinFileManager
            dock.appSettings.behaviorRememberRecentApps = dock.liveBehaviorRememberRecentApps
            dock.appSettings.behaviorFilterCurrentDesktop = dock.liveBehaviorFilterCurrentDesktop
            dock.appSettings.behaviorAutoHideDelayMs = dock.liveBehaviorAutoHideDelayMs
            dock.appSettings.scrollWheelAction = dock.liveScrollWheelAction
            dock.appSettings.downloadProgressDisplayMode = dock.liveDownloadProgressDisplayMode
            dock.appSettings.minimizedWindowsPosition = dock.liveMinimizedWindowsPosition
            dock.appSettings.showWindowPreviews = dock.liveShowWindowPreviews
            dock.appSettings.topBarEnabled = dock.liveTopBarEnabled
            dock.appSettings.topBarStyle = dock.liveTopBarStyle
            dock.appSettings.topBarTheme = dock.liveTopBarTheme
            dock.appSettings.topBarHeight = dock.liveTopBarHeight
            dock.appSettings.topBarExclusiveGap = Math.max(0, Math.min(24, Math.round(dock.liveTopBarExclusiveGap)))
            dock.appSettings.topBarOpacity = dock.liveTopBarOpacity
            dock.appSettings.topBarClockPosition = dock.liveTopBarClockPosition
            dock.appSettings.topBarShowGlobalMenu = dock.liveTopBarShowGlobalMenu
            dock.appSettings.topBarShowTray = dock.liveTopBarShowTray
            dock.appSettings.topBarShowMedia = dock.liveTopBarShowMedia
            dock.appSettings.topBarShowWorkspaces = dock.liveTopBarShowWorkspaces
            dock.appSettings.topBarShowSeconds = dock.liveTopBarShowSeconds
            dock.appSettings.topBarClockFormat = dock.liveTopBarClockFormat
            dock.appSettings.topBarHideInFullscreen = dock.liveTopBarHideInFullscreen
            dock.appSettings.topBarDodgeMaximized = dock.liveTopBarDodgeMaximized
            dock.appSettings.topBarDodgeActive = dock.liveTopBarDodgeActive
            dock.appSettings.topBarAutoHide = dock.liveTopBarAutoHide
            dock.appSettings.topBarShowSearch = dock.liveTopBarShowSearch
            dock.appSettings.topBarShowNotifications = dock.liveTopBarShowNotifications
            dock.appSettings.topBarAdaptiveContrast = dock.liveTopBarAdaptiveContrast
            dock.appSettings.topBarRevealDelayMs = dock.liveTopBarRevealDelayMs
            dock.appSettings.topBarShowHardwareMonitor = dock.liveTopBarShowHardwareMonitor
            dock.appSettings.topBarShowOsd = dock.liveTopBarShowOsd
            dock.appSettings.topBarShowWeather = dock.liveTopBarShowWeather
            if (topBarTab) {
                topBarTab.commitPendingEdits()
            }
            dock.appSettings.topBarWeatherCity = dock.liveTopBarWeatherCity
            taskBackend.windowOverviewOnRefocus = dock.liveBehaviorWindowOverviewOnRefocus
            taskBackend.filterByCurrentDesktop = dock.liveBehaviorFilterCurrentDesktop
            taskBackend.fullscreenBrowserClasses = dock.liveFullscreenBrowserClasses
            taskBackend.setDownloadProgressDisplayMode(dock.liveDownloadProgressDisplayMode)
            dock.syncGlobalShortcuts()

            dock.pushCustomizationHistory()
            if (typeof dock.appSettings.sync === "function") {
                dock.appSettings.sync()
            }
            taskBackend.writeUserJsonFile("profiles.json", dock.liveProfilesJson)
            taskBackend.writeUserJsonFile("app_rules.json", dock.liveAppRulesJson)
            taskBackend.writeUserJsonFile("custom_commands.json", dock.liveCustomCommandsJson)
            taskBackend.writeUserJsonFile("widgets.json", dock.liveWidgetsJson)
            dock.reloadCustomWidgets()
            dock.updateZone()
            dock.applyLayerShellFromSettings()
            dock.applyDockRetractedState()
            dock.applyExclusiveZoneNow()
        } catch (e) {
            taskBackend.debugLog("settings", "Aviso em aplicarValores: " + e)
        }
    }

    function aplicarValores() {
        gravarValores()
        _closingByApply = true
        settingsWin.close()
        settingsWin.visible = false
        _closingByApply = false
    }

    function cancelarValores() {
        _closingByApply = false
        carregarValores()
        settingsWin.close()
        settingsWin.visible = false
    }

    // Restaura padrões de fábrica apenas na prévia ao vivo (clique em Aplicar para salvar ou Cancelar para reverter).
    function restaurarPadroes() {
        dock.pushCustomizationHistory()
        dock.liveFollowSystemTheme = false
        dock.liveHyprWallpaperTint = false
        dock.liveBg3dStyle = 3
        dock.applyAppearancePreset("Dark Glass")
        dock.liveScaleFactor = 1.0
        dock.liveIconSpacing = 6.0
        dock.liveDockMargin = 5.0
        dock.liveDockExclusiveGap = 0
        dock.liveMinIconSize = 45.0
        dock.liveMaxIconSize = 67.5
        dock.liveDockRadius = 22.0
        dock.liveDockThickness = 68.0
        dock.liveBorderWidth = 1.0
        dock.liveIndicatorScale = 1.0
        dock.liveGlassLens = true
        dock.liveGlassLensIntensity = 0.55
        dock.liveAppMenuIconSize = 64
        dock.liveWaveIntensity = 1.0
        dock.liveWaveRadiusFactor = 3.15
        dock.liveWaveFalloff = 1.0
        dock.liveWaveInertia = 1
        dock.liveAnimationProfile = 0
        dock.liveLaunchBounceIntensity = 1.0
        dock.liveDockOffsetX = 0
        dock.liveDockOffsetY = 0
        dock.liveDockEdge = 0
        dock.liveDockTaskbarMode = false
        dock.liveBehaviorAutoHide = true
        dock.liveBehaviorDodgeWindows = true
        dock.liveBehaviorHideInFullscreen = true
        dock.liveFullscreenRevealOverBrowsers = true
        dock.liveFullscreenBrowserDwellMs = 280
        dock.liveFullscreenBrowserClasses = "zen,zen-alpha,zen-browser,app.zen_browser.zen,firefox,firefox-esr,org.mozilla.firefox,chromium,google-chrome,brave-browser,vivaldi,vivaldi-stable,microsoft-edge,opera,librewolf,floorp"
        dock.liveBehaviorPinFileManager = true
        dock.liveTopBarEnabled = true
        dock.liveTopBarStyle = 0
        dock.liveTopBarTheme = "follow_dock"
        dock.liveTopBarExclusiveGap = 0
        dock.liveTopBarClockPosition = 0
        dock.liveTopBarClockFormat = 0
        dock.liveTopBarHideInFullscreen = true
        dock.liveTopBarDodgeMaximized = true
        dock.liveTopBarDodgeActive = false
        dock.liveTopBarAutoHide = false
        dock.liveMinimizedWindowsPosition = (typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland) ? 0 : 2
        dock.liveShowWindowPreviews = false
        dock.applyDockRetractedState()
        dock.applyLayerShellFromSettings()
        dock.updateZone()
        dock.dockBg.syncBlurAfterStyleChange()
    }

    function adicionarWidgetPreset(preset) {
        let widgets = []
        try {
            widgets = JSON.parse(dock.liveWidgetsJson || "[]")
            if (!Array.isArray(widgets)) widgets = []
        } catch (e) {
            widgets = []
        }
        widgets.push(preset)
        dock.liveWidgetsJson = JSON.stringify(widgets, null, 2)
    }

    function salvarPerfil(nomePerfil, legacyKeys) {
        let profiles = {}
        try { profiles = JSON.parse(dock.liveProfilesJson || "{}") } catch (e) { profiles = {} }
        if (Array.isArray(legacyKeys)) {
            for (let i = 0; i < legacyKeys.length; ++i) {
                const lk = String(legacyKeys[i] || "")
                if (lk.length > 0 && lk !== nomePerfil && profiles[lk] !== undefined) {
                    delete profiles[lk]
                }
            }
        }
        profiles[nomePerfil] = {
            savedAt: Date.now(),
            presetName: dock.livePresetName,
            themeMode: dock.liveThemeMode,
            accentMode: dock.liveAccentMode,
            bg3dStyle: dock.liveBg3dStyle,
            bgOpacity: dock.liveBgOpacity,
            glassLens: dock.liveGlassLens,
            glassLensIntensity: dock.liveGlassLensIntensity,
            appMenuIconSize: dock.liveAppMenuIconSize,
            gradientColorA: dock.liveGradientColorA,
            gradientColorB: dock.liveGradientColorB,
            gradientColorC: dock.liveGradientColorC,
            gradientMix: dock.liveGradientMix,
            borderGlow: dock.liveBorderGlow,
            borderWidth: dock.liveBorderWidth,
            shadowStrength: dock.liveShadowStrength,
            dockRadius: dock.liveDockRadius,
            dockThickness: dock.liveDockThickness,
            monochromeIcons: dock.liveMonochromeIcons,
            indicatorStyle: dock.liveIndicatorStyle,
            indicatorScale: dock.liveIndicatorScale,
            scaleFactor: dock.liveScaleFactor,
            iconSpacing: dock.liveIconSpacing,
            dockMargin: dock.liveDockMargin,
            dockExclusiveGap: dock.liveDockExclusiveGap,
            minIconSize: dock.liveMinIconSize,
            maxIconSize: dock.liveMaxIconSize,
            waveIntensity: dock.liveWaveIntensity,
            waveRadiusFactor: dock.liveWaveRadiusFactor,
            waveFalloff: dock.liveWaveFalloff,
            animationProfile: dock.liveAnimationProfile,
            launchBounceIntensity: dock.liveLaunchBounceIntensity,
            dockEdge: dock.liveDockEdge,
            dockTaskbarMode: dock.liveDockTaskbarMode,
            behaviorPinFileManager: dock.liveBehaviorPinFileManager,
            behaviorAutoHide: dock.liveBehaviorAutoHide,
            behaviorDodgeWindows: dock.liveBehaviorDodgeWindows,
            topBarEnabled: dock.liveTopBarEnabled,
            topBarStyle: dock.liveTopBarStyle,
            topBarTheme: dock.liveTopBarTheme,
            topBarDodgeActive: dock.liveTopBarDodgeActive,
            hyprWallpaperTint: dock.liveHyprWallpaperTint,
            topBarExclusiveGap: dock.liveTopBarExclusiveGap,
            topBarClockPosition: dock.liveTopBarClockPosition,
            topBarClockFormat: dock.liveTopBarClockFormat,
            minimizedWindowsPosition: dock.liveMinimizedWindowsPosition,
            showWindowPreviews: dock.liveShowWindowPreviews
        }
        dock.liveProfilesJson = JSON.stringify(profiles)
    }

    function aplicarPerfil(nomePerfil, legacyKeys) {
        try {
            let profiles = JSON.parse(dock.liveProfilesJson || "{}")
            let p = profiles[nomePerfil]
            if (!p && Array.isArray(legacyKeys)) {
                for (let i = 0; i < legacyKeys.length; ++i) {
                    const lk = String(legacyKeys[i] || "")
                    if (lk.length > 0 && profiles[lk]) {
                        p = profiles[lk]
                        break
                    }
                }
            }
            if (!p) return
            dock.pushCustomizationHistory()
            if (p.presetName !== undefined) dock.livePresetName = String(p.presetName)
            if (p.themeMode !== undefined) dock.liveThemeMode = p.themeMode
            if (p.accentMode !== undefined) dock.liveAccentMode = p.accentMode
            if (p.bg3dStyle !== undefined) dock.liveBg3dStyle = dock.normalizeBg3dStyle(p.bg3dStyle)
            if (p.bgOpacity !== undefined) dock.liveBgOpacity = p.bgOpacity
            if (p.glassLens !== undefined) dock.liveGlassLens = p.glassLens
            if (p.glassLensIntensity !== undefined) dock.liveGlassLensIntensity = p.glassLensIntensity
            if (p.appMenuIconSize !== undefined) dock.liveAppMenuIconSize = p.appMenuIconSize
            if (p.gradientColorA !== undefined) dock.liveGradientColorA = p.gradientColorA
            if (p.gradientColorB !== undefined) dock.liveGradientColorB = p.gradientColorB
            if (p.gradientColorC !== undefined) dock.liveGradientColorC = p.gradientColorC
            if (p.gradientMix !== undefined) dock.liveGradientMix = p.gradientMix
            if (p.borderGlow !== undefined) dock.liveBorderGlow = p.borderGlow
            if (p.borderWidth !== undefined) dock.liveBorderWidth = p.borderWidth
            if (p.shadowStrength !== undefined) dock.liveShadowStrength = p.shadowStrength
            if (p.dockRadius !== undefined) dock.liveDockRadius = p.dockRadius
            if (p.dockThickness !== undefined) dock.liveDockThickness = p.dockThickness
            if (p.monochromeIcons !== undefined) dock.liveMonochromeIcons = p.monochromeIcons
            if (p.indicatorStyle !== undefined) dock.liveIndicatorStyle = p.indicatorStyle
            if (p.indicatorScale !== undefined) dock.liveIndicatorScale = p.indicatorScale
            if (p.scaleFactor !== undefined) dock.liveScaleFactor = p.scaleFactor
            if (p.iconSpacing !== undefined) dock.liveIconSpacing = p.iconSpacing
            if (p.dockMargin !== undefined) dock.liveDockMargin = p.dockMargin
            if (p.dockExclusiveGap !== undefined) dock.liveDockExclusiveGap = Math.max(0, Math.min(24, Math.round(Number(p.dockExclusiveGap))))
            if (p.minIconSize !== undefined) dock.liveMinIconSize = p.minIconSize
            if (p.maxIconSize !== undefined) {
                dock.liveMaxIconSize = Math.max(p.minIconSize || dock.liveMinIconSize, p.maxIconSize)
                dock.clampMaxIconSizeForZoomCap()
            }
            if (p.waveIntensity !== undefined) dock.liveWaveIntensity = p.waveIntensity
            if (p.waveRadiusFactor !== undefined) dock.liveWaveRadiusFactor = p.waveRadiusFactor
            if (p.waveFalloff !== undefined) dock.liveWaveFalloff = p.waveFalloff
            if (p.animationProfile !== undefined) dock.liveAnimationProfile = p.animationProfile
            if (p.launchBounceIntensity !== undefined) dock.liveLaunchBounceIntensity = p.launchBounceIntensity
            if (p.dockEdge !== undefined) dock.liveDockEdge = p.dockEdge
            if (p.topBarEnabled !== undefined) dock.liveTopBarEnabled = p.topBarEnabled === true
            if (p.topBarStyle !== undefined) dock.liveTopBarStyle = p.topBarStyle
            if (p.topBarTheme !== undefined) dock.liveTopBarTheme = String(p.topBarTheme)
            if (p.topBarDodgeActive !== undefined) dock.liveTopBarDodgeActive = p.topBarDodgeActive === true
            if (p.hyprWallpaperTint !== undefined) dock.liveHyprWallpaperTint = p.hyprWallpaperTint === true
            if (p.topBarExclusiveGap !== undefined) dock.liveTopBarExclusiveGap = Math.max(0, Math.min(24, Math.round(Number(p.topBarExclusiveGap))))
            if (p.topBarClockPosition !== undefined) dock.liveTopBarClockPosition = p.topBarClockPosition
            if (p.topBarClockFormat !== undefined) dock.liveTopBarClockFormat = Math.max(0, Math.min(2, Math.round(Number(p.topBarClockFormat))))
            if (p.dockTaskbarMode !== undefined) dock.liveDockTaskbarMode = p.dockTaskbarMode === true
            if (p.behaviorPinFileManager !== undefined) dock.liveBehaviorPinFileManager = p.behaviorPinFileManager === true
            if (p.behaviorAutoHide !== undefined) dock.liveBehaviorAutoHide = p.behaviorAutoHide === true
            if (p.behaviorDodgeWindows !== undefined) dock.liveBehaviorDodgeWindows = p.behaviorDodgeWindows === true
            if (p.minimizedWindowsPosition !== undefined) {
                dock.liveMinimizedWindowsPosition = dock.liveDockTaskbarMode ? 0 : p.minimizedWindowsPosition
            }
            if (p.showWindowPreviews !== undefined) dock.liveShowWindowPreviews = p.showWindowPreviews === true
            dock.applyDockRetractedState()
            dock.applyLayerShellFromSettings()
            dock.updateZone()
            dock.dockBg.syncBlurAfterStyleChange()
        } catch (e) {}
    }

    onVisibleChanged: {
        if (visible) {
            _closingByApply = false
            carregarValores()
            var g = null
            if (dock && dock.screen)
                g = dock.screen.geometry
            if (g) {
                settingsWin.x = Math.round(g.x + (g.width - settingsWin.width) / 2)
                settingsWin.y = Math.round(g.y + (g.height - settingsWin.height) / 2)
            } else {
                settingsWin.x = Math.round((Screen.width - settingsWin.width) / 2)
                settingsWin.y = Math.round((Screen.height - settingsWin.height) / 2)
            }
            syncWindowBlur()
            Qt.callLater(syncWindowBlur)
            settingsBlurSettleTimer.restart()
        } else if (typeof taskBackend !== "undefined" && taskBackend) {
            taskBackend.enableWindowBlur(settingsWin, false)
        }
    }

    Shortcut {
        sequence: "Escape"
        enabled: settingsWin.visible
        onActivated: {
            if (settingsWin.searching) {
                settingsWin.searchText = ""
                buscaField.text = ""
            } else {
                settingsWin.cancelarValores()
            }
        }
    }

    NumberAnimation {
        id: tabFadeAnim
        target: settingsScrollView
        property: "opacity"
        from: 0.72
        to: 1.0
        duration: 110
        easing.type: Easing.OutQuad
    }

    Rectangle {
        id: glassShell
        anchors.fill: parent
        radius: settingsWin.isHyprland ? 16 : 0
        clip: true
        color: settingsWin.uiBgColor
        border.width: settingsWin.isHyprland ? 1 : 0
        border.color: settingsWin.uiGlassBorder
        antialiasing: true

        // Realce especular sutil de 1px na borda superior da janela em modo escuro
        Rectangle {
            visible: settingsWin.settingsDark && settingsWin.isHyprland
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 1
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            height: 1
            z: 80
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.22) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        // Alça discreta de redimensionamento no canto inferior direito (Hyprland frameless)
        MouseArea {
            visible: settingsWin.isHyprland
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: 16
            height: 16
            z: 90
            cursorShape: Qt.SizeFDiagCursor
            onPressed: settingsWin.startSystemResize(Qt.BottomEdge | Qt.RightEdge)
        }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // ================= HEADER / TOP BAR (ESTILO LATTE) =================
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 56
            implicitHeight: 56
            z: 50
            color: settingsWin.uiHeaderBg

            MouseArea {
                anchors.fill: parent
                z: 0
                onPressed: {
                    if (settingsWin.isHyprland) {
                        settingsWin.startSystemMove()
                    }
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 16
                z: 10

                Item {
                    Layout.preferredWidth: 204
                    Layout.maximumWidth: 204
                    Layout.fillWidth: false
                    implicitHeight: brandRow.implicitHeight

                    RowLayout {
                        id: brandRow
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Rectangle {
                            width: 28; height: 28; radius: 8
                            color: settingsWin.settingsDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.06)
                            border.color: settingsWin.uiCardBorder; border.width: 1
                            Image {
                                id: dockBrandImg
                                anchors.fill: parent
                                anchors.margins: 2
                                source: "image://dockicon/agildodock"
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                visible: status === Image.Ready
                            }
                            Text {
                                anchors.centerIn: parent
                                text: "A"
                                font.weight: Font.DemiBold
                                font.pixelSize: settingsWin.fsTitle
                                color: settingsWin.uiTextPrimary
                                visible: dockBrandImg.status !== Image.Ready
                            }
                        }
                        Text {
                            text: "AgildoDock"
                            font.pixelSize: 15
                            font.italic: true
                            font.weight: Font.DemiBold
                            color: settingsWin.uiTextPrimary
                        }
                        Rectangle {
                            visible: settingsWin.isHyprland
                            implicitWidth: hyprBadgeTxt.implicitWidth + 10
                            implicitHeight: 18
                            radius: 9
                            color: Qt.rgba(settingsWin.uiAccent.r, settingsWin.uiAccent.g, settingsWin.uiAccent.b, 0.18)
                            border.width: 1
                            border.color: Qt.rgba(settingsWin.uiAccent.r, settingsWin.uiAccent.g, settingsWin.uiAccent.b, 0.38)
                            Text {
                                id: hyprBadgeTxt
                                anchors.centerIn: parent
                                text: "Hyprland"
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                color: settingsWin.uiAccent
                            }
                        }
                    }
                }

                Label {
                    text: settingsWin.searching
                          ? qsTr("Resultados da busca")
                          : (settingsWin.sidebarCategories[settingsWin.activeTab]
                             ? settingsWin.sidebarCategories[settingsWin.activeTab].label
                             : "")
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                    color: settingsWin.uiTextPrimary
                }

                Item { Layout.fillWidth: true }


                // Toggle Modo Avançado (Advanced)
                RowLayout {
                    spacing: 6
                    Label { text: qsTr("Avançado"); color: settingsWin.advancedMode ? settingsWin.uiAccent : settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint; font.weight: settingsWin.advancedMode ? Font.DemiBold : Font.Normal }
                    Switch {
                        checked: settingsWin.advancedMode
                        onToggled: settingsWin.advancedMode = checked
                        Accessible.name: qsTr("Avançado")
                    }
                }

                // Botão fechar nativo para janela frameless
                Rectangle {
                    visible: settingsWin.isHyprland
                    implicitWidth: 28
                    implicitHeight: 28
                    radius: 14
                    color: closeHeaderMouse.containsMouse ? "#38EF4444" : Qt.rgba(1, 1, 1, 0.06)
                    border.width: 1
                    border.color: closeHeaderMouse.containsMouse ? "#80EF4444" : settingsWin.uiCardBorder
                    Behavior on color { ColorAnimation { duration: 100 } }

                    activeFocusOnTab: true
                    Keys.onSpacePressed: settingsWin.cancelarValores()
                    Keys.onReturnPressed: settingsWin.cancelarValores()
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Fechar")
                    Accessible.onPressAction: settingsWin.cancelarValores()

                    Text {
                        anchors.centerIn: parent
                        text: "✕"
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: closeHeaderMouse.containsMouse ? "#FCA5A5" : settingsWin.uiTextSecondary
                    }

                    MouseArea {
                        id: closeHeaderMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: settingsWin.cancelarValores()
                    }
                }
            }

            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: settingsWin.uiCardBorder
            }
        }

        // ================= CORPO: BARRA LATERAL + CONTEÚDO =================
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // Barra lateral no lugar das abas no topo. As abas horizontais nao
            // escalam: cada categoria nova rouba largura das outras. Numa
            // coluna cabem quantas forem precisas, e a busca fica logo acima,
            // que e' onde se procura por ela.
            Rectangle {
                Layout.preferredWidth: 220
                Layout.fillHeight: true
                color: settingsWin.uiHeaderBg

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 6

                    // ---- Busca ----
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 34
                        radius: 8
                        color: settingsWin.uiCardBg
                        border.width: 1
                        border.color: buscaField.activeFocus ? settingsWin.uiAccent
                                                             : settingsWin.uiCardBorder

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 6
                            spacing: 4

                            Label {
                                text: "⌕"
                                font.pixelSize: 15
                                color: settingsWin.uiTextSecondary
                            }
                            TextField {
                                id: buscaField
                                Layout.fillWidth: true
                                placeholderText: qsTr("Procurar…")
                                text: settingsWin.searchText
                                onTextChanged: settingsWin.searchText = text
                                background: Item {}
                                color: settingsWin.uiTextPrimary
                                font.pixelSize: settingsWin.fsHint
                                Accessible.name: qsTr("Procurar nas definições")
                            }
                            Rectangle {
                                id: clearSearchBtn
                                visible: settingsWin.searching
                                implicitWidth: 18
                                implicitHeight: 18
                                radius: 9
                                color: clearSearchMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : "transparent"
                                function clearSearch() { settingsWin.searchText = ""; buscaField.text = "" }
                                activeFocusOnTab: true
                                Keys.onSpacePressed: clearSearchBtn.clearSearch()
                                Keys.onReturnPressed: clearSearchBtn.clearSearch()
                                Accessible.role: Accessible.Button
                                Accessible.name: qsTr("Limpar busca")
                                Accessible.onPressAction: clearSearchBtn.clearSearch()
                                Text { anchors.centerIn: parent; text: "✕"; color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                                MouseArea {
                                    id: clearSearchMouse
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: clearSearchBtn.clearSearch()
                                }
                            }
                        }
                    }

                    Item { implicitHeight: 6 }

                    // ---- Categorias ----
                    Repeater {
                        model: settingsWin.sidebarCategories

                        Rectangle {
                            id: catItem
                            required property int index
                            required property var modelData
                            readonly property bool isSelected: !settingsWin.searching && settingsWin.activeTab === index
                            Layout.fillWidth: true
                            implicitHeight: 36
                            radius: settingsWin.radiusMd
                            // Enquanto se procura, nenhuma categoria fica marcada:
                            // o resultado vem de todas, e destacar uma seria mentira.
                            color: isSelected
                                   ? Qt.rgba(settingsWin.uiAccent.r, settingsWin.uiAccent.g, settingsWin.uiAccent.b, 0.18)
                                   : (catMouse.containsMouse
                                      ? (settingsWin.settingsDark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(0, 0, 0, 0.05))
                                      : "transparent")
                            border.width: isSelected ? 1 : 0
                            border.color: Qt.rgba(settingsWin.uiAccent.r, settingsWin.uiAccent.g, settingsWin.uiAccent.b, 0.42)
                            Behavior on color { ColorAnimation { duration: 100 } }

                            Rectangle {
                                visible: catItem.isSelected
                                width: 3
                                height: 18
                                radius: 1.5
                                anchors.left: parent.left
                                anchors.leftMargin: 3
                                anchors.verticalCenter: parent.verticalCenter
                                color: settingsWin.uiAccent
                            }

                            function activate() {
                                settingsWin.activeTab = catItem.index
                                settingsWin.searchText = ""
                                buscaField.text = ""
                            }

                            activeFocusOnTab: true
                            Keys.onSpacePressed: catItem.activate()
                            Keys.onReturnPressed: catItem.activate()
                            Keys.onEnterPressed: catItem.activate()
                            Accessible.role: Accessible.Button
                            Accessible.name: catItem.modelData.label
                            Accessible.checked: catItem.isSelected
                            Accessible.onPressAction: catItem.activate()

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: settingsWin.spaceMd
                                anchors.rightMargin: settingsWin.spaceSm
                                spacing: settingsWin.spaceSm

                                Kirigami.Icon {
                                    source: catItem.modelData.icon
                                    implicitWidth: 16
                                    implicitHeight: 16
                                    isMask: true
                                    color: catItem.isSelected ? settingsWin.uiAccent : settingsWin.uiTextSecondary
                                }

                                Label {
                                    Layout.fillWidth: true
                                    text: catItem.modelData.label
                                    font.pixelSize: settingsWin.fsBody
                                    font.weight: catItem.isSelected ? Font.DemiBold : Font.Normal
                                    color: settingsWin.uiTextPrimary
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: catMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: catItem.activate()
                            }

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -2
                                radius: catItem.radius + 2
                                color: "transparent"
                                border.width: 2
                                border.color: settingsWin.uiAccent
                                visible: catItem.activeFocus
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }

                Rectangle {
                    anchors.right: parent.right
                    height: parent.height
                    width: 1
                    color: settingsWin.uiCardBorder
                }
            }

        ScrollView {
            id: settingsScrollView
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: availableWidth
            ScrollBar.vertical.policy: ScrollBar.AsNeeded

            property real scrollTarget: 0
            property bool scrollAnimating: false

            NumberAnimation {
                id: settingsSmoothScrollAnim
                target: settingsScrollView.contentItem
                property: "contentY"
                duration: 200
                easing.type: Easing.OutCubic
                onStopped: settingsScrollView.scrollAnimating = false
            }

            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: function(evento) {
                    var flick = settingsScrollView.contentItem
                    if (!flick) return
                    var limite = Math.max(0, flick.contentHeight - flick.height)
                    if (limite <= 0) return

                    var pixels = evento.pixelDelta.y
                    if (pixels !== 0) {
                        settingsSmoothScrollAnim.stop()
                        settingsScrollView.scrollAnimating = false
                        flick.contentY = Math.max(0, Math.min(limite, flick.contentY - pixels))
                        evento.accepted = true
                        return
                    }

                    var graus = evento.angleDelta.y
                    if (graus === 0) return
                    var passo = -(graus / 120) * 96

                    if (Math.abs(graus) < 120) {
                        settingsSmoothScrollAnim.stop()
                        settingsScrollView.scrollAnimating = false
                        flick.contentY = Math.max(0, Math.min(limite, flick.contentY + passo))
                        evento.accepted = true
                        return
                    }

                    var base = settingsScrollView.scrollAnimating ? settingsScrollView.scrollTarget : flick.contentY
                    var destino = Math.max(0, Math.min(limite, base + passo))
                    if (Math.abs(destino - flick.contentY) < 1) {
                        evento.accepted = true
                        return
                    }
                    settingsScrollView.scrollTarget = destino
                    settingsScrollView.scrollAnimating = true
                    settingsSmoothScrollAnim.stop()
                    settingsSmoothScrollAnim.from = flick.contentY
                    settingsSmoothScrollAnim.to = destino
                    settingsSmoothScrollAnim.start()
                    evento.accepted = true
                }
            }

            ColumnLayout {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 16
                spacing: 16
                Layout.topMargin: 16
                Layout.bottomMargin: 16

                Label {
                    visible: !taskBackend.windowManagementAvailable
                    text: qsTr("⚠️ Gestão de janelas indisponível nesta sessão (requer Plasma Wayland, Hyprland ou X11).")
                    wrapMode: Text.WordWrap
                    font.pixelSize: settingsWin.fsHint
                    color: settingsWin.uiWarning
                    Layout.fillWidth: true
                }

                DockSettingsBehaviorTab { settingsWin: settingsWin; dock: settingsWin.dock }
                DockSettingsAppearanceTab { settingsWin: settingsWin; dock: settingsWin.dock }
                DockSettingsTweaksTab { settingsWin: settingsWin; dock: settingsWin.dock }
                DockSettingsTopBarTab { id: topBarTab; settingsWin: settingsWin; dock: settingsWin.dock }
            }
        }
        }


        // ================= RODAPÉ / FOOTER (AÇÕES GLOBAIS) =================
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 56
            implicitHeight: 56
            z: 50
            color: settingsWin.uiHeaderBg

            Rectangle {
                anchors.top: parent.top
                width: parent.width
                height: 1
                color: settingsWin.uiCardBorder
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 12

                // "Encerrar doca" saiu daqui de proposito. Fechava a doca
                // inteira e estava encostado ao "Restaurar Padroes", a dois
                // botoes do "Cancelar" -- um clique ao lado e a doca desaparecia.
                // Passou para a seccao avancada, com confirmacao.
                SettingsActionBtn {
                    text: qsTr("Restaurar Padrões")
                    onClicked: settingsWin.restaurarPadroes()
                }

                Item { Layout.fillWidth: true }

                SettingsActionBtn {
                    text: qsTr("Cancelar")
                    onClicked: settingsWin.cancelarValores()
                }

                // Os controlos ja' aplicam ao vivo, mas so' havia como confirmar
                // saindo. Para acertar o visual era preciso fechar, olhar e
                // reabrir a cada ajuste.
                SettingsActionBtn {
                    text: qsTr("Aplicar")
                    onClicked: settingsWin.gravarValores()
                }

                SettingsActionBtn {
                    text: qsTr("Aplicar & Fechar")
                    highlighted: true
                    onClicked: settingsWin.aplicarValores()
                }
            }
        }
    }
    }
}
