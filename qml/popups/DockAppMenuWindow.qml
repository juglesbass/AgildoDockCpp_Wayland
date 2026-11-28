import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami

// Lançador de Aplicativos estilo macOS 26 Tahoe (Spotlight → Apps em Liquid Glass centralizado).
Window {
    id: appMenuWin

    required property var dock

    property Item anchorItem: null
    property real anchorGlobalX: 0
    property real anchorGlobalY: 0
    property string searchText: ""
    property string selectedCategory: "all"
    property string viewMode: "grid" // "grid" ou "list" (como o seletor do macOS Tahoe)
    property var allAppsList: []
    property var mostUsedApps: []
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

    function rebuildMostUsedApps() {
        var counts = (typeof taskBackend !== "undefined" && taskBackend) ? (taskBackend.appLaunchCounts() || {}) : {}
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
        mostUsedApps = scored.slice(0, 5)
    }

    readonly property bool isLightTheme: dock.liveThemeMode === 1
    readonly property bool isLiquidGlass: dock.liveBg3dStyle !== 0 && dock.livePresetName === "Liquid Glass"

    readonly property color menuPanelBg: isLightTheme
        ? Qt.rgba(0.95, 0.96, 0.98, 0.78)
        : (isLiquidGlass
           ? Qt.rgba(0.09, 0.10, 0.14, 0.60)
           : Qt.rgba(0.08, 0.10, 0.14, 0.70))
    readonly property color menuSurfaceTint: isLightTheme
        ? Qt.rgba(0.0, 0.0, 0.0, 0.055)
        : Qt.rgba(1.0, 1.0, 1.0, 0.085)
    readonly property color menuSurfaceHover: isLightTheme
        ? Qt.rgba(0.0, 0.0, 0.0, 0.10)
        : Qt.rgba(1.0, 1.0, 1.0, 0.14)
    readonly property color menuActivePillBg: isLightTheme
        ? Qt.rgba(0.07, 0.08, 0.12, 0.14)
        : Qt.rgba(1.0, 1.0, 1.0, 0.22)
    readonly property color menuTextPrimary: isLightTheme ? "#111827" : "#FFFFFF"
    readonly property color menuTextSecondary: isLightTheme ? "#4B5563" : Qt.rgba(1, 1, 1, 0.66)
    readonly property color menuBorder: isLightTheme ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.22)
    readonly property color menuSubtleBorder: isLightTheme ? Qt.rgba(0, 0, 0, 0.09) : Qt.rgba(1, 1, 1, 0.13)

    // Proporção fiel ao lançador Apps do macOS Tahoe (flutuante centralizado estilo Spotlight)
    readonly property real defaultMenuWidth: 740 * dock.liveScaleFactor
    readonly property real defaultMenuHeight: 540 * dock.liveScaleFactor

    // Tamanho customizado pelo utilizador
    property real userMenuWidth: defaultMenuWidth
    property real userMenuHeight: defaultMenuHeight

    readonly property real menuPad: 18 * dock.liveScaleFactor
    readonly property real menuShadowPad: 24 * dock.liveScaleFactor

    title: "AgildoDock App Menu"
    objectName: "agildodock-appmenu"
    width: Math.round(userMenuWidth + (menuShadowPad * 2))
    height: Math.round(userMenuHeight + (menuShadowPad * 2))
    // Sem Qt.Popup e com transientParent: null: a janela usa LayerShellOverlay (evita "Cannot attach popup of unknown type").
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
    color: "transparent"
    transientParent: null

    // Gerenciamento de Aplicativos Ocultos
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
        rebuildMostUsedApps()
        updateFilteredModel()
    }

    function unhideApp(app) {
        var key = getAppKey(app)
        if (!key) return
        var newMap = Object.assign({}, hiddenAppsMap)
        delete newMap[key]
        hiddenAppsMap = newMap
        saveHiddenApps()
        rebuildMostUsedApps()
        updateFilteredModel()
    }

    function restoreAllHiddenApps() {
        hiddenAppsMap = {}
        saveHiddenApps()
        rebuildMostUsedApps()
        updateFilteredModel()
    }

    function loadUserSize() {
        try {
            var raw = taskBackend.readUserJsonFile("appmenu_size.json")
            if (raw && raw.length > 0) {
                var obj = JSON.parse(raw)
                if (obj && obj.width > 0 && obj.height > 0) {
                    userMenuWidth = obj.width
                    userMenuHeight = obj.height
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
                width: userMenuWidth,
                height: userMenuHeight,
                viewMode: viewMode
            })
            taskBackend.writeUserJsonFile("appmenu_size.json", data)
        } catch (e) {
            taskBackend.debugLog("appmenu", "Falha ao salvar tamanho do menu.")
        }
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
        if (!active && menuOpen) {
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
        if (total <= 0) {
            return
        }
        var idx = (keyboardIndex >= 0 && keyboardIndex < total) ? keyboardIndex : 0
        var item = filteredAppsModel.get(idx)
        if (item && item.cmd) {
            taskBackend.launchApp(item.cmd)
            appMenuWin.closeMenu()
        }
    }

    function cycleCategory(dir) {
        var cats = categoriesList
        if (!cats || cats.length === 0) {
            return
        }
        var cur = 0
        for (var i = 0; i < cats.length; ++i) {
            if (cats[i].id === selectedCategory) {
                cur = i
                break
            }
        }
        var next = (cur + dir + cats.length) % cats.length
        selectedCategory = cats[next].id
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
        anchorItem = anchor
        anchorGlobalX = xG
        anchorGlobalY = yG
        loadHiddenApps()
        if (!allAppsList || allAppsList.length === 0) {
            allAppsList = taskBackend.getAllInstalledApps()
        }
        rebuildPinnedCmdMap()
        rebuildMostUsedApps()
        macAppsGrid.cancelSmoothScroll()
        tahoeAppsList.contentY = 0
        searchText = ""
        selectedCategory = "all"
        keyboardIndex = -1
        if (filteredAppsModel.count === 0 && allAppsList && allAppsList.length > 0) {
            updateFilteredModel()
        }
        repositionCenteredTahoe()
        appMenuWin.show()
        appMenuWin.requestActivate()
        applyWindowBlur()
        appMenuBlurSettleTimer.restart()
        Qt.callLater(function() {
            applyWindowBlur()
            searchInput.forceActiveFocus()
        })
    }

    function closeMenu() {
        menuOpen = false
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
        interval: 210
        repeat: false
        onTriggered: {
            appMenuWin.visible = false
            taskBackend.enableWindowBlur(appMenuWin, false)
            // Libera os delegates e texturas de ícones enquanto o lançador estiver fechado.
            filteredAppsModel.clear()
            appMenuWin.mostUsedApps = []
            if (typeof taskBackend !== "undefined" && taskBackend) {
                taskBackend.trimMemory()
            }
        }
    }

    function scheduleReposition() {
        repositionTimer.restart()
    }

    // Posição fiel ao macOS 26 Tahoe (Spotlight / Apps): centralizado horizontalmente
    // no terço central-superior do monitor, com folga limpa para a Barra Superior e a Dock.
    function repositionCenteredTahoe() {
        var sc = appMenuWin.screen || dock.screen
        var screenVirtualX = sc ? sc.virtualX : 0
        var screenVirtualY = sc ? sc.virtualY : 0
        var screenWidth = sc ? sc.width : 1920
        var screenHeight = sc ? sc.height : 1080

        var topBarSafe = (dock.liveTopBarEnabled ? (dock.liveTopBarHeight + 16) : 20)
        var bottomDockSafe = (dock.liveDockEdge === 0)
            ? Math.round(dock.effectiveBarThickness + (dock.liveDockMargin * dock.liveScaleFactor) + 22)
            : 24
        var topDockSafe = (dock.liveDockEdge === 1)
            ? Math.round(dock.effectiveBarThickness + (dock.liveDockMargin * dock.liveScaleFactor) + 22)
            : 0
        var minPanelY = Math.max(topBarSafe, topDockSafe)
        var maxPanelY = Math.max(minPanelY, screenHeight - userMenuHeight - bottomDockSafe)

        // Centralizado verticalmente ligeiramente acima do meio (42%), igual ao Spotlight/Apps no Tahoe
        var idealPanelY = Math.round((screenHeight - userMenuHeight) * 0.42)
        var panelY = Math.max(minPanelY, Math.min(maxPanelY, idealPanelY))
        var panelX = Math.round((screenWidth - userMenuWidth) * 0.5)

        var layerTopMargin = Math.max(0, Math.round(panelY - menuShadowPad))
        // edge = 4: LayerShell AnchorTop sem AnchorLeft/AnchorRight -> centralizado perfeitamente pelo compositor Wayland
        taskBackend.repositionLayerShellPopup(appMenuWin, 4, 0, layerTopMargin)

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

    // Categorias estilo macOS Tahoe Apps
    readonly property var baseCategories: [
        { id: "all", label: qsTr("Todos") },
        { id: "office", label: qsTr("Produtividade & Finanças") },
        { id: "utility", label: qsTr("Utilitários") },
        { id: "internet", label: qsTr("Social & Internet") },
        { id: "graphics", label: qsTr("Criatividade") },
        { id: "multimedia", label: qsTr("Entretenimento") },
        { id: "development", label: qsTr("Desenvolvimento") },
        { id: "other", label: qsTr("Outros") }
    ]

    readonly property var categoriesList: {
        var list = baseCategories.slice()
        list.push({
            id: "hidden",
            label: hiddenAppsCount > 0 ? qsTr("Ocultos (%1)").arg(hiddenAppsCount) : qsTr("Ocultos")
        })
        return list
    }

    function appMatchesFilter(app) {
        if (!app) return false
        const name = String(app.name || "").toLowerCase()
        const comment = String(app.comment || "").toLowerCase()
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
        if (selectedCategory === "office") return categories.includes("office") || categories.includes("finance") || categories.includes("document") || categories.includes("texteditor")
        if (selectedCategory === "utility") return categories.includes("utility") || categories.includes("system") || categories.includes("archiving") || categories.includes("filemanager") || categories.includes("terminal") || categories.includes("settings")
        if (selectedCategory === "internet") return categories.includes("network") || categories.includes("web") || categories.includes("chat") || categories.includes("social") || categories.includes("browser") || categories.includes("email")
        if (selectedCategory === "graphics") return categories.includes("graphics") || categories.includes("design") || categories.includes("photography") || categories.includes("2dgraphics") || categories.includes("rastergraphics")
        if (selectedCategory === "multimedia") return categories.includes("audio") || categories.includes("video") || categories.includes("audiovideo") || categories.includes("music") || categories.includes("player") || categories.includes("media")
        if (selectedCategory === "development") return categories.includes("development") || categories.includes("ide") || categories.includes("programming") || categories.includes("building")
        if (selectedCategory === "other") return true

        return true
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
        interval: 55
        repeat: false
        onTriggered: appMenuWin.updateFilteredModel()
    }

    onSearchTextChanged: filterDebounceTimer.restart()
    onSelectedCategoryChanged: updateFilteredModel()
    onAllAppsListChanged: updateFilteredModel()

    readonly property bool showSuggestedSection: searchText.trim().length === 0
                                                 && selectedCategory === "all"
                                                 && mostUsedApps.length >= 1

    Item {
        id: menuRoot
        anchors.fill: parent

        // Painel Principal Liquid Glass estilo macOS 26 Tahoe
        Rectangle {
            id: panel
            x: appMenuWin.menuShadowPad
            y: appMenuWin.menuShadowPad
            width: appMenuWin.userMenuWidth
            height: appMenuWin.userMenuHeight
            radius: Math.round(28 * dock.liveScaleFactor)
            color: appMenuWin.menuPanelBg
            border.color: appMenuWin.menuBorder
            border.width: 1
            clip: true
            z: 1

            // Entrada suave centralizada estilo Spotlight/Apps do macOS Tahoe
            scale: appMenuWin.menuOpen ? 1.0 : 0.94
            opacity: appMenuWin.menuOpen ? 1.0 : 0.0
            transformOrigin: Item.Center

            transform: Translate {
                y: appMenuWin.menuOpen ? 0 : Math.round(10 * dock.liveScaleFactor)
                Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            }

            Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

            // Brilho especular superior Liquid Glass (reflexo de borda macOS Tahoe)
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 1
                height: Math.round(parent.height * 0.22)
                radius: Math.max(0, panel.radius - 1)
                visible: !appMenuWin.isLightTheme
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.085) }
                    GradientStop { position: 0.45; color: Qt.rgba(1, 1, 1, 0.018) }
                    GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                }
            }

            // Linha luminosa interna no rebordo superior
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: panel.radius * 0.8
                anchors.rightMargin: panel.radius * 0.8
                anchors.topMargin: 1
                height: 1
                color: appMenuWin.isLightTheme ? Qt.rgba(1, 1, 1, 0.70) : Qt.rgba(1, 1, 1, 0.20)
            }

            // Sombra interna suave no rodapé (profundidade do bloco de vidro)
            Rectangle {
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 1
                height: Math.round(parent.height * 0.14)
                radius: Math.max(0, panel.radius - 1)
                visible: !appMenuWin.isLightTheme
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.0) }
                    GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.16) }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: appMenuWin.menuPad
                spacing: 11 * dock.liveScaleFactor

                // 1. BARRA SPOTLIGHT DE PESQUISA + ALTERNADOR GRADE/LISTA (macOS Tahoe)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10 * dock.liveScaleFactor

                    // Pílula Spotlight ampla de vidro líquido
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.round(42 * dock.liveScaleFactor)
                        radius: height / 2
                        color: appMenuWin.isLightTheme
                               ? Qt.rgba(0, 0, 0, searchInput.activeFocus ? 0.075 : 0.055)
                               : Qt.rgba(1, 1, 1, searchInput.activeFocus ? 0.12 : 0.085)
                        border.color: searchInput.activeFocus
                                      ? Qt.rgba(dock.accentFocus.r, dock.accentFocus.g, dock.accentFocus.b, 0.75)
                                      : appMenuWin.menuSubtleBorder
                        border.width: 1

                        Behavior on color { ColorAnimation { duration: 140 } }
                        Behavior on border.color { ColorAnimation { duration: 140 } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 15 * dock.liveScaleFactor
                            anchors.rightMargin: 12 * dock.liveScaleFactor
                            spacing: 9 * dock.liveScaleFactor

                            Kirigami.Icon {
                                source: "search"
                                implicitWidth: Math.round(17 * dock.liveScaleFactor)
                                implicitHeight: implicitWidth
                                isMask: true
                                color: searchInput.activeFocus ? appMenuWin.menuTextPrimary : appMenuWin.menuTextSecondary
                            }

                            TextInput {
                                id: searchInput
                                Layout.fillWidth: true
                                text: appMenuWin.searchText
                                onTextChanged: appMenuWin.searchText = text
                                color: appMenuWin.menuTextPrimary
                                font.pixelSize: 15 * dock.liveScaleFactor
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
                                    if (text.length > 0) {
                                        text = ""
                                    } else {
                                        appMenuWin.closeMenu()
                                    }
                                    event.accepted = true
                                }

                                Text {
                                    text: qsTr("Buscar Aplicativos")
                                    color: appMenuWin.menuTextSecondary
                                    opacity: 0.72
                                    font: searchInput.font
                                    visible: searchInput.text.length === 0
                                }
                            }

                            // Botão limpar busca
                            Rectangle {
                                visible: searchInput.text.length > 0
                                implicitWidth: Math.round(20 * dock.liveScaleFactor)
                                implicitHeight: implicitWidth
                                radius: implicitWidth / 2
                                color: clearMa.containsMouse ? appMenuWin.menuSurfaceHover : appMenuWin.menuSurfaceTint

                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    source: "edit-clear"
                                    implicitWidth: Math.round(12 * dock.liveScaleFactor)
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

                            // Pílula sutil "Apps" estilo Spotlight Tahoe
                            Rectangle {
                                visible: searchInput.text.length === 0
                                implicitWidth: appsTagText.implicitWidth + Math.round(16 * dock.liveScaleFactor)
                                implicitHeight: Math.round(22 * dock.liveScaleFactor)
                                radius: implicitHeight / 2
                                color: appMenuWin.menuSurfaceTint
                                border.color: appMenuWin.menuSubtleBorder
                                border.width: 1

                                Text {
                                    id: appsTagText
                                    anchors.centerIn: parent
                                    text: qsTr("Apps")
                                    color: appMenuWin.menuTextSecondary
                                    font.pixelSize: 11 * dock.liveScaleFactor
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                    }

                    // Controle segmentado Liquid Glass: Grade | Lista (assinatura do macOS Tahoe)
                    Rectangle {
                        Layout.preferredWidth: Math.round(76 * dock.liveScaleFactor)
                        Layout.preferredHeight: Math.round(36 * dock.liveScaleFactor)
                        radius: height / 2
                        color: appMenuWin.menuSurfaceTint
                        border.color: appMenuWin.menuSubtleBorder
                        border.width: 1

                        Row {
                            anchors.fill: parent
                            anchors.margins: 3
                            spacing: 2

                            // Modo Grade
                            Rectangle {
                                width: (parent.width - 2) / 2
                                height: parent.height
                                radius: height / 2
                                color: appMenuWin.viewMode === "grid"
                                       ? appMenuWin.menuActivePillBg
                                       : (gridBtnMa.containsMouse ? appMenuWin.menuSurfaceHover : "transparent")
                                Behavior on color { ColorAnimation { duration: 140 } }

                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    source: "view-grid-symbolic"
                                    implicitWidth: Math.round(15 * dock.liveScaleFactor)
                                    implicitHeight: implicitWidth
                                    isMask: true
                                    color: appMenuWin.viewMode === "grid" ? appMenuWin.menuTextPrimary : appMenuWin.menuTextSecondary
                                }

                                MouseArea {
                                    id: gridBtnMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: appMenuWin.setViewMode("grid")
                                }

                                ToolTip.visible: gridBtnMa.containsMouse
                                ToolTip.delay: 400
                                ToolTip.text: qsTr("Visualização em Grade")
                            }

                            // Modo Lista
                            Rectangle {
                                width: (parent.width - 2) / 2
                                height: parent.height
                                radius: height / 2
                                color: appMenuWin.viewMode === "list"
                                       ? appMenuWin.menuActivePillBg
                                       : (listBtnMa.containsMouse ? appMenuWin.menuSurfaceHover : "transparent")
                                Behavior on color { ColorAnimation { duration: 140 } }

                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    source: "view-list-details-symbolic"
                                    implicitWidth: Math.round(15 * dock.liveScaleFactor)
                                    implicitHeight: implicitWidth
                                    isMask: true
                                    color: appMenuWin.viewMode === "list" ? appMenuWin.menuTextPrimary : appMenuWin.menuTextSecondary
                                }

                                MouseArea {
                                    id: listBtnMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: appMenuWin.setViewMode("list")
                                }

                                ToolTip.visible: listBtnMa.containsMouse
                                ToolTip.delay: 400
                                ToolTip.text: qsTr("Visualização em Lista")
                            }
                        }
                    }
                }

                // 2. PÍLULAS DE CATEGORIAS TRANSLÚCIDAS (Tahoe Filter Pills)
                ScrollView {
                    id: categoriesScroll
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.round(30 * dock.liveScaleFactor)
                    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                    ScrollBar.vertical.policy: ScrollBar.AlwaysOff

                    WheelHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: function(evento) {
                            var flick = categoriesScroll.contentItem
                            if (!flick || flick.contentWidth <= flick.width) {
                                return
                            }
                            var delta = evento.pixelDelta.x !== 0 ? evento.pixelDelta.x
                                      : (evento.pixelDelta.y !== 0 ? evento.pixelDelta.y
                                      : (evento.angleDelta.x !== 0 ? (evento.angleDelta.x / 120) * 80
                                      : (evento.angleDelta.y / 120) * 80))
                            if (delta === 0) return
                            var maxX = Math.max(0, flick.contentWidth - flick.width)
                            flick.contentX = Math.max(0, Math.min(maxX, flick.contentX - delta))
                            evento.accepted = true
                        }
                    }

                    Row {
                        spacing: 7 * dock.liveScaleFactor

                        Repeater {
                            model: appMenuWin.categoriesList

                            delegate: ItemDelegate {
                                height: Math.round(28 * dock.liveScaleFactor)
                                leftPadding: Math.round(12 * dock.liveScaleFactor)
                                rightPadding: Math.round(12 * dock.liveScaleFactor)
                                topPadding: 0
                                bottomPadding: 0
                                highlighted: appMenuWin.selectedCategory === modelData.id

                                background: Rectangle {
                                    radius: height / 2
                                    color: highlighted
                                           ? appMenuWin.menuActivePillBg
                                           : (parent.hovered ? appMenuWin.menuSurfaceHover : appMenuWin.menuSurfaceTint)
                                    border.color: highlighted
                                           ? appMenuWin.menuBorder
                                           : appMenuWin.menuSubtleBorder
                                    border.width: 1
                                    Behavior on color { ColorAnimation { duration: 120 } }
                                }

                                contentItem: Text {
                                    text: modelData.label
                                    color: highlighted ? appMenuWin.menuTextPrimary : appMenuWin.menuTextSecondary
                                    font.pixelSize: 12 * dock.liveScaleFactor
                                    font.weight: highlighted ? Font.DemiBold : Font.Medium
                                    verticalAlignment: Text.AlignVCenter
                                    horizontalAlignment: Text.AlignHCenter
                                }

                                onClicked: {
                                    appMenuWin.selectedCategory = modelData.id
                                    searchInput.text = ""
                                }
                            }
                        }
                    }
                }

                // 2.5 BANNER INFORMATIVO NA ABA "OCULTOS"
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: Math.round(34 * dock.liveScaleFactor)
                    radius: Math.round(12 * dock.liveScaleFactor)
                    color: appMenuWin.menuSurfaceTint
                    border.color: appMenuWin.menuSubtleBorder
                    border.width: 1
                    visible: appMenuWin.selectedCategory === "hidden"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12 * dock.liveScaleFactor
                        anchors.rightMargin: 10 * dock.liveScaleFactor
                        spacing: 8 * dock.liveScaleFactor

                        Kirigami.Icon {
                            source: "view-hidden"
                            implicitWidth: 15 * dock.liveScaleFactor
                            implicitHeight: 15 * dock.liveScaleFactor
                            color: "#FFAAAA"
                        }

                        Text {
                            text: qsTr("Estes aplicativos estão ocultos da tela inicial do lançador.")
                            color: appMenuWin.menuTextPrimary
                            font.pixelSize: 12 * dock.liveScaleFactor
                            opacity: 0.85
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }

                        Button {
                            text: qsTr("Restaurar Todos")
                            visible: appMenuWin.hiddenAppsCount > 0
                            onClicked: appMenuWin.restoreAllHiddenApps()

                            contentItem: Text {
                                text: parent.text
                                color: "#66FF88"
                                font.pixelSize: 11 * dock.liveScaleFactor
                                font.bold: true
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }

                            background: Rectangle {
                                implicitHeight: 22 * dock.liveScaleFactor
                                radius: height / 2
                                color: parent.hovered ? Qt.rgba(0.2, 0.7, 0.4, 0.35) : Qt.rgba(1, 1, 1, 0.10)
                                border.color: parent.hovered ? Qt.rgba(0.2, 0.7, 0.4, 0.7) : Qt.rgba(1, 1, 1, 0.20)
                                border.width: 1
                            }
                        }
                    }
                }

                // 3. SEÇÃO "SUGERIDOS" (macOS Tahoe — ícones grandes em destaque no topo!)
                ColumnLayout {
                    visible: appMenuWin.showSuggestedSection
                    Layout.fillWidth: true
                    spacing: 6 * dock.liveScaleFactor

                    Text {
                        text: qsTr("Sugeridos")
                        color: appMenuWin.menuTextSecondary
                        font.pixelSize: 11.5 * dock.liveScaleFactor
                        font.weight: Font.DemiBold
                        Layout.leftMargin: 4 * dock.liveScaleFactor
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6 * dock.liveScaleFactor

                        Repeater {
                            model: appMenuWin.mostUsedApps
                            delegate: Rectangle {
                                id: sugTile
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.maximumWidth: Math.round(138 * dock.liveScaleFactor)
                                Layout.preferredHeight: Math.round(86 * dock.liveScaleFactor)
                                radius: Math.round(16 * dock.liveScaleFactor)
                                color: sugMa.containsMouse ? appMenuWin.menuSurfaceHover : "transparent"
                                border.color: sugMa.containsMouse ? appMenuWin.menuSubtleBorder : "transparent"
                                border.width: 1
                                Behavior on color { ColorAnimation { duration: 130 } }

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 6 * dock.liveScaleFactor
                                    spacing: 5 * dock.liveScaleFactor

                                    Kirigami.Icon {
                                        source: sugTile.modelData.icon || "application-x-executable"
                                        Layout.alignment: Qt.AlignHCenter
                                        implicitWidth: Math.round(48 * dock.liveScaleFactor)
                                        implicitHeight: implicitWidth
                                        roundToIconSize: false
                                        smooth: true
                                        scale: sugMa.containsMouse ? 1.07 : 1.0
                                        Behavior on scale {
                                            NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                                        }
                                    }

                                    Text {
                                        text: String(sugTile.modelData.name || "")
                                        color: appMenuWin.menuTextPrimary
                                        font.pixelSize: 11.5 * dock.liveScaleFactor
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
                                                name: sugTile.modelData.name,
                                                icon: sugTile.modelData.icon,
                                                cmd: sugTile.modelData.cmd,
                                                comment: sugTile.modelData.comment || "",
                                                isHidden: false
                                            })
                                        } else {
                                            taskBackend.launchApp(String(sugTile.modelData.cmd || ""))
                                            appMenuWin.closeMenu()
                                        }
                                    }
                                }
                            }
                        }

                        Item { Layout.fillWidth: true }
                    }

                    // Divisória fina Liquid Glass entre "Sugeridos" e "Aplicativos"
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.topMargin: 2 * dock.liveScaleFactor
                        height: 1
                        color: appMenuWin.menuSubtleBorder
                    }
                }

                // Cabeçalho discreto da lista principal ("Aplicativos" + contagem)
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4 * dock.liveScaleFactor
                    Layout.rightMargin: 4 * dock.liveScaleFactor
                    visible: filteredAppsModel.count > 0

                    Text {
                        text: appMenuWin.searchText.trim().length > 0
                              ? qsTr("Resultados")
                              : (appMenuWin.selectedCategory === "hidden"
                                 ? qsTr("Aplicativos Ocultos")
                                 : qsTr("Aplicativos"))
                        color: appMenuWin.menuTextSecondary
                        font.pixelSize: 11.5 * dock.liveScaleFactor
                        font.weight: Font.DemiBold
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        text: filteredAppsModel.count === 1
                              ? qsTr("1 aplicativo")
                              : qsTr("%1 aplicativos").arg(filteredAppsModel.count)
                        color: appMenuWin.menuTextSecondary
                        opacity: 0.72
                        font.pixelSize: 11 * dock.liveScaleFactor
                    }
                }

                // 4. CONTEÚDO PRINCIPAL: GRADE TAHOE OU LISTA TAHOE
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: "transparent"
                    clip: true

                    // ---- MODO GRADE (macOS Tahoe 5 colunas espaçosas) ----
                    GridView {
                        id: macAppsGrid
                        anchors.fill: parent
                        anchors.margins: 2 * dock.liveScaleFactor
                        visible: appMenuWin.viewMode === "grid"

                        readonly property int iconPx: Math.round(Math.min(72, Math.max(48, dock.liveAppMenuIconSize * 0.76)) * dock.liveScaleFactor)
                        readonly property int colMinWidth: iconPx + Math.round(64 * dock.liveScaleFactor)
                        readonly property int dynamicCols: Math.max(4, Math.min(7, Math.floor(width / colMinWidth)))
                        cellWidth: Math.floor(width / dynamicCols)
                        cellHeight: iconPx + Math.round(46 * dock.liveScaleFactor)
                        model: filteredAppsModel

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
                                var lim = macAppsGrid.maxContentY()
                                if (lim <= 0) {
                                    macAppsGrid.scrollVelocity = 0
                                    return
                                }
                                var nextY = macAppsGrid.contentY + macAppsGrid.scrollVelocity * dt
                                if (nextY <= 0) {
                                    macAppsGrid.contentY = 0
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
                            return Math.max(0, contentHeight - height)
                        }

                        function cancelSmoothScroll() {
                            scrollVelocity = 0
                            wheelBoost = 1.0
                            wheelScrolling = false
                        }

                        function applyTouchMomentum(stepPx, isDiscreteWheel) {
                            var lim = maxContentY()
                            if (lim <= 0 || stepPx === 0) return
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
                                contentY = Math.max(0, Math.min(lim, contentY + instantMove))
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
                                if (macAppsGrid.maxContentY() <= 0) return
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

                        ScrollBar.vertical: ScrollBar {
                            policy: ScrollBar.AsNeeded
                            width: 5 * dock.liveScaleFactor

                            contentItem: Rectangle {
                                implicitWidth: 5 * dock.liveScaleFactor
                                radius: width / 2
                                color: appMenuWin.isLightTheme
                                       ? Qt.rgba(0, 0, 0, parent.parent.active ? 0.36 : 0.16)
                                       : Qt.rgba(1, 1, 1, parent.parent.active ? 0.42 : 0.18)
                                Behavior on color { ColorAnimation { duration: 180 } }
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
                                radius: Math.round(16 * dock.liveScaleFactor)
                                color: appDelegate.isKeyboardSelected
                                       ? Qt.rgba(dock.accentIdle.r, dock.accentIdle.g, dock.accentIdle.b, appMenuWin.isLightTheme ? 0.18 : 0.24)
                                       : (appDelegate.itemHovered ? appMenuWin.menuSurfaceHover : "transparent")
                                border.color: appDelegate.isKeyboardSelected
                                       ? dock.accentFocus
                                       : (appDelegate.itemHovered ? appMenuWin.menuSubtleBorder : "transparent")
                                border.width: 1

                                Behavior on color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
                                Behavior on border.color { ColorAnimation { duration: 130; easing.type: Easing.OutCubic } }
                            }

                            HoverHandler {
                                id: hoverHandler
                            }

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
                                anchors.margins: 6 * dock.liveScaleFactor
                                spacing: 5 * dock.liveScaleFactor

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
                                        scale: appDelegate.itemHighlighted ? 1.07 : 1.0
                                        Behavior on scale {
                                            NumberAnimation {
                                                duration: 160
                                                easing.type: Easing.OutCubic
                                            }
                                        }
                                    }

                                    // Selo discreto indicando app já fixado na dock
                                    Rectangle {
                                        visible: appMenuWin.isCmdPinnedFast(model.cmd)
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        anchors.margins: -2
                                        width: Math.round(13 * dock.liveScaleFactor)
                                        height: width
                                        radius: width / 2
                                        color: dock.accentFocus
                                        border.color: appMenuWin.isLightTheme ? "#FFFFFF" : "#12141A"
                                        border.width: 1.5
                                        z: 5

                                        Kirigami.Icon {
                                            anchors.centerIn: parent
                                            source: "pin-symbolic"
                                            implicitWidth: Math.round(7.5 * dock.liveScaleFactor)
                                            implicitHeight: implicitWidth
                                            isMask: true
                                            color: "#12141A"
                                        }
                                    }
                                }

                                Text {
                                    text: model.name
                                    color: appMenuWin.menuTextPrimary
                                    font.pixelSize: 12 * dock.liveScaleFactor
                                    font.weight: Font.Medium
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignHCenter
                                    opacity: appDelegate.itemHighlighted ? 1.0 : 0.92
                                }
                            }

                            // Botão rápido de ocultar / restaurar ao passar o mouse
                            Rectangle {
                                id: quickActionButton
                                width: Math.round(20 * dock.liveScaleFactor)
                                height: width
                                radius: width / 2
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.topMargin: 6 * dock.liveScaleFactor
                                anchors.rightMargin: 6 * dock.liveScaleFactor
                                z: 20
                                visible: appDelegate.itemHovered
                                scale: actionHover.hovered ? 1.12 : 1.0
                                opacity: appDelegate.itemHovered ? 1.0 : 0.0

                                color: appDelegate.isHidden
                                       ? (actionHover.hovered ? Qt.rgba(0.2, 0.8, 0.4, 0.9) : Qt.rgba(0.2, 0.7, 0.4, 0.6))
                                       : (actionHover.hovered ? Qt.rgba(0.9, 0.25, 0.25, 0.9) : Qt.rgba(1, 1, 1, 0.22))
                                border.color: Qt.rgba(1, 1, 1, 0.36)
                                border.width: 1

                                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: 140 } }

                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    implicitWidth: Math.round(11 * dock.liveScaleFactor)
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

                                ToolTip.visible: actionHover.hovered
                                ToolTip.delay: 300
                                ToolTip.text: appDelegate.isHidden ? qsTr("Restaurar para a tela inicial") : qsTr("Ocultar da tela inicial")
                            }
                        }
                    }

                    // ---- MODO LISTA (macOS Tahoe Apps List View) ----
                    ListView {
                        id: tahoeAppsList
                        anchors.fill: parent
                        anchors.margins: 2 * dock.liveScaleFactor
                        visible: appMenuWin.viewMode === "list"
                        model: filteredAppsModel
                        spacing: 3 * dock.liveScaleFactor
                        reuseItems: true
                        clip: true

                        ScrollBar.vertical: ScrollBar {
                            policy: ScrollBar.AsNeeded
                            width: 5 * dock.liveScaleFactor

                            contentItem: Rectangle {
                                implicitWidth: 5 * dock.liveScaleFactor
                                radius: width / 2
                                color: appMenuWin.isLightTheme
                                       ? Qt.rgba(0, 0, 0, parent.parent.active ? 0.36 : 0.16)
                                       : Qt.rgba(1, 1, 1, parent.parent.active ? 0.42 : 0.18)
                            }
                        }

                        delegate: Rectangle {
                            id: listRow
                            width: tahoeAppsList.width - Math.round(8 * dock.liveScaleFactor)
                            height: Math.round(48 * dock.liveScaleFactor)
                            radius: Math.round(12 * dock.liveScaleFactor)

                            readonly property bool isHidden: appMenuWin.isAppHiddenFields(model.name, model.cmd)
                            readonly property bool isKeyboardSelected: appMenuWin.keyboardIndex === index
                            readonly property bool rowHovered: listRowHover.hovered || listHideHover.hovered

                            color: isKeyboardSelected
                                   ? Qt.rgba(dock.accentIdle.r, dock.accentIdle.g, dock.accentIdle.b, appMenuWin.isLightTheme ? 0.18 : 0.24)
                                   : (rowHovered ? appMenuWin.menuSurfaceHover : "transparent")
                            border.color: isKeyboardSelected
                                   ? dock.accentFocus
                                   : (rowHovered ? appMenuWin.menuSubtleBorder : "transparent")
                            border.width: 1
                            Behavior on color { ColorAnimation { duration: 120 } }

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
                                spacing: 12 * dock.liveScaleFactor

                                Kirigami.Icon {
                                    source: model.icon
                                    implicitWidth: Math.round(32 * dock.liveScaleFactor)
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
                                        font.pixelSize: 13.5 * dock.liveScaleFactor
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: model.comment || ""
                                        visible: text.length > 0
                                        color: appMenuWin.menuTextSecondary
                                        font.pixelSize: 11 * dock.liveScaleFactor
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }
                                }

                                // Etiqueta discreta "Fixado"
                                Rectangle {
                                    visible: appMenuWin.isCmdPinnedFast(model.cmd)
                                    implicitWidth: pinnedLbl.implicitWidth + 12
                                    implicitHeight: Math.round(20 * dock.liveScaleFactor)
                                    radius: implicitHeight / 2
                                    color: Qt.rgba(dock.accentIdle.r, dock.accentIdle.g, dock.accentIdle.b, 0.22)
                                    border.color: Qt.rgba(dock.accentFocus.r, dock.accentFocus.g, dock.accentFocus.b, 0.45)
                                    border.width: 1

                                    Text {
                                        id: pinnedLbl
                                        anchors.centerIn: parent
                                        text: qsTr("Na Dock")
                                        color: appMenuWin.isLightTheme ? appMenuWin.menuTextPrimary : dock.accentFocus
                                        font.pixelSize: 10 * dock.liveScaleFactor
                                        font.weight: Font.DemiBold
                                    }
                                }

                                Rectangle {
                                    width: Math.round(22 * dock.liveScaleFactor)
                                    height: width
                                    radius: width / 2
                                    visible: listRow.rowHovered
                                    color: listRow.isHidden
                                           ? (listHideHover.hovered ? Qt.rgba(0.2, 0.8, 0.4, 0.85) : Qt.rgba(0.2, 0.7, 0.4, 0.55))
                                           : (listHideHover.hovered ? Qt.rgba(0.9, 0.25, 0.25, 0.85) : appMenuWin.menuSurfaceTint)

                                    Kirigami.Icon {
                                        anchors.centerIn: parent
                                        implicitWidth: Math.round(12 * dock.liveScaleFactor)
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
                        font.pixelSize: 14 * dock.liveScaleFactor
                        visible: filteredAppsModel.count === 0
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

            // Menu de Contexto Flutuante para Aplicativos (Liquid Glass)
            Rectangle {
                id: appContextMenu
                z: 300
                width: Math.round(220 * dock.liveScaleFactor)
                implicitHeight: ctxMenuCol.implicitHeight + Math.round(16 * dock.liveScaleFactor)
                radius: Math.round(14 * dock.liveScaleFactor)
                color: appMenuWin.isLightTheme ? Qt.rgba(0.96, 0.97, 0.99, 0.96) : Qt.rgba(0.10, 0.12, 0.16, 0.96)
                border.color: appMenuWin.menuBorder
                border.width: 1
                clip: true
                visible: opacity > 0.01
                opacity: opened ? 1.0 : 0.0
                scale: opened ? 1.0 : 0.90
                transformOrigin: Item.TopLeft

                Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                property bool opened: false
                property var targetApp: ({})

                function openAt(px, py, app) {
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
                    spacing: 4 * dock.liveScaleFactor

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8 * dock.liveScaleFactor

                        Kirigami.Icon {
                            source: appContextMenu.targetApp ? (appContextMenu.targetApp.icon || "application-x-executable") : ""
                            implicitWidth: 20 * dock.liveScaleFactor
                            implicitHeight: 20 * dock.liveScaleFactor
                        }

                        Text {
                            text: appContextMenu.targetApp ? (appContextMenu.targetApp.name || "") : ""
                            color: appMenuWin.menuTextPrimary
                            font.pixelSize: 13 * dock.liveScaleFactor
                            font.bold: true
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 1
                        color: appMenuWin.menuSubtleBorder
                    }

                    ItemDelegate {
                        Layout.fillWidth: true
                        implicitHeight: 28 * dock.liveScaleFactor
                        padding: 6 * dock.liveScaleFactor

                        background: Rectangle {
                            radius: 8 * dock.liveScaleFactor
                            color: parent.hovered ? appMenuWin.menuSurfaceHover : "transparent"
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
                            color: parent.hovered ? appMenuWin.menuSurfaceHover : "transparent"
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

            // ================= PEGAS DISCRETAS DE REDIMENSIONAMENTO (mantém centralizado!) =================
            MouseArea {
                width: 10 * dock.liveScaleFactor
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                anchors.topMargin: 28 * dock.liveScaleFactor
                anchors.bottomMargin: 28 * dock.liveScaleFactor
                cursorShape: Qt.SizeHorCursor
                z: 101

                property real dragStartX: 0
                property real startWidth: 0

                onPressed: (mouse) => {
                    dragStartX = mouse.x
                    startWidth = appMenuWin.userMenuWidth
                }
                onPositionChanged: (mouse) => {
                    if (pressed) {
                        var dx = (mouse.x - dragStartX) * 2
                        var minW = Math.round(540 * dock.liveScaleFactor)
                        var maxW = Math.round((dock.screen ? dock.screen.width * 0.88 : 1200))
                        appMenuWin.userMenuWidth = Math.max(minW, Math.min(maxW, startWidth + dx))
                        appMenuWin.repositionCenteredTahoe()
                    }
                }
                onReleased: appMenuWin.saveUserSize()
            }

            MouseArea {
                width: 10 * dock.liveScaleFactor
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.topMargin: 28 * dock.liveScaleFactor
                anchors.bottomMargin: 28 * dock.liveScaleFactor
                cursorShape: Qt.SizeHorCursor
                z: 101

                property real dragStartX: 0
                property real startWidth: 0

                onPressed: (mouse) => {
                    dragStartX = mouse.x
                    startWidth = appMenuWin.userMenuWidth
                }
                onPositionChanged: (mouse) => {
                    if (pressed) {
                        var dx = (dragStartX - mouse.x) * 2
                        var minW = Math.round(540 * dock.liveScaleFactor)
                        var maxW = Math.round((dock.screen ? dock.screen.width * 0.88 : 1200))
                        appMenuWin.userMenuWidth = Math.max(minW, Math.min(maxW, startWidth + dx))
                        appMenuWin.repositionCenteredTahoe()
                    }
                }
                onReleased: appMenuWin.saveUserSize()
            }

            MouseArea {
                width: 24 * dock.liveScaleFactor
                height: 24 * dock.liveScaleFactor
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                cursorShape: Qt.SizeFDiagCursor
                z: 101

                property real dragStartX: 0
                property real dragStartY: 0
                property real startWidth: 0
                property real startHeight: 0

                onPressed: (mouse) => {
                    dragStartX = mouse.x
                    dragStartY = mouse.y
                    startWidth = appMenuWin.userMenuWidth
                    startHeight = appMenuWin.userMenuHeight
                }
                onPositionChanged: (mouse) => {
                    if (pressed) {
                        var dx = (mouse.x - dragStartX) * 2
                        var dy = mouse.y - dragStartY
                        var minW = Math.round(540 * dock.liveScaleFactor)
                        var minH = Math.round(380 * dock.liveScaleFactor)
                        var maxW = Math.round((dock.screen ? dock.screen.width * 0.88 : 1200))
                        var maxH = Math.round((dock.screen ? dock.screen.height * 0.82 : 820))
                        appMenuWin.userMenuWidth = Math.max(minW, Math.min(maxW, startWidth + dx))
                        appMenuWin.userMenuHeight = Math.max(minH, Math.min(maxH, startHeight + dy))
                        appMenuWin.repositionCenteredTahoe()
                    }
                }
                onReleased: appMenuWin.saveUserSize()
            }
        }
    }
}
