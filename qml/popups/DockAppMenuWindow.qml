import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami

// Lançador "Aplicativos" fiel ao macOS 26 Tahoe:
// - Centralizado no meio do ecrã em Liquid Glass translúcido
// - Cabeçalho minimalista: ícone "A" + busca inline "Aplicativos" + botão circular "•••"
// - Linha compacta com as 7 categorias sem "Todos" (clicar ativa/desativa filtro)
// - Grade de 7 colunas com faixa superior de 7 sugeridos + divisória fina dentro da rolagem
Window {
    id: appMenuWin

    required property var dock

    readonly property int gridDynamicCols: macAppsGrid ? macAppsGrid.dynamicCols : 7
    function openAppContextMenu(px, py, app) {
        menuOverlays.openAppContextMenu(px, py, app)
    }

    property Item anchorItem: null
    property real anchorGlobalX: 0
    property real anchorGlobalY: 0
    property string searchText: ""
    property string selectedCategory: "all"
    property string viewMode: "grid" // "grid" ou "list" (trocado pelo menu •••)
    property var allAppsList: []
    property var suggestedApps: []
    property var pinnedCmdMap: ({})
    property bool menuOpen: false
    property int keyboardIndex: -1
    property double lastClosedAtMs: 0
    property bool _suppressFilterUpdate: false
    property bool _suggestedDirty: true

    function rebuildPinnedCmdMap() {
        var map = {}
        if (dock && dock.appModel) {
            for (var i = 0; i < dock.appModel.count; ++i) {
                var it = dock.appModel.get(i)
                if (it && it.cmd) {
                    var k = String(it.cmd).trim().toLowerCase()
                    map[k] = true
                    var canon = dock.normalizeAppCommandKey(it.cmd)
                    if (canon) map[canon] = true
                }
            }
        }
        pinnedCmdMap = map
    }

    function isCmdPinnedFast(cmd) {
        if (!cmd) return false
        var k = String(cmd).trim().toLowerCase()
        if (pinnedCmdMap[k]) return true
        var canon = dock ? dock.normalizeAppCommandKey(cmd) : ""
        return canon ? !!pinnedCmdMap[canon] : false
    }

    // Monta exatamente 7 aplicativos sugeridos para a 1ª fila (igual ao macOS Tahoe):
    // prioriza os mais usados e completa até 7 com apps fixados/populares sem duplicar.
    function rebuildSuggestedApps() {
        var counts = (typeof taskBackend !== "undefined" && taskBackend) ? (taskBackend.appLaunchCounts() || {}) : {}
        var seen = {}
        var out = []

        var scored = []
        for (var i = 0; i < allAppsList.length; ++i) {
            var a = allAppsList[i]
            if (!a || !a.cmd || isAppHidden(a)) continue
            var c = Number(counts[a.cmd] || 0)
            if (c > 0) {
                scored.push({
                    name: a.name,
                    icon: a.icon,
                    cmd: a.cmd,
                    comment: a.comment || "",
                    count: c
                })
            }
        }
        scored.sort(function(x, y) { return y.count - x.count })
        for (var s = 0; s < scored.length && out.length < 7; ++s) {
            var sk = getAppKey(scored[s])
            if (!seen[sk]) {
                seen[sk] = true
                out.push(scored[s])
            }
        }

        // Completa até 7 com apps fixados na dock (ex.: Dolphin, navegadores, terminal, ajustes)
        if (out.length < 7 && dock && dock.appModel) {
            for (var p = 0; p < dock.appModel.count && out.length < 7; ++p) {
                var pit = dock.appModel.get(p)
                if (!pit || !pit.cmd) continue
                var pObj = {
                    name: pit.name || "",
                    icon: pit.icon || "application-x-executable",
                    cmd: pit.cmd || "",
                    comment: ""
                }
                if (isAppHidden(pObj)) continue
                var pk = getAppKey(pObj)
                if (!seen[pk]) {
                    seen[pk] = true
                    out.push(pObj)
                }
            }
        }

        // Fallback final caso ainda falte completar 7
        for (var j = 0; j < allAppsList.length && out.length < 7; ++j) {
            var fb = allAppsList[j]
            if (!fb || !fb.cmd || isAppHidden(fb)) continue
            var fk = getAppKey(fb)
            if (!seen[fk]) {
                seen[fk] = true
                out.push({
                    name: fb.name,
                    icon: fb.icon,
                    cmd: fb.cmd,
                    comment: fb.comment || ""
                })
            }
        }

        suggestedApps = out.slice(0, 7)
    }

    readonly property bool isLightTheme: dock.liveThemeMode === 1

    readonly property color menuPanelBg: isLightTheme
        ? Qt.rgba(0.95, 0.96, 0.98, 0.78)
        : Qt.rgba(0.11, 0.12, 0.15, 0.56)
    readonly property color menuPillBg: isLightTheme
        ? Qt.rgba(0.0, 0.0, 0.0, 0.08)
        : Qt.rgba(1.0, 1.0, 1.0, 0.13)
    readonly property color menuPillHover: isLightTheme
        ? Qt.rgba(0.0, 0.0, 0.0, 0.14)
        : Qt.rgba(1.0, 1.0, 1.0, 0.22)
    readonly property color menuPillActiveBg: isLightTheme
        ? Qt.rgba(0.08, 0.09, 0.12, 0.85)
        : Qt.rgba(1.0, 1.0, 1.0, 0.88)
    readonly property color menuPillActiveText: isLightTheme ? "#FFFFFF" : "#14161B"
    readonly property color menuTextPrimary: isLightTheme ? "#111827" : "#FFFFFF"
    readonly property color menuTextSecondary: isLightTheme ? "#4B5563" : Qt.rgba(1, 1, 1, 0.72)
    readonly property color menuBorder: isLightTheme ? Qt.rgba(0, 0, 0, 0.15) : Qt.rgba(1, 1, 1, 0.28)
    readonly property color menuDivider: isLightTheme ? Qt.rgba(0, 0, 0, 0.11) : Qt.rgba(1, 1, 1, 0.14)

    // Proporção exata da janela "Aplicativos" do macOS 26 Tahoe (7 colunas fixas; acompanha liveAppMenuIconSize)
    readonly property int requestedGridIconPx: Math.max(32, Math.round(dock.liveAppMenuIconSize * dock.liveScaleFactor))
    readonly property real _minWidthFor7Cols: Math.round(7 * (requestedGridIconPx + (26 * dock.liveScaleFactor)) + (26 * dock.liveScaleFactor))
    readonly property real _maxScreenMenuWidth: Math.round((dock.screen ? dock.screen.width * 0.88 : 1400))
    readonly property real defaultMenuWidth: Math.min(_maxScreenMenuWidth, Math.max(Math.round(850 * dock.liveScaleFactor), _minWidthFor7Cols))
    readonly property real defaultMenuHeight: Math.round(525 * dock.liveScaleFactor)

    readonly property real userMenuWidth: defaultMenuWidth
    property real userMenuHeight: defaultMenuHeight
    property int fixedPanelTopY: 0
    property bool isResizing: false

    readonly property real menuShadowPad: 24 * dock.liveScaleFactor
    // No Hyprland (follow_mouse=1), cobre o monitor inteiro com backdrop transparente + foco
    // exclusivo: evita que cruzar janelas entre a doca e os ícones roube foco e feche o menu.
    readonly property bool fullScreenBackdrop: Boolean(typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland)

    title: "AgildoDock App Menu"
    objectName: "agildodock-appmenu"
    width: fullScreenBackdrop
           ? ((appMenuWin.screen || dock.screen) ? (appMenuWin.screen || dock.screen).width : 1920)
           : Math.round(userMenuWidth + (menuShadowPad * 2))
    height: fullScreenBackdrop
            ? ((appMenuWin.screen || dock.screen) ? (appMenuWin.screen || dock.screen).height : 1080)
            : Math.round(userMenuHeight + (menuShadowPad * 2))
    // Sem Qt.Popup e com transientParent: null: usa LayerShellOverlay (evita "Cannot attach popup of unknown type").
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
    color: "transparent"
    transientParent: null

    property var hiddenAppsMap: ({})
    property int hiddenAppsCount: 0

    Component.onCompleted: {
        taskBackend.initLayerShellPopup(appMenuWin, "agildodock-appmenu")
        loadUserSize()
        loadHiddenApps()
    }

    Connections {
        target: taskBackend
        function onInstalledAppsChanged() {
            appMenuWin._suggestedDirty = true
            if (appMenuWin.visible || appMenuWin.menuOpen) {
                appMenuWin.allAppsList = taskBackend.getAllInstalledApps()
                appMenuWin.rebuildSuggestedApps()
                appMenuWin._suggestedDirty = false
                appMenuWin.updateFilteredModel()
            } else {
                appMenuWin.allAppsList = []
                filteredAppsModel.clear()
                appMenuWin.suggestedApps = []
            }
        }
    }

    function getAppKey(app) {
        if (!app) return ""
        var cmd = String(app.cmd || "").trim().toLowerCase()
        var name = String(app.name || "").trim().toLowerCase()
        if (cmd.length > 0) return cmd
        return name
    }

    function loadHiddenApps() {
        try {
            var raw = taskBackend.readUserJsonFile("dock_hidden_apps.json")
            if (raw && raw.trim().length > 0) {
                var arr = JSON.parse(raw)
                if (Array.isArray(arr)) {
                    var map = {}
                    var count = 0
                    for (var i = 0; i < arr.length; i++) {
                        if (arr[i]) {
                            map[arr[i]] = true
                            count++
                        }
                    }
                    hiddenAppsMap = map
                    hiddenAppsCount = count
                    return
                }
            }
        } catch (e) {
            taskBackend.debugLog("appmenu", "Sem apps ocultos salvos.")
        }
        hiddenAppsMap = {}
        hiddenAppsCount = 0
    }

    function saveHiddenApps() {
        try {
            var arr = Object.keys(hiddenAppsMap).filter(function(k) { return hiddenAppsMap[k] === true })
            taskBackend.writeUserJsonFile("dock_hidden_apps.json", JSON.stringify(arr, null, 2))
            hiddenAppsCount = arr.length
        } catch (e) {
            taskBackend.debugLog("appmenu", "Falha ao salvar apps ocultos.")
        }
    }

    function isAppHidden(app) {
        var key = getAppKey(app)
        return !!hiddenAppsMap[key]
    }

    function isAppHiddenFields(name, cmd) {
        var c = String(cmd || "").trim().toLowerCase()
        var key = c.length > 0 ? c : String(name || "").trim().toLowerCase()
        return !!hiddenAppsMap[key]
    }

    function hideApp(app) {
        var key = getAppKey(app)
        if (!key) return
        var newMap = Object.assign({}, hiddenAppsMap)
        newMap[key] = true
        hiddenAppsMap = newMap
        saveHiddenApps()
        rebuildSuggestedApps()
        updateFilteredModel()
    }

    function unhideApp(app) {
        var key = getAppKey(app)
        if (!key) return
        var newMap = Object.assign({}, hiddenAppsMap)
        delete newMap[key]
        hiddenAppsMap = newMap
        saveHiddenApps()
        rebuildSuggestedApps()
        updateFilteredModel()
    }

    function restoreAllHiddenApps() {
        hiddenAppsMap = {}
        saveHiddenApps()
        rebuildSuggestedApps()
        updateFilteredModel()
    }

    function loadUserSize() {
        try {
            var raw = taskBackend.readUserJsonFile("appmenu_size.json")
            if (raw && raw.length > 0) {
                var obj = JSON.parse(raw)
                // layoutVersion 4: largura fixa estilo Tahoe; persiste apenas altura vertical e viewMode
                if (obj && obj.layoutVersion === 4 && obj.height > 0) {
                    userMenuHeight = Math.round(obj.height)
                }
                if (obj && (obj.viewMode === "grid" || obj.viewMode === "list")) {
                    viewMode = obj.viewMode
                }
            }
        } catch (e) {
            taskBackend.debugLog("appmenu", "Sem tamanho salvo; usando padrão Tahoe.")
        }
    }

    function saveUserSize() {
        try {
            var data = JSON.stringify({
                layoutVersion: 4,
                height: Math.round(userMenuHeight),
                viewMode: viewMode
            })
            taskBackend.writeUserJsonFile("appmenu_size.json", data)
        } catch (e) {
            taskBackend.debugLog("appmenu", "Falha ao salvar tamanho do menu.")
        }
    }

    function maxAllowedMenuHeight() {
        var sc = appMenuWin.screen || dock.screen
        var screenHeight = sc ? sc.height : 1080
        var bottomDockSafe = (dock.liveDockEdge === 0)
            ? Math.round(dock.effectiveBarThickness + (dock.liveDockMargin * dock.liveScaleFactor) + 18)
            : 20
        var topY = fixedPanelTopY > 0 ? fixedPanelTopY : Math.round((screenHeight - defaultMenuHeight) * 0.44)
        return Math.max(defaultMenuHeight, Math.round(screenHeight - bottomDockSafe - topY))
    }

    function resetToDefaultSize() {
        userMenuHeight = defaultMenuHeight
        saveUserSize()
        applyWindowBlur()
    }

    function finishVerticalResize() {
        isResizing = false
        saveUserSize()
        Qt.callLater(applyWindowBlur)
    }

    function setViewMode(mode) {
        if (mode !== "grid" && mode !== "list") return
        if (viewMode === mode) return
        viewMode = mode
        saveUserSize()
    }

    function applyWindowBlur() {
        if (appMenuWin.visible && menuOpen) {
            var rx = Math.round(panel.x)
            var ry = Math.round(panel.y)
            var rw = Math.round(panel.width)
            var rh = Math.round(panel.height)
            var rRad = Math.round(panel.radius)
            taskBackend.enableWindowBlur(appMenuWin, true, rx, ry, rw, rh, rRad)
        }
    }

    onVisibleChanged: {
        if (visible) {
            applyWindowBlur()
        } else {
            openGraceTimer.stop()
            focusDismissTimer.stop()
            appMenuBlurSettleTimer.stop()
            menuOpen = false
        }
    }
    onActiveChanged: {
        if (!active && visible && menuOpen && !isResizing && !openGraceTimer.running) {
            focusDismissTimer.restart()
        } else if (active) {
            focusDismissTimer.stop()
            if (menuOpen) {
                menuHeader.focusSearch()
            }
        }
    }
    onUserMenuWidthChanged: applyWindowBlur()
    onUserMenuHeightChanged: applyWindowBlur()

    function moveSelection(delta) {
        var total = filteredAppsModel.count
        if (total <= 0) {
            keyboardIndex = -1
            return
        }
        if (keyboardIndex < 0) {
            keyboardIndex = 0
        } else {
            keyboardIndex = Math.max(0, Math.min(total - 1, keyboardIndex + delta))
        }
        if (viewMode === "list") {
            tahoeAppsList.positionViewAtIndex(keyboardIndex, ListView.Contain)
        } else {
            macAppsGrid.positionViewAtIndex(keyboardIndex, GridView.Contain)
        }
    }

    function launchSelectedApp() {
        var total = filteredAppsModel.count
        if (total <= 0) return
        var idx = (keyboardIndex >= 0 && keyboardIndex < total) ? keyboardIndex : 0
        var item = filteredAppsModel.get(idx)
        if (item && item.cmd) {
            _suggestedDirty = true
            taskBackend.launchApp(item.cmd)
            appMenuWin.closeMenu()
        }
    }

    function cycleCategory(dir) {
        var ids = ["all"]
        for (var i = 0; i < tahoeCategories.length; ++i) {
            ids.push(tahoeCategories[i].id)
        }
        var cur = ids.indexOf(selectedCategory)
        if (cur < 0) cur = 0
        var next = (cur + dir + ids.length) % ids.length
        selectedCategory = ids[next]
        menuHeader.clearSearch()
        keyboardIndex = -1
    }

    Timer {
        id: appMenuBlurSettleTimer
        interval: 45
        repeat: false
        onTriggered: appMenuWin.applyWindowBlur()
    }

    Timer {
        id: openGraceTimer
        interval: 180
        repeat: false
    }

    Timer {
        id: focusDismissTimer
        interval: 60
        repeat: false
        onTriggered: {
            if (!appMenuWin.active && appMenuWin.visible && appMenuWin.menuOpen && !appMenuWin.isResizing) {
                appMenuWin.closeMenu()
            }
        }
    }

    function openMenu(anchor, xG, yG) {
        optionsMenuOpen = false
        anchorItem = anchor
        anchorGlobalX = xG
        anchorGlobalY = yG

        const wasAlreadyVisible = appMenuWin.visible
        const needLoadApps = (!allAppsList || allAppsList.length === 0)
        const needResetFilter = (searchText !== "" || selectedCategory !== "all" || filteredAppsModel.count === 0)

        _suppressFilterUpdate = true
        if (needLoadApps) {
            allAppsList = taskBackend.getAllInstalledApps()
        }
        rebuildPinnedCmdMap()
        if (_suggestedDirty || !suggestedApps || suggestedApps.length === 0) {
            rebuildSuggestedApps()
            _suggestedDirty = false
        }
        macAppsGrid.cancelSmoothScroll()
        tahoeAppsList.cancelSmoothScroll()
        tahoeAppsList.contentY = 0
        searchText = ""
        selectedCategory = "all"
        keyboardIndex = -1
        _suppressFilterUpdate = false

        if (needLoadApps || needResetFilter) {
            updateFilteredModel()
        }
        macAppsGrid.positionViewAtBeginning()
        repositionCenteredTahoe()

        menuOpen = true
        focusDismissTimer.stop()
        openGraceTimer.restart()
        if (!wasAlreadyVisible) {
            appMenuWin.show()
            applyWindowBlur()
            Qt.callLater(function() {
                if (!appMenuWin.visible || !appMenuWin.menuOpen) return
                appMenuWin.requestActivate()
                macAppsGrid.positionViewAtBeginning()
                applyWindowBlur()
                appMenuBlurSettleTimer.restart()
                if (appMenuWin.active) {
                    menuHeader.focusSearch()
                }
            })
        } else {
            appMenuWin.requestActivate()
            applyWindowBlur()
            appMenuBlurSettleTimer.restart()
            if (appMenuWin.active) {
                menuHeader.focusSearch()
            }
        }
    }

    function closeMenu() {
        if (!menuOpen && !appMenuWin.visible) {
            return
        }
        lastClosedAtMs = Date.now()
        menuOpen = false
        optionsMenuOpen = false
        keyboardIndex = -1
        openGraceTimer.stop()
        focusDismissTimer.stop()
        appMenuBlurSettleTimer.stop()
        menuOverlays.closeAppContextMenu()
        appMenuWin.visible = false
    }

    function scheduleReposition() {
        repositionTimer.restart()
    }

    // Posição fixa estilo macOS 26 Tahoe: sempre centralizada horizontalmente e com topo estável
    // calculado a partir da altura padrão (nunca muda de lugar ao expandir a borda inferior para baixo!).
    function repositionCenteredTahoe() {
        var sc = appMenuWin.screen || dock.screen
        var screenVirtualX = sc ? sc.virtualX : 0
        var screenVirtualY = sc ? sc.virtualY : 0
        var screenWidth = sc ? sc.width : 1920
        var screenHeight = sc ? sc.height : 1080

        var topBarSafe = (dock.liveTopBarEnabled ? (dock.liveTopBarHeight + 18) : 20)
        var bottomDockSafe = (dock.liveDockEdge === 0)
            ? Math.round(dock.effectiveBarThickness + (dock.liveDockMargin * dock.liveScaleFactor) + 18)
            : 20
        var topDockSafe = (dock.liveDockEdge === 1)
            ? Math.round(dock.effectiveBarThickness + (dock.liveDockMargin * dock.liveScaleFactor) + 22)
            : 0
        var minPanelY = Math.max(topBarSafe, topDockSafe)
        var maxPanelY = Math.max(minPanelY, screenHeight - defaultMenuHeight - bottomDockSafe)

        var idealPanelY = Math.round((screenHeight - defaultMenuHeight) * 0.44)
        var panelY = Math.max(minPanelY, Math.min(maxPanelY, idealPanelY))
        fixedPanelTopY = panelY

        var minH = Math.round(360 * dock.liveScaleFactor)
        var maxH = maxAllowedMenuHeight()
        if (userMenuHeight < minH || userMenuHeight > maxH) {
            userMenuHeight = Math.round(Math.max(minH, Math.min(maxH, userMenuHeight)))
        }

        var panelX = Math.round((screenWidth - userMenuWidth) * 0.5)
        if (fullScreenBackdrop) {
            // edge = 5: overlay em tela cheia com backdrop transparente clicável fora do painel.
            taskBackend.repositionLayerShellPopup(appMenuWin, 5, 0, 0)
            appMenuWin.x = Math.round(screenVirtualX)
            appMenuWin.y = Math.round(screenVirtualY)
        } else {
            var layerTopMargin = Math.max(0, Math.round(panelY - menuShadowPad))
            // edge = 4 (AnchorTop sem Left/Right): centralização horizontal nativa e topo 100% imóvel!
            taskBackend.repositionLayerShellPopup(appMenuWin, 4, 0, layerTopMargin)

            appMenuWin.x = Math.round(screenVirtualX + panelX - menuShadowPad)
            appMenuWin.y = Math.round(screenVirtualY + panelY - menuShadowPad)
        }
        if (appMenuWin.visible && appMenuWin.menuOpen) {
            applyWindowBlur()
        }
    }

    function repositionAboveIcon() {
        repositionCenteredTahoe()
    }

    Timer {
        id: repositionTimer
        interval: 16
        repeat: false
        onTriggered: appMenuWin.repositionCenteredTahoe()
    }

    Shortcut {
        sequences: [StandardKey.Cancel]
        onActivated: appMenuWin.closeMenu()
    }

    property bool optionsMenuOpen: false

    // As 7 categorias idênticas às do macOS 26 Tahoe em PT-BR (sem pílula "Todos": desmarcar mostra todos)
    readonly property var tahoeCategories: [
        { id: "office", label: qsTr("Produtividade e Finanças") },
        { id: "utility", label: qsTr("Utilitários") },
        { id: "multimedia", label: qsTr("Entretenimento") },
        { id: "graphics", label: qsTr("Criatividade") },
        { id: "games", label: qsTr("Jogos") },
        { id: "internet", label: qsTr("Redes Sociais") },
        { id: "other", label: qsTr("Outros") }
    ]

    function matchesSpecificCategory(catId, categories, name, cmd) {
        if (catId === "office") {
            return categories.includes("office") || categories.includes("finance")
                || categories.includes("document") || categories.includes("texteditor")
                || categories.includes("spreadsheet") || categories.includes("calendar")
        }
        if (catId === "utility") {
            return categories.includes("utility") || categories.includes("system")
                || categories.includes("archiving") || categories.includes("filemanager")
                || categories.includes("terminal") || categories.includes("settings")
                || categories.includes("development") || categories.includes("ide")
        }
        if (catId === "multimedia") {
            return categories.includes("audio") || categories.includes("video")
                || categories.includes("audiovideo") || categories.includes("music")
                || categories.includes("player") || categories.includes("media")
        }
        if (catId === "graphics") {
            return categories.includes("graphics") || categories.includes("design")
                || categories.includes("photography") || categories.includes("2dgraphics")
                || categories.includes("rastergraphics") || categories.includes("3dgraphics")
        }
        if (catId === "games") {
            return categories.includes("game") || categories.includes("emulator")
                || name.includes("steam") || name.includes("lutris") || name.includes("heroic")
                || cmd.includes("steam") || cmd.includes("lutris") || cmd.includes("heroic")
        }
        if (catId === "internet") {
            return categories.includes("network") || categories.includes("web")
                || categories.includes("chat") || categories.includes("social")
                || categories.includes("browser") || categories.includes("email")
                || categories.includes("instantmessaging")
        }
        return false
    }

    function appMatchesFilter(app) {
        if (!app) return false
        const name = String(app.name || "").toLowerCase()
        const comment = String(app.comment || "").toLowerCase()
        const cmd = String(app.cmd || "").toLowerCase()
        const categories = String(app.categories || "").toLowerCase()
        const query = searchText.trim().toLowerCase()
        const hidden = isAppHidden(app)

        if (selectedCategory === "hidden") {
            if (!hidden) return false
            if (query.length > 0) {
                return name.includes(query) || comment.includes(query)
            }
            return true
        }

        if (hidden) return false

        if (query.length > 0) {
            return name.includes(query) || comment.includes(query)
        }

        if (selectedCategory === "all") return true
        if (selectedCategory === "other") {
            return !matchesSpecificCategory("office", categories, name, cmd)
                && !matchesSpecificCategory("utility", categories, name, cmd)
                && !matchesSpecificCategory("multimedia", categories, name, cmd)
                && !matchesSpecificCategory("graphics", categories, name, cmd)
                && !matchesSpecificCategory("games", categories, name, cmd)
                && !matchesSpecificCategory("internet", categories, name, cmd)
        }
        return matchesSpecificCategory(selectedCategory, categories, name, cmd)
    }

    ListModel {
        id: filteredAppsModel
    }

    function updateFilteredModel() {
        filteredAppsModel.clear()
        for (var i = 0; i < allAppsList.length; ++i) {
            var app = allAppsList[i]
            if (appMatchesFilter(app)) {
                filteredAppsModel.append({
                    name: app.name || "",
                    icon: app.icon || "application-x-executable",
                    cmd: app.cmd || "",
                    comment: app.comment || "",
                    categories: app.categories || ""
                })
            }
        }
        keyboardIndex = (searchText.trim().length > 0 && filteredAppsModel.count > 0) ? 0 : -1
    }

    Timer {
        id: filterDebounceTimer
        interval: 50
        repeat: false
        onTriggered: appMenuWin.updateFilteredModel()
    }

    onSearchTextChanged: { if (!_suppressFilterUpdate) filterDebounceTimer.restart() }
    onSelectedCategoryChanged: { if (!_suppressFilterUpdate) updateFilteredModel() }
    onAllAppsListChanged: { if (!_suppressFilterUpdate) updateFilteredModel() }

    readonly property bool showSuggestedHeaderRow: searchText.trim().length === 0
                                                   && selectedCategory === "all"
                                                   && suggestedApps.length > 0

    Item {
        id: menuRoot
        anchors.fill: parent

        // Backdrop transparente clicável (Hyprland): fecha o menu ao clicar fora do painel.
        MouseArea {
            anchors.fill: parent
            z: 0
            visible: appMenuWin.fullScreenBackdrop
            enabled: appMenuWin.fullScreenBackdrop && appMenuWin.menuOpen
            acceptedButtons: Qt.AllButtons
            onPressed: {
                if (!openGraceTimer.running) {
                    appMenuWin.closeMenu()
                }
            }
        }

        // Painel Principal Liquid Glass — proporção, borda e estética idênticas ao macOS 26 Tahoe
        Rectangle {
            id: panel
            x: appMenuWin.fullScreenBackdrop
               ? Math.round((menuRoot.width - appMenuWin.userMenuWidth) * 0.5)
               : appMenuWin.menuShadowPad
            y: appMenuWin.fullScreenBackdrop
               ? appMenuWin.fixedPanelTopY
               : appMenuWin.menuShadowPad
            width: appMenuWin.userMenuWidth
            height: appMenuWin.userMenuHeight
            radius: Math.round(24 * dock.liveScaleFactor)
            color: appMenuWin.menuPanelBg
            border.color: appMenuWin.menuBorder
            border.width: 1
            clip: true
            z: 1

            // Absorve cliques em áreas vazias dentro do painel para não fechá-lo pelo backdrop.
            MouseArea {
                anchors.fill: parent
                z: -1
                visible: appMenuWin.fullScreenBackdrop
                enabled: appMenuWin.fullScreenBackdrop
                acceptedButtons: Qt.AllButtons
                onPressed: (mouse) => { mouse.accepted = true }
            }

            // Brilho especular sutil no topo do vidro
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 1
                height: Math.round(parent.height * 0.16)
                radius: Math.max(0, panel.radius - 1)
                visible: !appMenuWin.isLightTheme
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.065) }
                    GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                }
            }

            // Sombra interna suave na base
            Rectangle {
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 1
                height: Math.round(parent.height * 0.12)
                radius: Math.max(0, panel.radius - 1)
                visible: !appMenuWin.isLightTheme
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.0) }
                    GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.14) }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                DockAppMenuHeader {
                    id: menuHeader
                    appMenuWin: appMenuWin
                    dock: appMenuWin.dock
                    Layout.fillWidth: true
                }

                // 3. GRADE 7 COLUNAS (COM 1ª FILA DE 7 SUGERIDOS + DIVISÓRIA DENTRO DO SCROLL) OU LISTA
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    DockAppMenuGridView {
                        id: macAppsGrid
                        anchors.fill: parent
                        appMenuWin: appMenuWin
                        dock: appMenuWin.dock
                        filteredModel: filteredAppsModel
                        panelItem: panel
                    }

                    DockAppMenuListView {
                        id: tahoeAppsList
                        anchors.fill: parent
                        appMenuWin: appMenuWin
                        dock: appMenuWin.dock
                        filteredModel: filteredAppsModel
                        panelItem: panel
                    }

                    Label {
                        anchors.centerIn: parent
                        text: appMenuWin.selectedCategory === "hidden"
                              ? qsTr("Nenhum aplicativo oculto")
                              : qsTr("Nenhum aplicativo encontrado")
                        color: appMenuWin.menuTextSecondary
                        font.pixelSize: 13.5 * dock.liveScaleFactor
                        visible: filteredAppsModel.count === 0
                    }
                }
            }


            DockAppMenuOverlays {
                id: menuOverlays
                z: 249
                appMenuWin: appMenuWin
                dock: appMenuWin.dock
                panelItem: panel
            }

            // Pega exclusivamente na borda inferior (estilo macOS Tahoe):
            // largura fixa e posição central/topo 100% imóveis — só expande ou retrai suavemente para baixo!
            MouseArea {
                height: Math.round(12 * dock.liveScaleFactor)
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: Math.round(24 * dock.liveScaleFactor)
                anchors.rightMargin: Math.round(24 * dock.liveScaleFactor)
                cursorShape: Qt.SizeVerCursor
                z: 102
                property real grabOffsetY: 0
                onPressed: (mouse) => {
                    var pt = mapToItem(panel, mouse.x, mouse.y)
                    grabOffsetY = panel.height - pt.y
                    appMenuWin.isResizing = true
                }
                onPositionChanged: (mouse) => {
                    if (!pressed) return
                    var pt = mapToItem(panel, mouse.x, mouse.y)
                    var minH = Math.round(360 * dock.liveScaleFactor)
                    var maxH = appMenuWin.maxAllowedMenuHeight()
                    var nextH = Math.round(Math.max(minH, Math.min(maxH, pt.y + grabOffsetY)))
                    if (nextH !== appMenuWin.userMenuHeight) {
                        appMenuWin.userMenuHeight = nextH
                    }
                }
                onReleased: appMenuWin.finishVerticalResize()
                onDoubleClicked: appMenuWin.resetToDefaultSize()
            }
        }
    }
}
