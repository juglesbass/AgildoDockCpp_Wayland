import QtQuick

// Componente encarregado do armazenamento, manipulação e persistência dos modelos da doca.
QtObject {
    id: storeRoot

    required property var dockRoot
    readonly property var dockSettings: (dockRoot && dockRoot.appSettings) ? dockRoot.appSettings : null

    // Modelos — ícone e rótulo fiéis ao lançador "Apps" do macOS Tahoe
    readonly property ListModel launcherModel: ListModel {
        ListElement {
            name: qsTr("Aplicativos")
            icon: "qrc:/icons/tahoe-apps.svg"
            cmd: "agildodock:launcher"
            isLauncher: true
        }
    }
    readonly property ListModel appModel: ListModel {}
    readonly property ListModel dynamicModel: ListModel {}
    readonly property ListModel minimizedModel: ListModel {}
    readonly property ListModel systemModel: ListModel {
        onCountChanged: storeRoot.recountSystemSections()
    }

    property int activeDynamicCount: 0
    property int activeMinimizedCount: 0
    property int systemPreMinCount: 0
    property int systemTrashCount: 0

    function isTrashSystemEntry(item) {
        if (!item) return false
        return item.isTrash === true
            || item.icon === "user-trash"
            || item.icon === "user-trash-full"
            || (item.cmd !== undefined && String(item.cmd).indexOf("trash:/") >= 0)
    }

    function recountSystemSections() {
        let pre = 0
        let tr = 0
        for (let i = 0; i < systemModel.count; i++) {
            const row = systemModel.get(i)
            if (isTrashSystemEntry(row)) {
                tr++
            } else {
                pre++
            }
        }
        systemPreMinCount = pre
        systemTrashCount = tr
    }

    function systemPreRank(sysIndex) {
        let rank = 0
        const limit = Math.min(sysIndex, systemModel.count)
        for (let i = 0; i < limit; i++) {
            if (!isTrashSystemEntry(systemModel.get(i))) {
                rank++
            }
        }
        return rank
    }

    function systemTrashRank(sysIndex) {
        let rank = 0
        const limit = Math.min(sysIndex, systemModel.count)
        for (let i = 0; i < limit; i++) {
            if (isTrashSystemEntry(systemModel.get(i))) {
                rank++
            }
        }
        return rank
    }

    function recountActiveDynamic() {
        let c = 0
        for (let i = 0; i < dynamicModel.count; i++) {
            const row = dynamicModel.get(i)
            if (row && row.removing !== true) {
                c++
            }
        }
        activeDynamicCount = c
    }

    function recountActiveMinimized() {
        let c = 0
        for (let i = 0; i < minimizedModel.count; i++) {
            const row = minimizedModel.get(i)
            if (row && row.removing !== true) {
                c++
            }
        }
        activeMinimizedCount = c
    }

    // Ponto de acoplamento único e explícito para a física e layout
    readonly property int totalItemsCount: launcherModel.count + appModel.count + activeDynamicCount + activeMinimizedCount + systemModel.count

    // Timers de manutenção dos modelos
    property var ghostClearTimer: Timer {
        interval: DockConstants.ghostAppClearTimeoutMs
        repeat: false
        running: false
        onTriggered: storeRoot.clearGhostApps()
    }

    property var saveFlushTimer: Timer {
        interval: DockConstants.saveSettingsFlushDelayMs
        repeat: false
        running: false
        onTriggered: {
            if (typeof dockSettings !== "undefined" && dockSettings && typeof dockSettings.sync === "function") {
                dockSettings.sync()
            }
        }
    }

    function isPermanentFileManagerCmd(cmd) {
        if (!cmd) return false
        const raw = String(cmd).trim()
        if (raw.length === 0) return false
        const lower = raw.toLowerCase()
        if (lower.indexOf("trash:/") >= 0 || lower.indexOf("~/downloads") >= 0 || lower.indexOf("/downloads") >= 0) {
            return false
        }
        const parts = raw.split(/\s+/).filter(Boolean)
        if (parts.length === 0) return false
        for (let i = 1; i < parts.length; i++) {
            const tok = parts[i]
            if (!tok.startsWith("-") && !tok.startsWith("%")) {
                return false
            }
        }
        let base = parts[0]
        const slashIdx = base.lastIndexOf("/")
        if (slashIdx >= 0) {
            base = base.slice(slashIdx + 1)
        }
        base = base.toLowerCase()
        if (base.endsWith(".desktop")) {
            base = base.slice(0, base.length - 8)
        }
        const knownFileManagers = [
            "dolphin", "org.kde.dolphin", "nautilus", "org.gnome.nautilus",
            "thunar", "pcmanfm-qt", "pcmanfm", "nemo", "caja"
        ]
        if (knownFileManagers.indexOf(base) >= 0) {
            return true
        }
        if (typeof taskBackend !== "undefined" && taskBackend && typeof taskBackend.defaultFileManagerApp === "function") {
            const fm = taskBackend.defaultFileManagerApp()
            if (fm && fm.cmd) {
                const normCmd = dockRoot.normalizeAppCommandKey(raw)
                const normFm = dockRoot.normalizeAppCommandKey(String(fm.cmd))
                if (normCmd.length > 0 && normCmd === normFm) {
                    return true
                }
            }
        }
        return false
    }

    function isPermanentPinnedIndex(idx) {
        return dockRoot.liveBehaviorPinFileManager !== false && idx === 0 && appModel.count > 0 && isPermanentFileManagerCmd(appModel.get(0).cmd)
    }

    function isPermanentPinnedCommand(cmd) {
        if (!cmd || !isPermanentPinnedIndex(0)) return false
        const pinnedCmd = String(appModel.get(0).cmd || "")
        if (pinnedCmd === String(cmd)) return true
        const normA = dockRoot.normalizeAppCommandKey(cmd)
        const normB = dockRoot.normalizeAppCommandKey(pinnedCmd)
        return normA.length > 0 && normA === normB
    }

    function ensurePermanentFileManagerPinned(persistIfChanged) {
        if (dockRoot.liveBehaviorPinFileManager === false) {
            return false
        }
        let fmIdx = -1
        for (let i = 0; i < appModel.count; i++) {
            const entry = appModel.get(i)
            if (entry && isPermanentFileManagerCmd(entry.cmd)) {
                fmIdx = i
                break
            }
        }
        if (fmIdx === 0) {
            return false
        }
        if (fmIdx > 0) {
            appModel.move(fmIdx, 0, 1)
        } else {
            let fm = null
            if (typeof taskBackend !== "undefined" && taskBackend && typeof taskBackend.defaultFileManagerApp === "function") {
                fm = taskBackend.defaultFileManagerApp()
            }
            appModel.insert(0, {
                name: (fm && fm.name) ? fm.name : qsTr("Ficheiros"),
                icon: (fm && fm.icon) ? fm.icon : "system-file-manager",
                cmd: (fm && fm.cmd) ? fm.cmd : "dolphin"
            })
        }
        if (persistIfChanged === true) {
            saveApps()
        }
        return true
    }

    function unpinApp(indexToRemove) {
        if (indexToRemove < 0 || indexToRemove >= appModel.count || isPermanentPinnedIndex(indexToRemove)) {
            return
        }
        appModel.remove(indexToRemove)
        saveApps()
    }

    function populatePinnedAppsFromJson(rawJson) {
        appModel.clear()
        try {
            let parsed = JSON.parse(rawJson)
            let apps = []
            if (Array.isArray(parsed)) {
                apps = parsed
            } else if (parsed && parsed.version === 2 && Array.isArray(parsed.apps)) {
                apps = parsed.apps
            } else {
                return false
            }
            if (apps.length === 0) {
                return false
            }
            for (let i = 0; i < apps.length; i++) {
                if (apps[i] && apps[i].name && apps[i].cmd) {
                    appModel.append(apps[i])
                }
            }
            if (appModel.count > 0) {
                ensurePermanentFileManagerPinned(false)
            }
            return appModel.count > 0
        } catch (e) {
            return false
        }
    }

    function finalizeDynamicRemove(cmd) {
        for (let i = dynamicModel.count - 1; i >= 0; i--) {
            let e = dynamicModel.get(i)
            if (e.cmd === cmd && e.removing === true) {
                dynamicModel.remove(i)
                recountActiveDynamic()
                return
            }
        }
    }

    function saveLastSeenDynamic() {
        if (!dockRoot.liveBehaviorRememberRecentApps) return
        let apps = []
        for (let i = 0; i < dynamicModel.count; i++) {
            let e = dynamicModel.get(i)
            if (!e.isGhost) {
                apps.push({ name: e.name, icon: e.icon, cmd: e.cmd })
            }
        }
        taskBackend.writeUserJsonFile("last_seen_dynamic.json", JSON.stringify(apps))
    }

    function loadLastSeenDynamic() {
        if (!dockRoot.liveBehaviorRememberRecentApps) return
        let raw = taskBackend.readUserJsonFile("last_seen_dynamic.json")
        if (!raw || raw === "") return
        let apps = []
        try { apps = JSON.parse(raw) } catch (e) { return }
        for (let i = 0; i < apps.length; i++) {
            let a = apps[i]
            if (!a.cmd || !a.name) continue
            if (isCommandPinned(a.cmd)) continue
            dynamicModel.append({
                name: a.name, icon: a.icon || "", cmd: a.cmd,
                isDynamic: true, removing: false, isGhost: true
            })
        }
        recountActiveDynamic()
    }

    function clearGhostApps() {
        for (let i = dynamicModel.count - 1; i >= 0; i--) {
            if (dynamicModel.get(i).isGhost === true) {
                dynamicModel.remove(i)
            }
        }
        recountActiveDynamic()
    }

    function clearDynamicModel() {
        for (let i = dynamicModel.count - 1; i >= 0; i--)
            dynamicModel.remove(i)
        activeDynamicCount = 0
    }

    function clearMinimizedModel() {
        for (let i = minimizedModel.count - 1; i >= 0; i--)
            minimizedModel.remove(i)
        activeMinimizedCount = 0
    }

    function finalizeMinimizedRemove(uuid) {
        for (let i = minimizedModel.count - 1; i >= 0; i--) {
            let e = minimizedModel.get(i)
            if (e && e.uuid === uuid && e.removing === true) {
                minimizedModel.remove(i)
                break
            }
        }
        recountActiveMinimized()
    }

    function updateMinimizedWindows() {
        if (!dockRoot || dockRoot.liveMinimizedWindowsPosition === 0) {
            if (minimizedModel.count > 0) {
                clearMinimizedModel()
            }
            return
        }
        if (typeof taskBackend === "undefined" || !taskBackend) {
            return
        }
        const raw = taskBackend.minimizedWindows() || []

        // Marca para saída suave as janelas restauradas ou fechadas (estilo macOS)
        for (let i = minimizedModel.count - 1; i >= 0; i--) {
            const row = minimizedModel.get(i)
            const curUuid = row.uuid
            let stillMin = false
            for (let j = 0; j < raw.length; j++) {
                if (raw[j] && raw[j].uuid === curUuid) {
                    stillMin = true
                    break
                }
            }
            if (!stillMin && row.removing !== true) {
                minimizedModel.setProperty(i, "removing", true)
            }
        }

        // Atualiza existentes ou adiciona novas minimizadas preservando ordem e delegates
        for (let j = 0; j < raw.length; j++) {
            const w = raw[j]
            if (!w || !w.uuid) continue
            let foundIdx = -1
            for (let i = 0; i < minimizedModel.count; i++) {
                if (minimizedModel.get(i).uuid === w.uuid) {
                    foundIdx = i
                    break
                }
            }
            const tTitle = String(w.title || w.name || qsTr("Janela"))
            const tName = String(w.name || tTitle)
            const tIcon = String(w.icon || "preferences-system-windows")
            const tCmd = String(w.cmd || "")
            const tRev = Number(w.thumbRev || 0)

            if (foundIdx >= 0) {
                const row = minimizedModel.get(foundIdx)
                if (row.removing === true) minimizedModel.setProperty(foundIdx, "removing", false)
                if (row.title !== tTitle) minimizedModel.setProperty(foundIdx, "title", tTitle)
                if (row.icon !== tIcon) minimizedModel.setProperty(foundIdx, "icon", tIcon)
                if (row.thumbRev !== tRev) minimizedModel.setProperty(foundIdx, "thumbRev", tRev)
            } else {
                minimizedModel.append({
                    uuid: String(w.uuid),
                    title: tTitle,
                    name: tName,
                    icon: tIcon,
                    cmd: tCmd,
                    thumbRev: tRev,
                    removing: false
                })
            }
        }
        recountActiveMinimized()
    }

    function reloadCustomWidgets() {
        for (let i = systemModel.count - 1; i >= 0; i--) {
            if (systemModel.get(i).isWidget === true) {
                systemModel.remove(i)
            }
        }
        try {
            let arr = JSON.parse(dockRoot.liveWidgetsJson || "[]")
            if (!Array.isArray(arr)) return
            for (let j = 0; j < arr.length; j++) {
                let w = arr[j]
                if (!w || !w.name) continue
                const wType = String(w.type || "")
                const isSep = w.isSeparator === true || wType === "separator" || String(w.cmd || "") === "separator" || String(w.cmd || "") === "__separator__"
                let effectiveCmd = String(w.cmd || "")
                if (effectiveCmd.length === 0) {
                    if (isSep) {
                        effectiveCmd = "__separator__"
                    } else if (wType === "clock") {
                        effectiveCmd = "agildodock://clock"
                    } else {
                        continue
                    }
                }
                systemModel.append({
                    name: w.name,
                    icon: w.icon || (isSep ? "draw-separator" : (w.isFolderStack === true ? "folder" : "applications-system")),
                    cmd: effectiveCmd,
                    isSystem: true,
                    isWidget: true,
                    isSeparator: isSep,
                    isFolderStack: w.isFolderStack === true,
                    folderPath: String(w.folderPath || "")
                })
            }
        } catch (e) {
            taskBackend.debugLog("persist", "Falha ao carregar widgets customizados.")
        }
    }

    function isCommandPinned(cmd) {
        const norm = dockRoot.normalizeAppCommandKey(cmd)
        for (let i = 0; i < appModel.count; i++) {
            const pinned = appModel.get(i).cmd
            if (pinned === cmd) {
                return true
            }
            if (norm.length > 0 && dockRoot.normalizeAppCommandKey(pinned) === norm) {
                return true
            }
        }
        return false
    }

    function updateDynamicApps() {
        if (!dockRoot.liveBehaviorShowUnpinnedApps) {
            if (dynamicModel.count > 0)
                clearDynamicModel()
            return
        }

        let pinned = []
        for (let i = 0; i < appModel.count; i++) {
            pinned.push(appModel.get(i).cmd)
        }

        let rawRunning = taskBackend.getUnpinnedApps(pinned)
        let running = []

        for (let k = 0; k < rawRunning.length; k++) {
            if (taskBackend.shouldHideFromDock(rawRunning[k].cmd, rawRunning[k].name)) continue
            let rule = dockRoot.appRuleForCommand(rawRunning[k].cmd)
            if (rule.hideFromDock === true) continue
            running.push(rawRunning[k])
        }

        for (let i = dynamicModel.count - 1; i >= 0; i--) {
            let found = false
            for (let j = 0; j < running.length; j++) {
                if (dynamicModel.get(i).cmd === running[j].cmd) {
                    found = true
                    break
                }
            }
            if (!found) {
                let row = dynamicModel.get(i)
                if (row.removing === true) continue
                if (row.isGhost === true) continue
                dynamicModel.setProperty(i, "removing", true)
            }
        }

        for (let j = 0; j < running.length; j++) {
            let found = false
            for (let i = 0; i < dynamicModel.count; i++) {
                if (dynamicModel.get(i).cmd === running[j].cmd) {
                    found = true
                    if (dynamicModel.get(i).removing === true) {
                        dynamicModel.setProperty(i, "removing", false)
                    }
                    if (dynamicModel.get(i).isGhost === true) {
                        dynamicModel.setProperty(i, "isGhost", false)
                    }
                    break
                }
            }
            if (!found) {
                dynamicModel.append({
                    name: running[j].name,
                    icon: running[j].icon,
                    cmd: running[j].cmd,
                    isDynamic: true,
                    removing: false,
                    isGhost: false
                })
            }
        }
        recountActiveDynamic()
    }

    function saveApps() {
        let arr = []
        for (let i = 0; i < appModel.count; i++) {
            let item = appModel.get(i)
            if (item) arr.push({ name: item.name, icon: item.icon, cmd: item.cmd })
        }
        let jsonStr = JSON.stringify({ version: 2, savedAt: Date.now(), apps: arr })
        if (typeof dockSettings !== "undefined" && dockSettings) {
            dockSettings.dockApps = jsonStr
            if (typeof dockSettings.sync === "function") {
                dockSettings.sync()
            }
        }
        if (typeof taskBackend !== "undefined" && taskBackend) {
            taskBackend.saveDockAppsSnapshot(jsonStr)
        }
        saveFlushTimer.restart()
        updateDynamicApps()
    }

    function addPinnedAppFromDesktopUrl(urlStr) {
        const info = taskBackend.parseDropInfo(urlStr)
        if (!info.cmd) {
            return false
        }
        if (isCommandPinned(info.cmd)) {
            return false
        }
        appModel.append({
            name: info.name,
            icon: info.icon,
            cmd: info.cmd
        })
        saveApps()
        return true
    }

    function systemModelContainsCmd(cmd) {
        const norm = dockRoot.normalizeAppCommandKey(cmd)
        for (let i = 0; i < systemModel.count; i++) {
            const item = systemModel.get(i)
            if (!item || !item.cmd) {
                continue
            }
            if (item.cmd === cmd) {
                return true
            }
            if (norm.length > 0 && dockRoot.normalizeAppCommandKey(item.cmd) === norm) {
                return true
            }
        }
        return false
    }

    function addWidgetShortcutFromDesktopUrlInfo(info) {
        if (!info || !info.cmd) {
            return false
        }
        if (systemModelContainsCmd(info.cmd)) {
            return false
        }
        let arr = []
        try {
            arr = JSON.parse(dockRoot.liveWidgetsJson || "[]")
        } catch (e) {
            arr = []
        }
        if (!Array.isArray(arr)) {
            arr = []
        }
        const entry = {
            name: info.name,
            icon: info.icon || "applications-system",
            cmd: info.cmd
        }
        if (info.isSeparator === true) {
            entry.isSeparator = true
            entry.type = "separator"
        } else if (info.type) {
            entry.type = String(info.type)
        }
        arr.push(entry)
        dockRoot.liveWidgetsJson = JSON.stringify(arr)
        dockSettings.userWidgetsJson = dockRoot.liveWidgetsJson
        if (typeof dockSettings.sync === "function") {
            dockSettings.sync()
        }
        taskBackend.writeUserJsonFile("widgets.json", dockRoot.liveWidgetsJson)
        reloadCustomWidgets()
        return true
    }

    function addWidgetShortcutFromDesktopUrl(urlStr) {
        const info = taskBackend.parseDropInfo(urlStr)
        return addWidgetShortcutFromDesktopUrlInfo(info)
    }

    function addFolderStackFromUrl(urlStr) {
        if (typeof taskBackend === "undefined" || !taskBackend) {
            return false
        }
        const info = taskBackend.parseFolderDropInfo(urlStr)
        if (!info || !info.folderPath || !info.cmd) {
            return false
        }
        const targetPath = String(info.folderPath)
        for (let i = 0; i < systemModel.count; i++) {
            const item = systemModel.get(i)
            if (!item) continue
            if ((item.folderPath && item.folderPath === targetPath) || item.cmd === info.cmd) {
                return false
            }
        }
        let arr = []
        try {
            arr = JSON.parse(dockRoot.liveWidgetsJson || "[]")
        } catch (e) {
            arr = []
        }
        if (!Array.isArray(arr)) {
            arr = []
        }
        arr.push({
            name: info.name,
            icon: info.icon || "folder",
            cmd: info.cmd,
            folderPath: targetPath,
            isFolderStack: true
        })
        dockRoot.liveWidgetsJson = JSON.stringify(arr)
        dockSettings.userWidgetsJson = dockRoot.liveWidgetsJson
        if (typeof dockSettings.sync === "function") {
            dockSettings.sync()
        }
        taskBackend.writeUserJsonFile("widgets.json", dockRoot.liveWidgetsJson)
        reloadCustomWidgets()
        return true
    }

    function _matchesWidgetPresetCmd(preset, cmdStr) {
        const c = String(cmdStr || "")
        if (c.length === 0) return false
        if (preset === "clock") {
            return c === "agildodock://clock" || c.indexOf("kcm_clock") >= 0
        }
        if (preset === "volume") {
            return c === "agildodock://volume" || c.indexOf("kcm_pulseaudio") >= 0 || c === "pavucontrol"
        }
        if (preset === "media") {
            return c === "agildodock://media" || c.indexOf("plasma-browser-integration") >= 0
        }
        if (preset === "separator") {
            return c === "__separator__" || c === "separator"
        }
        if (preset === "trash") {
            return c.indexOf("trash:/") >= 0
        }
        return false
    }

    function addPlasmoidFromDropInfo(info) {
        if (!info) return false
        if (info.isSeparator === true || info.widgetPreset === "separator" || info.cmd === "separator" || info.cmd === "__separator__") {
            return addWidgetShortcutFromDesktopUrlInfo({
                name: info.name || qsTr("Separador"),
                icon: "draw-separator",
                cmd: "__separator__",
                type: "separator",
                isSeparator: true
            })
        }
        if (info.widgetPreset) {
            if (info.widgetPreset === "trash") {
                if (!systemModelContainsCmd("dolphin trash:/") && !systemModelContainsCmd("dolphin trash://")) {
                    systemModel.append({
                        name: qsTr("Reciclagem"),
                        icon: "user-trash",
                        cmd: "dolphin trash:/",
                        isTrash: true,
                        isSystem: true
                    })
                    saveApps()
                    return true
                }
            } else if (info.widgetPreset === "clock") {
                return addWidgetShortcutFromDesktopUrlInfo({
                    name: qsTr("Relógio"),
                    icon: "preferences-system-time",
                    cmd: "agildodock://clock",
                    type: "clock"
                })
            } else if (info.widgetPreset === "volume") {
                return addWidgetShortcutFromDesktopUrlInfo({
                    name: qsTr("Volume"),
                    icon: "audio-volume-high",
                    cmd: "agildodock://volume"
                })
            } else if (info.widgetPreset === "media") {
                return addWidgetShortcutFromDesktopUrlInfo({
                    name: qsTr("Player de Mídia"),
                    icon: "media-playback-start",
                    cmd: "agildodock://media"
                })
            }
        }
        if (info.cmd) {
            appModel.append({
                name: info.name,
                icon: info.icon || "application-x-executable",
                cmd: info.cmd,
                isSystemItem: info.isSystemItem || false
            })
            saveApps()
            return true
        }
        return false
    }

    function isItemInDock(info) {
        if (!info) return false
        const cmd = String(info.cmd || "")
        const name = String(info.name || "")
        const preset = String(info.widgetPreset || (info.isSeparator === true ? "separator" : ""))

        if (preset === "trash" || cmd === "dolphin trash://" || cmd === "dolphin trash:/") {
            return systemModelContainsCmd("dolphin trash:/") || systemModelContainsCmd("dolphin trash://")
        }

        for (let i = 0; i < systemModel.count; i++) {
            const item = systemModel.get(i)
            if (!item) continue
            if (cmd.length > 0 && item.cmd === cmd) return true
            if (preset.length > 0 && _matchesWidgetPresetCmd(preset, item.cmd)) return true
            if (preset === "separator" && item.isSeparator === true) return true
        }

        for (let i = 0; i < appModel.count; i++) {
            const item = appModel.get(i)
            if (!item) continue
            if (cmd.length > 0 && item.cmd === cmd) return true
            if (preset.length > 0 && _matchesWidgetPresetCmd(preset, item.cmd)) return true
            if (name.length > 0 && item.name === name) return true
        }

        return false
    }

    function removeAppOrWidget(info) {
        if (!info) return false
        const cmd = String(info.cmd || "")
        const name = String(info.name || "")
        const preset = String(info.widgetPreset || (info.isSeparator === true ? "separator" : ""))

        let removed = false

        try {
            let arr = JSON.parse(dockRoot.liveWidgetsJson || "[]")
            if (Array.isArray(arr) && arr.length > 0) {
                let origLen = arr.length
                arr = arr.filter(function(w) {
                    if (!w) return false
                    if (cmd.length > 0 && w.cmd === cmd) return false
                    if (name.length > 0 && w.name === name) return false
                    if (preset.length > 0 && _matchesWidgetPresetCmd(preset, w.cmd)) return false
                    if (preset === "separator" && (w.isSeparator === true || w.type === "separator")) return false
                    if (preset === "clock" && w.type === "clock") return false
                    return true
                })
                if (arr.length !== origLen) {
                    dockRoot.liveWidgetsJson = JSON.stringify(arr)
                    dockSettings.userWidgetsJson = dockRoot.liveWidgetsJson
                    if (typeof dockSettings.sync === "function") dockSettings.sync()
                    taskBackend.writeUserJsonFile("widgets.json", dockRoot.liveWidgetsJson)
                    reloadCustomWidgets()
                    removed = true
                }
            }
        } catch (e) {
            taskBackend.debugLog("persist", "Erro ao remover de widgets.json: " + e)
        }

        for (let i = systemModel.count - 1; i >= 0; i--) {
            const item = systemModel.get(i)
            if (!item) continue
            let match = false
            if (preset === "trash" || cmd === "dolphin trash://") {
                if (item.isTrash || item.cmd === "dolphin trash://" || (item.cmd && item.cmd.indexOf("trash:/") >= 0)) match = true
            } else if (cmd.length > 0 && item.cmd === cmd) {
                match = true
            } else if (name.length > 0 && item.name === name) {
                match = true
            } else if (preset.length > 0 && _matchesWidgetPresetCmd(preset, item.cmd)) {
                match = true
            } else if (preset === "separator" && item.isSeparator === true) {
                match = true
            }
            if (match) {
                systemModel.remove(i)
                removed = true
            }
        }

        for (let i = appModel.count - 1; i >= 0; i--) {
            if (isPermanentPinnedIndex(i)) continue
            const item = appModel.get(i)
            if (!item) continue
            let match = false
            if (cmd.length > 0 && item.cmd === cmd) match = true
            if (name.length > 0 && item.name === name) match = true
            if (preset.length > 0 && _matchesWidgetPresetCmd(preset, item.cmd)) match = true
            if (match) {
                appModel.remove(i)
                removed = true
            }
        }

        if (removed) {
            saveApps()
        }
        return removed
    }
}
