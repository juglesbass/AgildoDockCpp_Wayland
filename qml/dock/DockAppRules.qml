import QtQuick

// Componente encarregado do gerenciamento de regras customizadas e comandos por app.
QtObject {
    id: appRulesRoot

    required property var dockRoot

    property string liveAppRulesJson: "{}"
    property string liveCustomCommandsJson: "{}"

    property var _rulesCache: ({})
    property var _customCommandsCache: ({})

    onLiveAppRulesJsonChanged: _rebuildRulesCache()
    onLiveCustomCommandsJsonChanged: _rebuildCustomCommandsCache()

    Component.onCompleted: {
        _rebuildRulesCache()
        _rebuildCustomCommandsCache()
    }

    function _rebuildRulesCache() {
        try {
            _rulesCache = JSON.parse(liveAppRulesJson || "{}") || {}
        } catch (e) {
            _rulesCache = {}
        }
    }

    function _rebuildCustomCommandsCache() {
        try {
            _customCommandsCache = JSON.parse(liveCustomCommandsJson || "{}") || {}
        } catch (e) {
            _customCommandsCache = {}
        }
    }

    function customCommandsFor(cmd) {
        if (!cmd) return []
        let arr = _customCommandsCache[cmd]
        if (!arr) {
            const norm = normalizeAppCommandKey(cmd)
            arr = _customCommandsCache[norm]
        }
        return Array.isArray(arr) ? arr : []
    }

    function normalizeAppCommandKey(cmd) {
        if (!cmd) {
            return ""
        }
        if (typeof taskBackend !== "undefined" && taskBackend && typeof taskBackend.canonicalAppToken === "function") {
            const c = String(taskBackend.canonicalAppToken(String(cmd)) || "").trim().toLowerCase()
            if (c.length > 0) {
                return c
            }
        }
        const raw = String(cmd).trim()
        const appIdMatch = raw.match(/--app-id=([^\s'"]+)/i)
        if (appIdMatch && appIdMatch[1]) {
            return "--app-id=" + appIdMatch[1].toLowerCase()
        }
        const parts = raw.split(/\s+/)
        for (let i = 0; i < parts.length; ++i) {
            let tok = parts[i].replace(/['"]/g, "")
            if (!tok || (tok.indexOf("/") < 0 && tok.indexOf("=") > 0)) continue
            const base = tok.substring(tok.lastIndexOf("/") + 1).toLowerCase()
            if (base === "env") continue
            if (base === "flatpak") {
                let sawRun = false
                for (let j = i + 1; j < parts.length; ++j) {
                    const arg = parts[j].replace(/['"]/g, "")
                    if (!arg || arg === "@@" || arg === "@@u") continue
                    if (!sawRun) {
                        if (arg === "run") sawRun = true
                        continue
                    }
                    if (arg === "--" || arg.charAt(0) === "-" || arg.charAt(0) === "%") continue
                    return arg.split("/")[0].toLowerCase()
                }
                return "flatpak"
            }
            return base
        }
        return ""
    }

    function appRuleForCommand(cmd) {
        if (!cmd) return {}
        const norm = normalizeAppCommandKey(cmd)
        let rule = _rulesCache[cmd]
        if (!rule && norm.length > 0) {
            rule = _rulesCache[norm]
            if (!rule) {
                for (let key in _rulesCache) {
                    if (normalizeAppCommandKey(key) === norm) {
                        rule = _rulesCache[key]
                        break
                    }
                }
            }
        }
        rule = (rule && typeof rule === "object") ? Object.assign({}, rule) : {}
        const nb = (typeof taskBackend !== "undefined" && taskBackend) ? taskBackend.notificationBadges[cmd] : undefined
        if (nb !== undefined && Number(nb) > 0 && (!rule.badgeText || String(rule.badgeText).length === 0)) {
            const count = Number(nb)
            rule.badgeText = count > 99 ? "99+" : String(count)
            rule._autoBadge = true
        }
        return rule
    }

    function effectiveLeftClickAction(cmd) {
        const rule = appRuleForCommand(cmd)
        if (rule.leftClickAction !== undefined) return rule.leftClickAction
        return dockRoot ? dockRoot.liveLeftClickAction : 0
    }

    function effectiveMiddleClickAction(cmd) {
        const rule = appRuleForCommand(cmd)
        if (rule.middleClickAction !== undefined) return rule.middleClickAction
        return dockRoot ? dockRoot.liveMiddleClickAction : 2
    }

    function effectiveRightClickAction(cmd) {
        const rule = appRuleForCommand(cmd)
        if (rule.rightClickAction !== undefined) return rule.rightClickAction
        return dockRoot ? dockRoot.liveRightClickAction : 1
    }

    function setAppClickRule(cmd, field, value) {
        let rules = {}
        try { rules = JSON.parse(liveAppRulesJson || "{}") } catch (e) { rules = {} }
        const norm = normalizeAppCommandKey(cmd)
        const key = norm.length > 0 ? norm : cmd
        for (let oldKey in rules) {
            if (oldKey !== key && normalizeAppCommandKey(oldKey) === key) {
                delete rules[oldKey]
            }
        }
        if (!rules[key]) {
            rules[key] = {}
        }
        rules[key][field] = value
        liveAppRulesJson = JSON.stringify(rules)
        if (dockRoot) {
            dockRoot.appSettings.appRulesJson = liveAppRulesJson
            dockRoot.taskBackend.writeUserJsonFile("app_rules.json", liveAppRulesJson)
        }
    }

    function migrateAppRulesJson() {
        let rules = {}
        try { rules = JSON.parse(liveAppRulesJson || "{}") } catch (e) { return }
        let out = {}
        let changed = false
        for (let key in rules) {
            const nk = normalizeAppCommandKey(key)
            const target = nk.length > 0 ? nk : key
            if (!out[target]) {
                out[target] = {}
            }
            Object.assign(out[target], rules[key])
            if (target !== key) {
                changed = true
            }
        }
        if (out.chromium && out.chromium.leftClickAction === 1) {
            delete out.chromium.leftClickAction
            changed = true
        }
        if (changed) {
            liveAppRulesJson = JSON.stringify(out)
            if (dockRoot) {
                dockRoot.appSettings.appRulesJson = liveAppRulesJson
                dockRoot.taskBackend.writeUserJsonFile("app_rules.json", liveAppRulesJson)
            }
        }
    }
}
