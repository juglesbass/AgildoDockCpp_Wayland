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

    function rebuildPinnedCmdMap() {
        var map = {}
        if (dock && dock.appModel) {
            for (var i = 0; i < dock.appModel.count; ++i) {
                var it = dock.appModel.get(i)
                if (it && it.cmd) {
                    var k = String(it.cmd).trim().toLowerCase()
                    map[k] = true
                    var base = k.split(/\s+/)[0].split("/").pop()
                    if (base) map[base] = true
                }
            }
        }
        pinnedCmdMap = map
    }

    function isCmdPinnedFast(cmd) {
        if (!cmd) return false
        var k = String(cmd).trim().toLowerCase()
        if (pinnedCmdMap[k]) return true
        var base = k.split(/\s+/)[0].split("/").pop()
        return base ? !!pinnedCmdMap[base] : false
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
        for (var s = 0; s < scored.length && out.length < 8; ++s) {
            var sk = getAppKey(scored[s])
            if (!seen[sk]) {
                seen[sk] = true
                out.push(scored[s])
            }
        }

        // Completa até 8 com apps fixados na dock (ex.: Dolphin, navegadores, terminal, ajustes)
        if (out.length < 8 && dock && dock.appModel) {
            for (var p = 0; p < dock.appModel.count && out.length < 8; ++p) {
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

        // Fallback final caso ainda falte completar 8
        for (var j = 0; j < allAppsList.length && out.length < 8; ++j) {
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

        suggestedApps = out.slice(0, 8)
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

    // Proporção exata da janela "Aplicativos" do macOS 26 Tahoe (7 colunas compactas)
    readonly property real defaultMenuWidth: Math.round(850 * dock.liveScaleFactor)
    readonly property real defaultMenuHeight: Math.round(525 * dock.liveScaleFactor)

    property real userMenuWidth: defaultMenuWidth
    property real userMenuHeight: defaultMenuHeight
    property int lastCenteredTopMargin: 0
    property bool isResizing: false

    readonly property real menuShadowPad: 24 * dock.liveScaleFactor

    title: "AgildoDock App Menu"
    objectName: "agildodock-appmenu"
    width: Math.round(userMenuWidth + (menuShadowPad * 2))
    height: Math.round(userMenuHeight + (menuShadowPad * 2))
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
            if (appMenuWin.visible || appMenuWin.menuOpen) {
                appMenuWin.allAppsList = taskBackend.getAllInstalledApps()
            } else {
                appMenuWin.allAppsList = []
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
                // layoutVersion 3: restaura dimensões salvas válidas (e descarta tamanhos corrompidos anteriores)
                if (obj && obj.layoutVersion === 3 && obj.width > 0 && obj.height > 0) {
                    userMenuWidth = Math.round(obj.width)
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
                layoutVersion: 3,
                width: Math.round(userMenuWidth),
                height: Math.round(userMenuHeight),
                viewMode: viewMode
            })
            taskBackend.writeUserJsonFile("appmenu_size.json", data)
        } catch (e) {
            taskBackend.debugLog("appmenu", "Falha ao salvar tamanho do menu.")
        }
    }

    function resetToDefaultSize() {
        userMenuWidth = defaultMenuWidth
        userMenuHeight = defaultMenuHeight
        saveUserSize()
        repositionCenteredTahoe()
        applyWindowBlur()
    }

    // Trava o canto superior esquerdo durante o arrasto de redimensionamento no Wayland:
    // como a janela já está ancorada em AnchorTop|AnchorLeft, o canto superior-esquerdo
    // permanece 100% imóvel durante todo o arrasto (rastreamento 1:1 sem oscilação).
    function beginAnchorTopLeftForResize() {
        isResizing = true
    }

    function finishResizeAndRecenter() {
        isResizing = false
        saveUserSize()
        repositionCenteredTahoe()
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
        if (visible) applyWindowBlur()
    }
    onActiveChanged: {
        if (!active && menuOpen && !isResizing) {
            closeMenu()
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
        searchInput.text = ""
        keyboardIndex = -1
    }

    Timer {
        id: appMenuBlurSettleTimer
        interval: 45
        repeat: false
        onTriggered: appMenuWin.applyWindowBlur()
    }

    function openMenu(anchor, xG, yG) {
        closeAnimTimer.stop()
        menuOpen = true
        optionsMenuOpen = false
        anchorItem = anchor
        anchorGlobalX = xG
        anchorGlobalY = yG
        loadHiddenApps()
        if (!allAppsList || allAppsList.length === 0) {
            allAppsList = taskBackend.getAllInstalledApps()
        }
        rebuildPinnedCmdMap()
        rebuildSuggestedApps()
        macAppsGrid.cancelSmoothScroll()
        tahoeAppsList.contentY = 0
        searchText = ""
        selectedCategory = "all"
        keyboardIndex = -1
        if (filteredAppsModel.count === 0 && allAppsList && allAppsList.length > 0) {
            updateFilteredModel()
        }
        macAppsGrid.positionViewAtBeginning()
        repositionCenteredTahoe()
        appMenuWin.show()
        appMenuWin.requestActivate()
        applyWindowBlur()
        appMenuBlurSettleTimer.restart()
        Qt.callLater(function() {
            macAppsGrid.positionViewAtBeginning()
            applyWindowBlur()
            searchInput.forceActiveFocus()
        })
    }

    function closeMenu() {
        menuOpen = false
        optionsMenuOpen = false
        keyboardIndex = -1
        appMenuBlurSettleTimer.stop()
        if (appContextMenu.opened) {
            appContextMenu.close()
        }
        taskBackend.enableWindowBlur(appMenuWin, false)
        closeAnimTimer.restart()
    }

    Timer {
        id: closeAnimTimer
        interval: 200
        repeat: false
        onTriggered: {
            appMenuWin.visible = false
            taskBackend.enableWindowBlur(appMenuWin, false)
            // Libera os delegates e texturas de ícones enquanto o lançador estiver fechado.
            filteredAppsModel.clear()
            appMenuWin.suggestedApps = []
            if (typeof taskBackend !== "undefined" && taskBackend) {
                taskBackend.trimMemory()
            }
        }
    }

    function scheduleReposition() {
        repositionTimer.restart()
    }

    // Posição exata do macOS 26 Tahoe: centralizado horizontalmente e no centro da tela (~48%).
    function repositionCenteredTahoe() {
        var sc = appMenuWin.screen || dock.screen
        var screenVirtualX = sc ? sc.virtualX : 0
        var screenVirtualY = sc ? sc.virtualY : 0
        var screenWidth = sc ? sc.width : 1920
        var screenHeight = sc ? sc.height : 1080

        var topBarSafe = (dock.liveTopBarEnabled ? (dock.liveTopBarHeight + 18) : 20)
        var bottomDockSafe = (dock.liveDockEdge === 0)
            ? Math.round(dock.effectiveBarThickness + (dock.liveDockMargin * dock.liveScaleFactor) + 22)
            : 24
        var topDockSafe = (dock.liveDockEdge === 1)
            ? Math.round(dock.effectiveBarThickness + (dock.liveDockMargin * dock.liveScaleFactor) + 22)
            : 0
        var minPanelY = Math.max(topBarSafe, topDockSafe)
        var maxPanelY = Math.max(minPanelY, screenHeight - userMenuHeight - bottomDockSafe)

        var idealPanelY = Math.round((screenHeight - userMenuHeight) * 0.47)
        var panelY = Math.max(minPanelY, Math.min(maxPanelY, idealPanelY))
        var panelX = Math.round((screenWidth - userMenuWidth) * 0.5)

        var layerLeftMargin = Math.max(0, Math.round(panelX - menuShadowPad))
        var layerTopMargin = Math.max(0, Math.round(panelY - menuShadowPad))
        lastCenteredTopMargin = layerTopMargin
        // AnchorTop | AnchorLeft na posição exata centralizada: garante centralização precisa
        // e canto superior-esquerdo estável para redimensionamento 1:1 sem oscilação no Wayland.
        taskBackend.repositionLayerShellPopup(appMenuWin, 1, layerLeftMargin, layerTopMargin)

        appMenuWin.x = Math.round(screenVirtualX + panelX - menuShadowPad)
        appMenuWin.y = Math.round(screenVirtualY + panelY - menuShadowPad)
        applyWindowBlur()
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

    onSearchTextChanged: filterDebounceTimer.restart()
    onSelectedCategoryChanged: updateFilteredModel()
    onAllAppsListChanged: updateFilteredModel()

    readonly property bool showSuggestedHeaderRow: searchText.trim().length === 0
                                                   && selectedCategory === "all"
                                                   && suggestedApps.length > 0

    Item {
        id: menuRoot
        anchors.fill: parent

        // Painel Principal Liquid Glass — proporção, borda e estética idênticas ao macOS 26 Tahoe
        Rectangle {
            id: panel
            x: appMenuWin.menuShadowPad
            y: appMenuWin.menuShadowPad
            width: appMenuWin.userMenuWidth
            height: appMenuWin.userMenuHeight
            radius: Math.round(24 * dock.liveScaleFactor)
            color: appMenuWin.menuPanelBg
            border.color: appMenuWin.menuBorder
            border.width: 1
            clip: true
            z: 1

            scale: appMenuWin.menuOpen ? 1.0 : 0.94
            opacity: appMenuWin.menuOpen ? 1.0 : 0.0
            transformOrigin: Item.Center

            transform: Translate {
                y: appMenuWin.menuOpen ? 0 : Math.round(8 * dock.liveScaleFactor)
                Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            }

            Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }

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

                // 1. CABEÇALHO INLINE MACOS TAHOE: [A] Aplicativos (busca direta!) ........ (•••)
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.round(46 * dock.liveScaleFactor)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Math.round(16 * dock.liveScaleFactor)
                        anchors.rightMargin: Math.round(14 * dock.liveScaleFactor)
                        spacing: Math.round(9 * dock.liveScaleFactor)

                        // Glifo "A" do Aplicativos do macOS Tahoe
                        Image {
                            readonly property int glyphSrcPx: Math.max(16, Math.round(20 * dock.liveScaleFactor * Screen.devicePixelRatio))
                            source: "qrc:/icons/tahoe-apps-glyph.svg"
                            sourceSize: Qt.size(glyphSrcPx, glyphSrcPx)
                            Layout.preferredWidth: Math.round(19 * dock.liveScaleFactor)
                            Layout.preferredHeight: Math.round(19 * dock.liveScaleFactor)
                            smooth: true
                            opacity: appMenuWin.isLightTheme ? 0.80 : 0.94
                            // Em tema claro usa o ícone padrão com tinta escura; em tema escuro usa o SVG branco nítido
                            visible: !appMenuWin.isLightTheme
                        }
                        Kirigami.Icon {
                            source: "applications-all"
                            implicitWidth: Math.round(19 * dock.liveScaleFactor)
                            implicitHeight: implicitWidth
                            isMask: true
                            color: appMenuWin.menuTextPrimary
                            visible: appMenuWin.isLightTheme
                        }

                        // Campo de busca inline sem caixa (mostra "Aplicativos" quando vazio, digita direto!)
                        TextInput {
                            id: searchInput
                            Layout.fillWidth: true
                            text: appMenuWin.searchText
                            onTextChanged: appMenuWin.searchText = text
                            color: appMenuWin.menuTextPrimary
                            font.pixelSize: Math.round(17 * dock.liveScaleFactor)
                            font.weight: Font.Medium
                            selectByMouse: true
                            clip: true

                            Keys.onReturnPressed: (event) => { appMenuWin.launchSelectedApp(); event.accepted = true }
                            Keys.onEnterPressed: (event) => { appMenuWin.launchSelectedApp(); event.accepted = true }
                            Keys.onDownPressed: (event) => {
                                appMenuWin.moveSelection(appMenuWin.viewMode === "list" ? 1 : macAppsGrid.dynamicCols)
                                event.accepted = true
                            }
                            Keys.onUpPressed: (event) => {
                                appMenuWin.moveSelection(appMenuWin.viewMode === "list" ? -1 : -macAppsGrid.dynamicCols)
                                event.accepted = true
                            }
                            Keys.onRightPressed: (event) => {
                                if (appMenuWin.viewMode === "grid" && (cursorPosition === text.length || appMenuWin.keyboardIndex >= 0)) {
                                    appMenuWin.moveSelection(1)
                                    event.accepted = true
                                }
                            }
                            Keys.onLeftPressed: (event) => {
                                if (appMenuWin.viewMode === "grid" && (cursorPosition === 0 || appMenuWin.keyboardIndex >= 0)) {
                                    appMenuWin.moveSelection(-1)
                                    event.accepted = true
                                }
                            }
                            Keys.onTabPressed: (event) => { appMenuWin.cycleCategory(1); event.accepted = true }
                            Keys.onBacktabPressed: (event) => { appMenuWin.cycleCategory(-1); event.accepted = true }
                            Keys.onEscapePressed: (event) => {
                                if (appMenuWin.optionsMenuOpen) {
                                    appMenuWin.optionsMenuOpen = false
                                } else if (text.length > 0) {
                                    text = ""
                                } else if (appMenuWin.selectedCategory !== "all") {
                                    appMenuWin.selectedCategory = "all"
                                } else {
                                    appMenuWin.closeMenu()
                                }
                                event.accepted = true
                            }

                            Text {
                                text: qsTr("Aplicativos")
                                color: appMenuWin.menuTextPrimary
                                opacity: 0.94
                                font: searchInput.font
                                visible: searchInput.text.length === 0
                            }
                        }

                        // Botão limpar busca (só aparece enquanto há texto digitado)
                        Rectangle {
                            visible: searchInput.text.length > 0
                            implicitWidth: Math.round(19 * dock.liveScaleFactor)
                            implicitHeight: implicitWidth
                            radius: implicitWidth / 2
                            color: clearMa.containsMouse ? appMenuWin.menuPillHover : appMenuWin.menuPillBg

                            Kirigami.Icon {
                                anchors.centerIn: parent
                                source: "edit-clear"
                                implicitWidth: Math.round(11 * dock.liveScaleFactor)
                                implicitHeight: implicitWidth
                                isMask: true
                                color: appMenuWin.menuTextSecondary
                            }

                            MouseArea {
                                id: clearMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: searchInput.text = ""
                            }
                        }

                        // Botão circular "•••" idêntico ao canto superior direito do macOS Tahoe
                        Rectangle {
                            id: optionsCircleBtn
                            implicitWidth: Math.round(22 * dock.liveScaleFactor)
                            implicitHeight: implicitWidth
                            radius: implicitWidth / 2
                            color: (appMenuWin.optionsMenuOpen || optMa.containsMouse)
                                   ? appMenuWin.menuPillHover
                                   : "transparent"
                            border.color: appMenuWin.isLightTheme
                                          ? Qt.rgba(0, 0, 0, 0.45)
                                          : Qt.rgba(1, 1, 1, 0.78)
                            border.width: Math.max(1.2, 1.4 * dock.liveScaleFactor)

                            Row {
                                anchors.centerIn: parent
                                spacing: Math.max(2, Math.round(2.4 * dock.liveScaleFactor))

                                Repeater {
                                    model: 3
                                    delegate: Rectangle {
                                        width: Math.max(2, Math.round(2.4 * dock.liveScaleFactor))
                                        height: width
                                        radius: width / 2
                                        color: appMenuWin.menuTextPrimary
                                        opacity: 0.90
                                    }
                                }
                            }

                            MouseArea {
                                id: optMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: appMenuWin.optionsMenuOpen = !appMenuWin.optionsMenuOpen
                            }
                        }
                    }
                }

                // Divisória fina horizontal abaixo do cabeçalho (edge-to-edge como no Tahoe)
                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: appMenuWin.menuDivider
                }

                // 2. BARRA COMPACTA DAS 7 CATEGORIAS DO MACOS TAHOE
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.round(38 * dock.liveScaleFactor)

                    Flickable {
                        id: categoriesFlick
                        anchors.fill: parent
                        anchors.leftMargin: Math.round(14 * dock.liveScaleFactor)
                        anchors.rightMargin: Math.round(14 * dock.liveScaleFactor)
                        contentWidth: catRow.implicitWidth
                        contentHeight: height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: function(evento) {
                                if (categoriesFlick.contentWidth <= categoriesFlick.width) return
                                var delta = evento.pixelDelta.x !== 0 ? evento.pixelDelta.x
                                          : (evento.pixelDelta.y !== 0 ? evento.pixelDelta.y
                                          : (evento.angleDelta.x !== 0 ? (evento.angleDelta.x / 120) * 70
                                          : (evento.angleDelta.y / 120) * 70))
                                if (delta === 0) return
                                var maxX = Math.max(0, categoriesFlick.contentWidth - categoriesFlick.width)
                                categoriesFlick.contentX = Math.max(0, Math.min(maxX, categoriesFlick.contentX - delta))
                                evento.accepted = true
                            }
                        }

                        Row {
                            id: catRow
                            anchors.verticalCenter: parent.verticalCenter
                            x: Math.max(0, (categoriesFlick.width - implicitWidth) * 0.5)
                            spacing: Math.round(7 * dock.liveScaleFactor)

                            Repeater {
                                model: appMenuWin.tahoeCategories

                                delegate: Rectangle {
                                    id: catPill
                                    required property var modelData
                                    readonly property bool active: appMenuWin.selectedCategory === modelData.id

                                    implicitWidth: catLbl.implicitWidth + Math.round(20 * dock.liveScaleFactor)
                                    height: Math.round(23 * dock.liveScaleFactor)
                                    radius: height / 2
                                    color: active
                                           ? appMenuWin.menuPillActiveBg
                                           : (catMa.containsMouse ? appMenuWin.menuPillHover : appMenuWin.menuPillBg)
                                    border.color: active ? "transparent" : Qt.rgba(1, 1, 1, appMenuWin.isLightTheme ? 0.0 : 0.08)
                                    border.width: 1
                                    Behavior on color { ColorAnimation { duration: 110 } }

                                    Text {
                                        id: catLbl
                                        anchors.centerIn: parent
                                        text: catPill.modelData.label
                                        color: catPill.active ? appMenuWin.menuPillActiveText : appMenuWin.menuTextPrimary
                                        font.pixelSize: Math.round(11 * dock.liveScaleFactor)
                                        font.weight: catPill.active ? Font.DemiBold : Font.Medium
                                    }

                                    MouseArea {
                                        id: catMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            // Clicar na categoria ativa desmarca e volta a mostrar todos (igual ao Tahoe)
                                            appMenuWin.selectedCategory = catPill.active ? "all" : catPill.modelData.id
                                            searchInput.text = ""
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Banner discreto somente quando o utilizador abre "Aplicativos Ocultos" pelo menu •••
                Rectangle {
                    visible: appMenuWin.selectedCategory === "hidden"
                    Layout.fillWidth: true
                    Layout.leftMargin: Math.round(14 * dock.liveScaleFactor)
                    Layout.rightMargin: Math.round(14 * dock.liveScaleFactor)
                    Layout.bottomMargin: Math.round(6 * dock.liveScaleFactor)
                    implicitHeight: Math.round(30 * dock.liveScaleFactor)
                    radius: Math.round(10 * dock.liveScaleFactor)
                    color: appMenuWin.menuPillBg

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10 * dock.liveScaleFactor
                        anchors.rightMargin: 8 * dock.liveScaleFactor
                        spacing: 8

                        Text {
                            text: qsTr("Aplicativos ocultos (%1)").arg(appMenuWin.hiddenAppsCount)
                            color: appMenuWin.menuTextPrimary
                            font.pixelSize: 11.5 * dock.liveScaleFactor
                            font.weight: Font.Medium
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            visible: appMenuWin.hiddenAppsCount > 0
                            implicitWidth: restoreAllLbl.implicitWidth + 14
                            implicitHeight: Math.round(20 * dock.liveScaleFactor)
                            radius: implicitHeight / 2
                            color: restoreAllMa.containsMouse ? Qt.rgba(0.2, 0.75, 0.4, 0.35) : Qt.rgba(1, 1, 1, 0.12)

                            Text {
                                id: restoreAllLbl
                                anchors.centerIn: parent
                                text: qsTr("Restaurar Todos")
                                color: "#66FF88"
                                font.pixelSize: 10.5 * dock.liveScaleFactor
                                font.bold: true
                            }
                            MouseArea {
                                id: restoreAllMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: appMenuWin.restoreAllHiddenApps()
                            }
                        }

                        Rectangle {
                            implicitWidth: backAllLbl.implicitWidth + 14
                            implicitHeight: Math.round(20 * dock.liveScaleFactor)
                            radius: implicitHeight / 2
                            color: backAllMa.containsMouse ? appMenuWin.menuPillHover : Qt.rgba(1, 1, 1, 0.12)

                            Text {
                                id: backAllLbl
                                anchors.centerIn: parent
                                text: qsTr("Voltar")
                                color: appMenuWin.menuTextPrimary
                                font.pixelSize: 10.5 * dock.liveScaleFactor
                                font.weight: Font.DemiBold
                            }
                            MouseArea {
                                id: backAllMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: appMenuWin.selectedCategory = "all"
                            }
                        }
                    }
                }

                // 3. GRADE 7 COLUNAS (COM 1ª FILA DE 7 SUGERIDOS + DIVISÓRIA DENTRO DO SCROLL) OU LISTA
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    GridView {
                        id: macAppsGrid
                        anchors.fill: parent
                        anchors.leftMargin: Math.round(12 * dock.liveScaleFactor)
                        anchors.rightMargin: Math.round(14 * dock.liveScaleFactor)
                        anchors.bottomMargin: Math.round(4 * dock.liveScaleFactor)
                        visible: appMenuWin.viewMode === "grid"

                        // 7 colunas no tamanho padrão Tahoe (ajusta automaticamente se o utilizador redimensionar)
                        readonly property int iconPx: Math.round(54 * dock.liveScaleFactor)
                        readonly property int dynamicCols: Math.max(4, Math.min(8, Math.round(width / (108 * dock.liveScaleFactor))))
                        cellWidth: Math.floor(width / dynamicCols)
                        cellHeight: iconPx + Math.round(32 * dock.liveScaleFactor)
                        model: filteredAppsModel

                        // 1ª fila de 7 sugeridos + divisória fina dentro da rolagem (idêntico à foto do macOS Tahoe!)
                        header: Item {
                            width: macAppsGrid.width
                            height: appMenuWin.showSuggestedHeaderRow
                                    ? (macAppsGrid.cellHeight + Math.round(10 * dock.liveScaleFactor))
                                    : 0
                            visible: appMenuWin.showSuggestedHeaderRow

                            Row {
                                id: suggestedTopRow
                                width: macAppsGrid.cellWidth * macAppsGrid.dynamicCols
                                height: macAppsGrid.cellHeight

                                Repeater {
                                    model: appMenuWin.suggestedApps.slice(0, macAppsGrid.dynamicCols)

                                    delegate: Item {
                                        id: sugDelegate
                                        required property var modelData
                                        width: macAppsGrid.cellWidth
                                        height: macAppsGrid.cellHeight

                                        Rectangle {
                                            anchors.fill: parent
                                            anchors.margins: 3
                                            radius: Math.round(13 * dock.liveScaleFactor)
                                            color: sugMa.containsMouse ? appMenuWin.menuPillBg : "transparent"
                                            Behavior on color { ColorAnimation { duration: 110 } }
                                        }

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.topMargin: Math.round(4 * dock.liveScaleFactor)
                                            anchors.bottomMargin: Math.round(4 * dock.liveScaleFactor)
                                            anchors.leftMargin: Math.round(4 * dock.liveScaleFactor)
                                            anchors.rightMargin: Math.round(4 * dock.liveScaleFactor)
                                            spacing: Math.round(4 * dock.liveScaleFactor)

                                            Kirigami.Icon {
                                                source: sugDelegate.modelData.icon || "application-x-executable"
                                                Layout.alignment: Qt.AlignHCenter
                                                implicitWidth: macAppsGrid.iconPx
                                                implicitHeight: macAppsGrid.iconPx
                                                roundToIconSize: false
                                                smooth: true
                                                scale: sugMa.containsMouse ? 1.06 : 1.0
                                                Behavior on scale {
                                                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                                                }
                                            }

                                            Text {
                                                text: String(sugDelegate.modelData.name || "")
                                                color: appMenuWin.menuTextPrimary
                                                font.pixelSize: Math.round(11 * dock.liveScaleFactor)
                                                font.weight: Font.Medium
                                                horizontalAlignment: Text.AlignHCenter
                                                elide: Text.ElideRight
                                                maximumLineCount: 1
                                                Layout.fillWidth: true
                                            }
                                        }

                                        MouseArea {
                                            id: sugMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: (mouse) => {
                                                if (mouse.button === Qt.RightButton) {
                                                    var gp = mapToItem(panel, mouse.x, mouse.y)
                                                    appContextMenu.openAt(gp.x, gp.y, {
                                                        name: sugDelegate.modelData.name,
                                                        icon: sugDelegate.modelData.icon,
                                                        cmd: sugDelegate.modelData.cmd,
                                                        comment: sugDelegate.modelData.comment || "",
                                                        isHidden: false
                                                    })
                                                } else {
                                                    taskBackend.launchApp(String(sugDelegate.modelData.cmd || ""))
                                                    appMenuWin.closeMenu()
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Linha divisória horizontal sutil logo abaixo dos 7 sugeridos (igual ao Tahoe)
                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: Math.round(6 * dock.liveScaleFactor)
                                anchors.rightMargin: Math.round(6 * dock.liveScaleFactor)
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: Math.round(4 * dock.liveScaleFactor)
                                height: 1
                                color: appMenuWin.menuDivider
                            }
                        }

                        // Física de rolagem inercial estilo trackpad macOS (60fps VSync, 0% CPU parada)
                        cacheBuffer: Math.round(cellHeight * 5)
                        reuseItems: true
                        flickDeceleration: 1500
                        maximumFlickVelocity: 16000
                        boundsBehavior: Flickable.DragAndOvershootBounds
                        boundsMovement: Flickable.FollowBoundsBehavior
                        highlightMoveDuration: 0
                        pixelAligned: false

                        property real scrollVelocity: 0
                        property double lastWheelTimeMs: 0
                        property real wheelBoost: 1.0
                        property bool wheelScrolling: false
                        readonly property bool isScrolling: moving || flicking || Math.abs(scrollVelocity) > 6 || wheelScrolling

                        Timer {
                            id: wheelScrollCooldown
                            interval: 120
                            repeat: false
                            onTriggered: macAppsGrid.wheelScrolling = false
                        }

                        FrameAnimation {
                            id: macInertialScrollClock
                            running: appMenuWin.visible && macAppsGrid.visible && Math.abs(macAppsGrid.scrollVelocity) > 6
                            onTriggered: {
                                var dt = Math.min(0.05, Math.max(0.001, frameTime))
                                var minY = macAppsGrid.originY
                                var lim = macAppsGrid.maxContentY()
                                if (lim <= minY) {
                                    macAppsGrid.scrollVelocity = 0
                                    return
                                }
                                var nextY = macAppsGrid.contentY + macAppsGrid.scrollVelocity * dt
                                if (nextY <= minY) {
                                    macAppsGrid.contentY = minY
                                    macAppsGrid.scrollVelocity = 0
                                    return
                                }
                                if (nextY >= lim) {
                                    macAppsGrid.contentY = lim
                                    macAppsGrid.scrollVelocity = 0
                                    return
                                }
                                macAppsGrid.contentY = nextY
                                macAppsGrid.scrollVelocity *= Math.exp(-5.4 * dt)
                                if (Math.abs(macAppsGrid.scrollVelocity) <= 6) {
                                    macAppsGrid.scrollVelocity = 0
                                }
                            }
                        }

                        function maxContentY() {
                            return Math.max(originY, originY + contentHeight - height)
                        }

                        function cancelSmoothScroll() {
                            scrollVelocity = 0
                            wheelBoost = 1.0
                            wheelScrolling = false
                        }

                        function applyTouchMomentum(stepPx, isDiscreteWheel) {
                            var minY = originY
                            var lim = maxContentY()
                            if (lim <= minY || stepPx === 0) return
                            var now = Date.now()
                            var dtMs = now - lastWheelTimeMs
                            lastWheelTimeMs = now

                            if ((scrollVelocity > 0 && stepPx < 0) || (scrollVelocity < 0 && stepPx > 0)) {
                                scrollVelocity = 0
                                wheelBoost = 1.0
                            }

                            wheelScrolling = true
                            wheelScrollCooldown.restart()

                            if (isDiscreteWheel) {
                                if (dtMs > 0 && dtMs < 140) {
                                    wheelBoost = Math.min(2.6, wheelBoost + 0.35)
                                } else if (dtMs > 240) {
                                    wheelBoost = 1.0
                                }
                                var impulse = stepPx * 6.8 * wheelBoost
                                scrollVelocity = Math.max(-5600, Math.min(5600, scrollVelocity * 0.55 + impulse))
                            } else {
                                var instantMove = stepPx * 0.65
                                contentY = Math.max(minY, Math.min(lim, contentY + instantMove))
                                var dtSec = Math.max(0.012, Math.min(0.12, dtMs > 0 ? (dtMs / 1000.0) : 0.032))
                                var instVel = (stepPx * 1.45) / dtSec
                                var clampedVel = Math.max(-4800, Math.min(4800, instVel))
                                scrollVelocity = scrollVelocity * 0.45 + clampedVel * 0.55
                            }
                        }

                        onDragStarted: cancelSmoothScroll()
                        onContentHeightChanged: {
                            var lim = maxContentY()
                            if (contentY > lim) contentY = lim
                        }

                        WheelHandler {
                            id: gridWheelHandler
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: function(evento) {
                                if (macAppsGrid.maxContentY() <= macAppsGrid.originY) return
                                var pixels = evento.pixelDelta.y !== 0 ? evento.pixelDelta.y : evento.pixelDelta.x
                                if (pixels !== 0) {
                                    macAppsGrid.applyTouchMomentum(-pixels * 1.65, false)
                                    evento.accepted = true
                                    return
                                }
                                var graus = evento.angleDelta.y !== 0 ? evento.angleDelta.y : evento.angleDelta.x
                                if (graus === 0) return
                                var cliques = graus / 120.0
                                if (Math.abs(graus) < 120) {
                                    macAppsGrid.applyTouchMomentum(-cliques * macAppsGrid.cellHeight * 2.15, false)
                                    evento.accepted = true
                                    return
                                }
                                macAppsGrid.applyTouchMomentum(-cliques * macAppsGrid.cellHeight, true)
                                evento.accepted = true
                            }
                        }

                        // Barra de rolagem fina translúcida estilo macOS Tahoe
                        ScrollBar.vertical: ScrollBar {
                            policy: ScrollBar.AsNeeded
                            width: Math.round(6 * dock.liveScaleFactor)
                            x: macAppsGrid.width + Math.round(3 * dock.liveScaleFactor)

                            contentItem: Rectangle {
                                implicitWidth: Math.round(6 * dock.liveScaleFactor)
                                radius: width / 2
                                color: appMenuWin.isLightTheme
                                       ? Qt.rgba(0, 0, 0, parent.parent.active ? 0.45 : 0.28)
                                       : Qt.rgba(1, 1, 1, parent.parent.active ? 0.65 : 0.46)
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }
                        }

                        delegate: Item {
                            id: appDelegate
                            width: macAppsGrid.cellWidth
                            height: macAppsGrid.cellHeight

                            readonly property bool isHidden: appMenuWin.isAppHiddenFields(model.name, model.cmd)
                            readonly property bool isKeyboardSelected: appMenuWin.keyboardIndex === index
                            readonly property bool itemHovered: (hoverHandler.hovered || actionHover.hovered) && !macAppsGrid.isScrolling
                            readonly property bool itemHighlighted: itemHovered || isKeyboardSelected

                            Rectangle {
                                id: delegateBg
                                anchors.fill: parent
                                anchors.margins: 3
                                radius: Math.round(13 * dock.liveScaleFactor)
                                color: appDelegate.isKeyboardSelected
                                       ? Qt.rgba(dock.accentIdle.r, dock.accentIdle.g, dock.accentIdle.b, appMenuWin.isLightTheme ? 0.20 : 0.26)
                                       : (appDelegate.itemHovered ? appMenuWin.menuPillBg : "transparent")
                                border.color: appDelegate.isKeyboardSelected
                                       ? dock.accentFocus
                                       : "transparent"
                                border.width: 1
                                Behavior on color { ColorAnimation { duration: 110 } }
                            }

                            HoverHandler { id: hoverHandler }

                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                cursorShape: Qt.PointingHandCursor

                                onClicked: function(mouse) {
                                    if (mouse.button === Qt.RightButton) {
                                        var globalPos = mapToItem(panel, mouse.x, mouse.y)
                                        appContextMenu.openAt(globalPos.x, globalPos.y, {
                                            name: model.name,
                                            icon: model.icon,
                                            cmd: model.cmd,
                                            comment: model.comment || "",
                                            isHidden: appDelegate.isHidden
                                        })
                                    } else if (mouse.button === Qt.LeftButton) {
                                        taskBackend.launchApp(model.cmd)
                                        appMenuWin.closeMenu()
                                    }
                                }
                            }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.topMargin: Math.round(4 * dock.liveScaleFactor)
                                anchors.bottomMargin: Math.round(4 * dock.liveScaleFactor)
                                anchors.leftMargin: Math.round(4 * dock.liveScaleFactor)
                                anchors.rightMargin: Math.round(4 * dock.liveScaleFactor)
                                spacing: Math.round(4 * dock.liveScaleFactor)

                                Item {
                                    Layout.alignment: Qt.AlignHCenter
                                    implicitWidth: macAppsGrid.iconPx
                                    implicitHeight: macAppsGrid.iconPx

                                    Kirigami.Icon {
                                        id: appIcon
                                        source: model.icon
                                        anchors.centerIn: parent
                                        implicitWidth: macAppsGrid.iconPx
                                        implicitHeight: macAppsGrid.iconPx
                                        roundToIconSize: false
                                        smooth: true
                                        scale: appDelegate.itemHighlighted ? 1.06 : 1.0
                                        Behavior on scale {
                                            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                                        }
                                    }
                                }

                                Text {
                                    text: model.name
                                    color: appMenuWin.menuTextPrimary
                                    font.pixelSize: Math.round(11 * dock.liveScaleFactor)
                                    font.weight: Font.Medium
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignHCenter
                                }
                            }

                            // Botão rápido discreto de ocultar / restaurar ao passar o mouse
                            Rectangle {
                                width: Math.round(18 * dock.liveScaleFactor)
                                height: width
                                radius: width / 2
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.topMargin: Math.round(4 * dock.liveScaleFactor)
                                anchors.rightMargin: Math.round(4 * dock.liveScaleFactor)
                                z: 20
                                visible: appDelegate.itemHovered
                                scale: actionHover.hovered ? 1.12 : 1.0

                                color: appDelegate.isHidden
                                       ? (actionHover.hovered ? Qt.rgba(0.2, 0.8, 0.4, 0.9) : Qt.rgba(0.2, 0.7, 0.4, 0.6))
                                       : (actionHover.hovered ? Qt.rgba(0.9, 0.25, 0.25, 0.9) : Qt.rgba(1, 1, 1, 0.22))

                                Behavior on scale { NumberAnimation { duration: 120 } }

                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    implicitWidth: Math.round(10 * dock.liveScaleFactor)
                                    implicitHeight: implicitWidth
                                    source: appDelegate.isHidden ? "view-refresh" : "edit-delete"
                                    color: "#FFFFFF"
                                }

                                HoverHandler { id: actionHover }

                                TapHandler {
                                    onTapped: {
                                        if (appDelegate.isHidden) {
                                            appMenuWin.unhideApp({ name: model.name, cmd: model.cmd })
                                        } else {
                                            appMenuWin.hideApp({ name: model.name, cmd: model.cmd })
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ---- MODO LISTA (alternado pelo botão ••• no canto superior direito) ----
                    ListView {
                        id: tahoeAppsList
                        anchors.fill: parent
                        anchors.leftMargin: Math.round(14 * dock.liveScaleFactor)
                        anchors.rightMargin: Math.round(16 * dock.liveScaleFactor)
                        anchors.bottomMargin: Math.round(6 * dock.liveScaleFactor)
                        visible: appMenuWin.viewMode === "list"
                        model: filteredAppsModel
                        spacing: Math.round(2 * dock.liveScaleFactor)
                        reuseItems: true
                        clip: true

                        ScrollBar.vertical: ScrollBar {
                            policy: ScrollBar.AsNeeded
                            width: Math.round(6 * dock.liveScaleFactor)
                            contentItem: Rectangle {
                                implicitWidth: Math.round(6 * dock.liveScaleFactor)
                                radius: width / 2
                                color: appMenuWin.isLightTheme
                                       ? Qt.rgba(0, 0, 0, parent.parent.active ? 0.45 : 0.28)
                                       : Qt.rgba(1, 1, 1, parent.parent.active ? 0.65 : 0.46)
                            }
                        }

                        delegate: Rectangle {
                            id: listRow
                            width: tahoeAppsList.width - Math.round(8 * dock.liveScaleFactor)
                            height: Math.round(44 * dock.liveScaleFactor)
                            radius: Math.round(11 * dock.liveScaleFactor)

                            readonly property bool isHidden: appMenuWin.isAppHiddenFields(model.name, model.cmd)
                            readonly property bool isKeyboardSelected: appMenuWin.keyboardIndex === index
                            readonly property bool rowHovered: listRowHover.hovered || listHideHover.hovered

                            color: isKeyboardSelected
                                   ? Qt.rgba(dock.accentIdle.r, dock.accentIdle.g, dock.accentIdle.b, appMenuWin.isLightTheme ? 0.20 : 0.26)
                                   : (rowHovered ? appMenuWin.menuPillBg : "transparent")
                            Behavior on color { ColorAnimation { duration: 110 } }

                            HoverHandler { id: listRowHover }

                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                cursorShape: Qt.PointingHandCursor
                                onClicked: (mouse) => {
                                    if (mouse.button === Qt.RightButton) {
                                        var gp = mapToItem(panel, mouse.x, mouse.y)
                                        appContextMenu.openAt(gp.x, gp.y, {
                                            name: model.name,
                                            icon: model.icon,
                                            cmd: model.cmd,
                                            comment: model.comment || "",
                                            isHidden: listRow.isHidden
                                        })
                                    } else {
                                        taskBackend.launchApp(model.cmd)
                                        appMenuWin.closeMenu()
                                    }
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10 * dock.liveScaleFactor
                                anchors.rightMargin: 10 * dock.liveScaleFactor
                                spacing: 11 * dock.liveScaleFactor

                                Kirigami.Icon {
                                    source: model.icon
                                    implicitWidth: Math.round(30 * dock.liveScaleFactor)
                                    implicitHeight: implicitWidth
                                    roundToIconSize: false
                                    smooth: true
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    Text {
                                        text: model.name
                                        color: appMenuWin.menuTextPrimary
                                        font.pixelSize: 13 * dock.liveScaleFactor
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: model.comment || ""
                                        visible: text.length > 0
                                        color: appMenuWin.menuTextSecondary
                                        font.pixelSize: 10.5 * dock.liveScaleFactor
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                Rectangle {
                                    width: Math.round(20 * dock.liveScaleFactor)
                                    height: width
                                    radius: width / 2
                                    visible: listRow.rowHovered
                                    color: listRow.isHidden
                                           ? (listHideHover.hovered ? Qt.rgba(0.2, 0.8, 0.4, 0.85) : Qt.rgba(0.2, 0.7, 0.4, 0.55))
                                           : (listHideHover.hovered ? Qt.rgba(0.9, 0.25, 0.25, 0.85) : appMenuWin.menuPillBg)

                                    Kirigami.Icon {
                                        anchors.centerIn: parent
                                        implicitWidth: Math.round(11 * dock.liveScaleFactor)
                                        implicitHeight: implicitWidth
                                        source: listRow.isHidden ? "view-refresh" : "edit-delete"
                                        color: "#FFFFFF"
                                    }

                                    HoverHandler { id: listHideHover }
                                    TapHandler {
                                        onTapped: {
                                            if (listRow.isHidden) {
                                                appMenuWin.unhideApp({ name: model.name, cmd: model.cmd })
                                            } else {
                                                appMenuWin.hideApp({ name: model.name, cmd: model.cmd })
                                            }
                                        }
                                    }
                                }
                            }
                        }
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

            // Backdrop para fechar o popover do botão ••• ao clicar fora
            MouseArea {
                anchors.fill: parent
                z: 249
                enabled: appMenuWin.optionsMenuOpen
                visible: appMenuWin.optionsMenuOpen
                acceptedButtons: Qt.AllButtons
                onClicked: appMenuWin.optionsMenuOpen = false
            }

            // Menu Popover do botão "•••" (Visualização em Grade / Lista / Ocultos — estilo Tahoe)
            Rectangle {
                id: optionsPopover
                z: 250
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.topMargin: Math.round(42 * dock.liveScaleFactor)
                anchors.rightMargin: Math.round(12 * dock.liveScaleFactor)
                width: Math.round(204 * dock.liveScaleFactor)
                implicitHeight: optCol.implicitHeight + Math.round(14 * dock.liveScaleFactor)
                radius: Math.round(14 * dock.liveScaleFactor)
                color: appMenuWin.isLightTheme ? Qt.rgba(0.96, 0.97, 0.99, 0.96) : Qt.rgba(0.11, 0.12, 0.16, 0.96)
                border.color: appMenuWin.menuBorder
                border.width: 1
                visible: opacity > 0.01
                opacity: appMenuWin.optionsMenuOpen ? 1.0 : 0.0
                scale: appMenuWin.optionsMenuOpen ? 1.0 : 0.92
                transformOrigin: Item.TopRight

                Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                ColumnLayout {
                    id: optCol
                    anchors.fill: parent
                    anchors.margins: Math.round(7 * dock.liveScaleFactor)
                    spacing: 2

                    ItemDelegate {
                        Layout.fillWidth: true
                        implicitHeight: Math.round(28 * dock.liveScaleFactor)
                        padding: 6
                        background: Rectangle {
                            radius: 8
                            color: parent.hovered ? appMenuWin.menuPillHover : "transparent"
                        }
                        contentItem: RowLayout {
                            spacing: 8
                            Text {
                                text: appMenuWin.viewMode === "grid" ? "✓" : ""
                                color: appMenuWin.menuTextPrimary
                                font.pixelSize: 12 * dock.liveScaleFactor
                                Layout.preferredWidth: 12
                            }
                            Kirigami.Icon {
                                source: "view-grid-symbolic"
                                implicitWidth: 14 * dock.liveScaleFactor
                                implicitHeight: implicitWidth
                                isMask: true
                                color: appMenuWin.menuTextPrimary
                            }
                            Text {
                                text: qsTr("Grade")
                                color: appMenuWin.menuTextPrimary
                                font.pixelSize: 12 * dock.liveScaleFactor
                                Layout.fillWidth: true
                            }
                        }
                        onClicked: {
                            appMenuWin.setViewMode("grid")
                            appMenuWin.optionsMenuOpen = false
                        }
                    }

                    ItemDelegate {
                        Layout.fillWidth: true
                        implicitHeight: Math.round(28 * dock.liveScaleFactor)
                        padding: 6
                        background: Rectangle {
                            radius: 8
                            color: parent.hovered ? appMenuWin.menuPillHover : "transparent"
                        }
                        contentItem: RowLayout {
                            spacing: 8
                            Text {
                                text: appMenuWin.viewMode === "list" ? "✓" : ""
                                color: appMenuWin.menuTextPrimary
                                font.pixelSize: 12 * dock.liveScaleFactor
                                Layout.preferredWidth: 12
                            }
                            Kirigami.Icon {
                                source: "view-list-details-symbolic"
                                implicitWidth: 14 * dock.liveScaleFactor
                                implicitHeight: implicitWidth
                                isMask: true
                                color: appMenuWin.menuTextPrimary
                            }
                            Text {
                                text: qsTr("Lista")
                                color: appMenuWin.menuTextPrimary
                                font.pixelSize: 12 * dock.liveScaleFactor
                                Layout.fillWidth: true
                            }
                        }
                        onClicked: {
                            appMenuWin.setViewMode("list")
                            appMenuWin.optionsMenuOpen = false
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        Layout.bottomMargin: 2
                        height: 1
                        color: appMenuWin.menuDivider
                    }

                    ItemDelegate {
                        Layout.fillWidth: true
                        implicitHeight: Math.round(28 * dock.liveScaleFactor)
                        padding: 6
                        background: Rectangle {
                            radius: 8
                            color: parent.hovered ? appMenuWin.menuPillHover : "transparent"
                        }
                        contentItem: RowLayout {
                            spacing: 8
                            Text {
                                text: appMenuWin.selectedCategory === "hidden" ? "✓" : ""
                                color: appMenuWin.menuTextPrimary
                                font.pixelSize: 12 * dock.liveScaleFactor
                                Layout.preferredWidth: 12
                            }
                            Kirigami.Icon {
                                source: "view-hidden"
                                implicitWidth: 14 * dock.liveScaleFactor
                                implicitHeight: implicitWidth
                                isMask: true
                                color: appMenuWin.menuTextPrimary
                            }
                            Text {
                                text: appMenuWin.hiddenAppsCount > 0
                                      ? qsTr("Ocultos (%1)").arg(appMenuWin.hiddenAppsCount)
                                      : qsTr("Aplicativos Ocultos")
                                color: appMenuWin.menuTextPrimary
                                font.pixelSize: 12 * dock.liveScaleFactor
                                Layout.fillWidth: true
                            }
                        }
                        onClicked: {
                            appMenuWin.selectedCategory = (appMenuWin.selectedCategory === "hidden") ? "all" : "hidden"
                            appMenuWin.optionsMenuOpen = false
                        }
                    }

                    ItemDelegate {
                        Layout.fillWidth: true
                        implicitHeight: Math.round(28 * dock.liveScaleFactor)
                        padding: 6
                        background: Rectangle {
                            radius: 8
                            color: parent.hovered ? appMenuWin.menuPillHover : "transparent"
                        }
                        contentItem: RowLayout {
                            spacing: 8
                            Text {
                                text: ""
                                Layout.preferredWidth: 12
                            }
                            Kirigami.Icon {
                                source: "view-restore"
                                implicitWidth: 14 * dock.liveScaleFactor
                                implicitHeight: implicitWidth
                                isMask: true
                                color: appMenuWin.menuTextPrimary
                            }
                            Text {
                                text: qsTr("Tamanho padrão")
                                color: appMenuWin.menuTextPrimary
                                font.pixelSize: 12 * dock.liveScaleFactor
                                Layout.fillWidth: true
                            }
                        }
                        onClicked: {
                            appMenuWin.resetToDefaultSize()
                            appMenuWin.optionsMenuOpen = false
                        }
                    }
                }
            }

            // Backdrop para fechar o menu de contexto ao clicar fora dele
            MouseArea {
                anchors.fill: parent
                z: 299
                enabled: appContextMenu.opened
                visible: appContextMenu.opened
                acceptedButtons: Qt.AllButtons
                onClicked: appContextMenu.close()
            }

            // Menu de Contexto Flutuante para Aplicativos (clique direito)
            Rectangle {
                id: appContextMenu
                z: 300
                width: Math.round(215 * dock.liveScaleFactor)
                implicitHeight: ctxMenuCol.implicitHeight + Math.round(16 * dock.liveScaleFactor)
                radius: Math.round(14 * dock.liveScaleFactor)
                color: appMenuWin.isLightTheme ? Qt.rgba(0.96, 0.97, 0.99, 0.96) : Qt.rgba(0.11, 0.12, 0.16, 0.96)
                border.color: appMenuWin.menuBorder
                border.width: 1
                clip: true
                visible: opacity > 0.01
                opacity: opened ? 1.0 : 0.0
                scale: opened ? 1.0 : 0.92
                transformOrigin: Item.TopLeft

                Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                property bool opened: false
                property var targetApp: ({})

                function openAt(px, py, app) {
                    appMenuWin.optionsMenuOpen = false
                    targetApp = app
                    var targetX = Math.min(px, panel.width - width - 12)
                    var targetY = Math.min(py, panel.height - implicitHeight - 12)
                    x = Math.max(12, targetX)
                    y = Math.max(12, targetY)
                    opened = true
                }

                function close() {
                    opened = false
                }

                ColumnLayout {
                    id: ctxMenuCol
                    anchors.fill: parent
                    anchors.margins: 8 * dock.liveScaleFactor
                    spacing: 3 * dock.liveScaleFactor

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8 * dock.liveScaleFactor

                        Kirigami.Icon {
                            source: appContextMenu.targetApp ? (appContextMenu.targetApp.icon || "application-x-executable") : ""
                            implicitWidth: 19 * dock.liveScaleFactor
                            implicitHeight: 19 * dock.liveScaleFactor
                        }

                        Text {
                            text: appContextMenu.targetApp ? (appContextMenu.targetApp.name || "") : ""
                            color: appMenuWin.menuTextPrimary
                            font.pixelSize: 12.5 * dock.liveScaleFactor
                            font.bold: true
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: appMenuWin.menuDivider
                    }

                    ItemDelegate {
                        Layout.fillWidth: true
                        implicitHeight: 28 * dock.liveScaleFactor
                        padding: 6 * dock.liveScaleFactor
                        background: Rectangle {
                            radius: 8 * dock.liveScaleFactor
                            color: parent.hovered ? appMenuWin.menuPillHover : "transparent"
                        }
                        contentItem: RowLayout {
                            spacing: 8 * dock.liveScaleFactor
                            Kirigami.Icon {
                                source: "media-playback-start"
                                implicitWidth: 14 * dock.liveScaleFactor
                                implicitHeight: 14 * dock.liveScaleFactor
                                color: dock.accentIdle
                            }
                            Text {
                                text: qsTr("Abrir aplicativo")
                                color: appMenuWin.menuTextPrimary
                                font.pixelSize: 12 * dock.liveScaleFactor
                                Layout.fillWidth: true
                            }
                        }
                        onClicked: {
                            if (appContextMenu.targetApp && appContextMenu.targetApp.cmd) {
                                taskBackend.launchApp(appContextMenu.targetApp.cmd)
                                appMenuWin.closeMenu()
                            }
                            appContextMenu.close()
                        }
                    }

                    ItemDelegate {
                        id: pinItemDelegate
                        Layout.fillWidth: true
                        implicitHeight: 28 * dock.liveScaleFactor
                        padding: 6 * dock.liveScaleFactor
                        readonly property bool isPinned: Boolean(appContextMenu.targetApp && appContextMenu.targetApp.cmd && dock.isCommandPinned(appContextMenu.targetApp.cmd))
                        background: Rectangle {
                            radius: 8 * dock.liveScaleFactor
                            color: parent.hovered ? appMenuWin.menuPillHover : "transparent"
                        }
                        contentItem: RowLayout {
                            spacing: 8 * dock.liveScaleFactor
                            Kirigami.Icon {
                                source: pinItemDelegate.isPinned ? "bookmark-remove" : "bookmark-new"
                                implicitWidth: 14 * dock.liveScaleFactor
                                implicitHeight: 14 * dock.liveScaleFactor
                                color: appMenuWin.menuTextPrimary
                            }
                            Text {
                                text: pinItemDelegate.isPinned ? qsTr("Desafixar da dock") : qsTr("Fixar na dock")
                                color: appMenuWin.menuTextPrimary
                                font.pixelSize: 12 * dock.liveScaleFactor
                                Layout.fillWidth: true
                            }
                        }
                        onClicked: {
                            if (appContextMenu.targetApp && appContextMenu.targetApp.cmd) {
                                var cmd = appContextMenu.targetApp.cmd
                                if (pinItemDelegate.isPinned) {
                                    for (var i = 0; i < dock.appModel.count; ++i) {
                                        if (dock.appModel.get(i).cmd === cmd) {
                                            dock.unpinApp(i)
                                            break
                                        }
                                    }
                                } else {
                                    dock.appModel.append({
                                        name: appContextMenu.targetApp.name || "",
                                        icon: appContextMenu.targetApp.icon || "application-x-executable",
                                        cmd: cmd
                                    })
                                    dock.saveApps()
                                }
                                appMenuWin.rebuildPinnedCmdMap()
                            }
                            appContextMenu.close()
                        }
                    }

                    ItemDelegate {
                        id: hideItemDelegate
                        Layout.fillWidth: true
                        implicitHeight: 28 * dock.liveScaleFactor
                        padding: 6 * dock.liveScaleFactor
                        readonly property bool isHidden: Boolean(appContextMenu.targetApp && appContextMenu.targetApp.isHidden)
                        background: Rectangle {
                            radius: 8 * dock.liveScaleFactor
                            color: parent.hovered ? (hideItemDelegate.isHidden ? Qt.rgba(0.2, 0.7, 0.4, 0.3) : Qt.rgba(1, 0.3, 0.3, 0.3)) : "transparent"
                        }
                        contentItem: RowLayout {
                            spacing: 8 * dock.liveScaleFactor
                            Kirigami.Icon {
                                source: hideItemDelegate.isHidden ? "view-refresh" : "view-hidden"
                                implicitWidth: 14 * dock.liveScaleFactor
                                implicitHeight: 14 * dock.liveScaleFactor
                                color: hideItemDelegate.isHidden ? "#66FF88" : "#FFAAAA"
                            }
                            Text {
                                text: hideItemDelegate.isHidden ? qsTr("Restaurar para a tela inicial") : qsTr("Ocultar da tela inicial")
                                color: hideItemDelegate.isHidden ? "#66FF88" : "#FFAAAA"
                                font.pixelSize: 12 * dock.liveScaleFactor
                                Layout.fillWidth: true
                            }
                        }
                        onClicked: {
                            if (appContextMenu.targetApp) {
                                if (hideItemDelegate.isHidden) {
                                    appMenuWin.unhideApp(appContextMenu.targetApp)
                                } else {
                                    appMenuWin.hideApp(appContextMenu.targetApp)
                                }
                            }
                            appContextMenu.close()
                        }
                    }
                }
            }

            // Pegas de redimensionamento com canto superior-esquerdo travado (1:1 com o cursor, zero oscilação!)
            MouseArea {
                width: 10 * dock.liveScaleFactor
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                anchors.topMargin: 28 * dock.liveScaleFactor
                anchors.bottomMargin: 24 * dock.liveScaleFactor
                cursorShape: Qt.SizeHorCursor
                z: 101
                property real grabOffsetX: 0
                onPressed: (mouse) => {
                    var pt = mapToItem(panel, mouse.x, mouse.y)
                    grabOffsetX = panel.width - pt.x
                    appMenuWin.beginAnchorTopLeftForResize()
                }
                onPositionChanged: (mouse) => {
                    if (!pressed) return
                    var pt = mapToItem(panel, mouse.x, mouse.y)
                    var minW = Math.round(540 * dock.liveScaleFactor)
                    var maxW = Math.round((dock.screen ? dock.screen.width * 0.88 : 1200))
                    var nextW = Math.round(Math.max(minW, Math.min(maxW, pt.x + grabOffsetX)))
                    if (nextW !== appMenuWin.userMenuWidth) {
                        appMenuWin.userMenuWidth = nextW
                    }
                }
                onReleased: appMenuWin.finishResizeAndRecenter()
                onDoubleClicked: appMenuWin.resetToDefaultSize()
            }

            MouseArea {
                height: 10 * dock.liveScaleFactor
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 24 * dock.liveScaleFactor
                anchors.rightMargin: 24 * dock.liveScaleFactor
                cursorShape: Qt.SizeVerCursor
                z: 101
                property real grabOffsetY: 0
                onPressed: (mouse) => {
                    var pt = mapToItem(panel, mouse.x, mouse.y)
                    grabOffsetY = panel.height - pt.y
                    appMenuWin.beginAnchorTopLeftForResize()
                }
                onPositionChanged: (mouse) => {
                    if (!pressed) return
                    var pt = mapToItem(panel, mouse.x, mouse.y)
                    var minH = Math.round(360 * dock.liveScaleFactor)
                    var maxH = Math.round((dock.screen ? dock.screen.height * 0.80 : 800))
                    var nextH = Math.round(Math.max(minH, Math.min(maxH, pt.y + grabOffsetY)))
                    if (nextH !== appMenuWin.userMenuHeight) {
                        appMenuWin.userMenuHeight = nextH
                    }
                }
                onReleased: appMenuWin.finishResizeAndRecenter()
                onDoubleClicked: appMenuWin.resetToDefaultSize()
            }

            MouseArea {
                width: 24 * dock.liveScaleFactor
                height: 24 * dock.liveScaleFactor
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                cursorShape: Qt.SizeFDiagCursor
                z: 102
                property real grabOffsetX: 0
                property real grabOffsetY: 0
                onPressed: (mouse) => {
                    var pt = mapToItem(panel, mouse.x, mouse.y)
                    grabOffsetX = panel.width - pt.x
                    grabOffsetY = panel.height - pt.y
                    appMenuWin.beginAnchorTopLeftForResize()
                }
                onPositionChanged: (mouse) => {
                    if (!pressed) return
                    var pt = mapToItem(panel, mouse.x, mouse.y)
                    var minW = Math.round(540 * dock.liveScaleFactor)
                    var minH = Math.round(360 * dock.liveScaleFactor)
                    var maxW = Math.round((dock.screen ? dock.screen.width * 0.88 : 1200))
                    var maxH = Math.round((dock.screen ? dock.screen.height * 0.80 : 800))
                    var nextW = Math.round(Math.max(minW, Math.min(maxW, pt.x + grabOffsetX)))
                    var nextH = Math.round(Math.max(minH, Math.min(maxH, pt.y + grabOffsetY)))
                    if (nextW !== appMenuWin.userMenuWidth) {
                        appMenuWin.userMenuWidth = nextW
                    }
                    if (nextH !== appMenuWin.userMenuHeight) {
                        appMenuWin.userMenuHeight = nextH
                    }
                }
                onReleased: appMenuWin.finishResizeAndRecenter()
                onDoubleClicked: appMenuWin.resetToDefaultSize()
            }
        }
    }
}
