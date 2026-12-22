import QtQuick
import QtQuick.Dialogs

// Gerencia os Loaders preguiçosos de janelas auxiliares, pickers e seus timers de descarga.
Item {
    id: popupsRoot
    visible: false

    required property var dockRoot

    property var _pendingIconCtxArgs: null
    readonly property var iconContextMenu: iconContextMenuLoader.item

    property var _pendingAppMenuArgs: null
    readonly property var appMenuWindow: appMenuLoader.item

    property var _pendingStackArgs: null
    property var _pendingPreviewArgs: null

    readonly property var widgetPickerWindow: widgetPickerLoader.item
    readonly property var settingsWin: settingsWinLoader.item

    readonly property bool isWindowPreviewOpen: Boolean(windowPreviewLoader.active && windowPreviewLoader.item && windowPreviewLoader.item.visible)
    readonly property bool isFolderStackOpen: Boolean(folderStackLoader.active && folderStackLoader.item && folderStackLoader.item.visible)
    readonly property bool isWidgetPickerOpen: Boolean(widgetPickerWindow && widgetPickerWindow.visible)
    readonly property bool isAppMenuOpen: Boolean(appMenuWindow && (appMenuWindow.visible || appMenuWindow.menuOpen))

    onIsAppMenuOpenChanged: {
        if (isAppMenuOpen) {
            dockRoot.closeTaskbarPopups()
            dockRoot.dockAutoHideLatched = false
            dockRoot.autoHideDockTimer.stop()
            dockRoot.dockRetracted = false
            dockRoot.updateZone()
        } else {
            if (dockRoot.liveBehaviorAutoHide) {
                dockRoot.restartAutoHideTimer()
            }
            dockRoot.applyDockRetractedState()
        }
    }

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

    function showMinimizedWindowContextMenu(anchorItem, data) {
        hideWindowPreviewImmediate()
        iconContextMenuUnloadTimer.stop()
        if (folderStackLoader.active && folderStackLoader.item && folderStackLoader.item.visible) {
            folderStackLoader.item.closeStack()
        }
        if (iconContextMenuLoader.active && iconContextMenuLoader.item) {
            iconContextMenuLoader.item.openForMinimizedWindow(anchorItem, data)
            return
        }
        _pendingIconCtxArgs = { kind: "minimized", anchorItem: anchorItem, data: data }
        iconContextMenuLoader.active = true
    }

    function handleBuiltinWidgetCommand(cmd) {
        const c = String(cmd || "")
        if (c === "__separator__" || c === "separator") {
            return true
        }
        if (c === "agildodock://media" || c === "plasma-browser-integration") {
            if (topBarLoader.active && topBarLoader.item && typeof topBarLoader.item.toggleMediaPopup === "function") {
                topBarLoader.item.toggleMediaPopup()
            } else if (typeof topBarBackend !== "undefined" && topBarBackend) {
                topBarBackend.mediaPlayPause()
            }
            return true
        }
        if (c === "agildodock://clock") {
            if (topBarLoader.active && topBarLoader.item && typeof topBarLoader.item.toggleCalendar === "function") {
                topBarLoader.item.toggleCalendar(null)
            } else if (typeof topBarBackend !== "undefined" && topBarBackend) {
                topBarBackend.openSystemSettings("kcm_clock")
            }
            return true
        }
        if (c === "agildodock://volume") {
            if (typeof topBarBackend !== "undefined" && topBarBackend) {
                topBarBackend.openSystemSettings("kcm_pulseaudio")
            }
            return true
        }
        if (c === "agildodock://sysmon") {
            if (typeof topBarBackend !== "undefined" && topBarBackend) {
                topBarBackend.openSystemMonitor()
            }
            return true
        }
        if (c === "agildodock://search") {
            if (typeof topBarBackend !== "undefined" && topBarBackend) {
                topBarBackend.openSearch()
            }
            return true
        }
        return false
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

    function showWindowPreview(anchorItem, cmd, name, icon) {
        if (!dockRoot.liveShowWindowPreviews || dockRoot.dockRetracted || dockRoot.dockContextMenuOpen || isAppMenuOpen) {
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
        _pendingPreviewArgs = null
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

    function openWidgetPickerGlobal() {
        widgetPickerUnloadTimer.stop()
        if (!widgetPickerLoader.active) {
            widgetPickerLoader.active = true
        } else if (widgetPickerLoader.item) {
            widgetPickerLoader.item.openPicker()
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
                return
            }
            if ((Date.now() - appMenuLoader.item.lastClosedAtMs) < 350) {
                return
            }
            dockRoot.dockAutoHideLatched = false
            dockRoot.autoHideDockTimer.stop()
            dockRoot.dockRetracted = false
            dockRoot.updateZone()
            appMenuLoader.item.openMenu(anchorItem, globalX, globalY)
            return
        }
        dockRoot.dockAutoHideLatched = false
        dockRoot.autoHideDockTimer.stop()
        dockRoot.dockRetracted = false
        dockRoot.updateZone()
        _pendingAppMenuArgs = { anchorItem: anchorItem, globalX: globalX, globalY: globalY }
        appMenuLoader.active = true
    }

    function closePopupsForFullscreen() {
        hideWindowPreviewImmediate()
        dockRoot.closeTaskbarPopups()
        if (iconContextMenu && iconContextMenu.visible) {
            iconContextMenu.closeMenu()
        }
        if (folderStackLoader.active && folderStackLoader.item && folderStackLoader.item.visible) {
            folderStackLoader.item.closeStack()
        }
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
            dock: popupsRoot.dockRoot
            onVisibleChanged: {
                if (visible) iconContextMenuUnloadTimer.stop()
                else iconContextMenuUnloadTimer.restart()
            }
        }
        onLoaded: {
            if (item && popupsRoot._pendingIconCtxArgs) {
                const a = popupsRoot._pendingIconCtxArgs
                popupsRoot._pendingIconCtxArgs = null
                if (a.kind === "icon") {
                    item.openForIcon(a.anchorItem, a.data)
                } else if (a.kind === "minimized") {
                    item.openForMinimizedWindow(a.anchorItem, a.data)
                } else if (a.kind === "surface") {
                    item.openForSurface(a.anchorItem, a.globalX, a.globalY)
                }
            }
        }
    }

    Timer {
        id: appMenuUnloadTimer
        interval: 60000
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
            dock: popupsRoot.dockRoot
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
            if (item && popupsRoot._pendingAppMenuArgs) {
                const a = popupsRoot._pendingAppMenuArgs
                popupsRoot._pendingAppMenuArgs = null
                item.openMenu(a.anchorItem, a.globalX, a.globalY)
            }
        }
    }

    Loader {
        id: topBarLoader
        // Só instancia e mapeia a Barra Superior após loadInitialState() carregar estilo,
        // tema, monitor e opções de desvio — evita piscada no boot com o estilo default (0).
        active: popupsRoot.dockRoot.settingsApplied && popupsRoot.dockRoot.liveTopBarEnabled && typeof topBarBackend !== "undefined" && topBarBackend !== null
        sourceComponent: DockTopBarWindow {
            dock: popupsRoot.dockRoot
        }
    }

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
            dock: popupsRoot.dockRoot
            onVisibleChanged: {
                if (visible) {
                    folderStackUnloadTimer.stop()
                    popupsRoot.dockRoot.dockAutoHideLatched = false
                    popupsRoot.dockRoot.autoHideDockTimer.stop()
                    popupsRoot.dockRoot.dockRetracted = false
                    popupsRoot.dockRoot.updateZone()
                } else {
                    folderStackUnloadTimer.restart()
                    if (popupsRoot.dockRoot.liveBehaviorAutoHide) {
                        popupsRoot.dockRoot.restartAutoHideTimer()
                    }
                    popupsRoot.dockRoot.applyDockRetractedState()
                }
            }
        }
        onLoaded: {
            if (item && popupsRoot._pendingStackArgs) {
                const a = popupsRoot._pendingStackArgs
                popupsRoot._pendingStackArgs = null
                item.openForIcon(a.anchor, a.title, a.cmd, a.iconName)
            }
        }
    }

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
            dock: popupsRoot.dockRoot
            onVisibleChanged: {
                if (visible) {
                    windowPreviewUnloadTimer.stop()
                    popupsRoot.dockRoot.dockAutoHideLatched = false
                    popupsRoot.dockRoot.autoHideDockTimer.stop()
                    popupsRoot.dockRoot.dockRetracted = false
                } else {
                    windowPreviewUnloadTimer.restart()
                    if (popupsRoot.dockRoot.liveBehaviorAutoHide && !popupsRoot.dockRoot.dockHovered) {
                        popupsRoot.dockRoot.restartAutoHideTimer()
                    }
                    popupsRoot.dockRoot.applyDockRetractedState()
                }
            }
        }
        onLoaded: {
            if (item && popupsRoot._pendingPreviewArgs) {
                const p = popupsRoot._pendingPreviewArgs
                popupsRoot._pendingPreviewArgs = null
                if (popupsRoot.dockRoot.dockHovered && !popupsRoot.dockRoot.dockRetracted
                        && popupsRoot.dockRoot.liveShowWindowPreviews) {
                    item.openForApp(p.anchor, p.cmd, p.name, p.icon)
                }
            }
        }
    }

    Connections {
        target: popupsRoot.dockRoot
        function onDockHoveredChanged() {
            if (!popupsRoot.dockRoot.dockHovered && popupsRoot.isWindowPreviewOpen
                    && (!windowPreviewLoader.item || !windowPreviewLoader.item.popupHovered)) {
                popupsRoot.scheduleWindowPreviewHide()
            }
        }
        function onTaskbarTrayHoveredChanged() {
            if (popupsRoot.dockRoot.taskbarTrayHovered && popupsRoot.isWindowPreviewOpen) {
                popupsRoot.hideWindowPreviewImmediate()
            }
        }
        function onIsTaskbarPopupOpenChanged() {
            if (popupsRoot.dockRoot.isTaskbarPopupOpen && popupsRoot.isWindowPreviewOpen) {
                popupsRoot.hideWindowPreviewImmediate()
            }
        }
    }

    Loader {
        id: widgetPickerLoader
        active: false
        sourceComponent: DockWidgetPickerWindow {
            dock: popupsRoot.dockRoot
        }
        onLoaded: {
            if (item) {
                item.openPicker()
            }
        }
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
            dock: popupsRoot.dockRoot
            onVisibleChanged: {
                if (visible) {
                    settingsUnloadTimer.stop()
                    popupsRoot.dockRoot.dockAutoHideLatched = false
                    popupsRoot.dockRoot.autoHideDockTimer.stop()
                    popupsRoot.dockRoot.dockRetracted = false
                    popupsRoot.dockRoot.updateZone()
                    Qt.callLater(popupsRoot.dockRoot.applyPointerInputMaskNow)
                } else {
                    settingsUnloadTimer.restart()
                    if (popupsRoot.dockRoot.liveBehaviorAutoHide) {
                        popupsRoot.dockRoot.restartAutoHideTimer()
                    }
                    popupsRoot.dockRoot.applyDockRetractedState()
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

    Connections {
        target: widgetPickerWindow
        function onVisibleChanged() {
            if (widgetPickerWindow && widgetPickerWindow.visible) {
                widgetPickerUnloadTimer.stop()
                popupsRoot.dockRoot.dockAutoHideLatched = false
                popupsRoot.dockRoot.autoHideDockTimer.stop()
                popupsRoot.dockRoot.dockRetracted = false
                popupsRoot.dockRoot.updateZone()
            } else {
                widgetPickerUnloadTimer.restart()
                if (popupsRoot.dockRoot.liveBehaviorAutoHide) {
                    popupsRoot.dockRoot.restartAutoHideTimer()
                }
                popupsRoot.dockRoot.applyDockRetractedState()
            }
        }
    }

    Connections {
        target: appMenuWindow
        function onVisibleChanged() {
            if (popupsRoot.isAppMenuOpen) {
                popupsRoot.dockRoot.dockAutoHideLatched = false
                popupsRoot.dockRoot.autoHideDockTimer.stop()
                popupsRoot.dockRoot.dockRetracted = false
                popupsRoot.dockRoot.updateZone()
            } else {
                if (popupsRoot.dockRoot.liveBehaviorAutoHide) {
                    popupsRoot.dockRoot.restartAutoHideTimer()
                }
                popupsRoot.dockRoot.applyDockRetractedState()
            }
        }
        function onMenuOpenChanged() {
            if (popupsRoot.isAppMenuOpen) {
                popupsRoot.dockRoot.dockAutoHideLatched = false
                popupsRoot.dockRoot.autoHideDockTimer.stop()
                popupsRoot.dockRoot.dockRetracted = false
                popupsRoot.dockRoot.updateZone()
            } else {
                if (popupsRoot.dockRoot.liveBehaviorAutoHide) {
                    popupsRoot.dockRoot.restartAutoHideTimer()
                }
                popupsRoot.dockRoot.applyDockRetractedState()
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
        onAccepted: popupsRoot.dockRoot.addPinnedAppFromDesktopUrl(selectedFile.toString())
    }

    FileDialog {
        id: systemShortcutPicker
        title: qsTr("Escolher atalho do sistema")
        nameFilters: [
            qsTr("Atalhos de aplicação (*.desktop)"),
            qsTr("Todos os ficheiros (*)")
        ]
        fileMode: FileDialog.OpenFile
        onAccepted: popupsRoot.dockRoot.addWidgetShortcutFromDesktopUrl(selectedFile.toString())
    }

    FolderDialog {
        id: folderStackPicker
        title: qsTr("Escolher pasta para adicionar como pilha na doca")
        onAccepted: popupsRoot.dockRoot.addFolderStackFromUrl(selectedFolder.toString())
    }
}
