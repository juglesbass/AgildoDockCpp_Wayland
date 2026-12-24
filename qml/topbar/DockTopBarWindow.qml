import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami

// Barra Superior Liquid Glass integrada à AgildoDock.
// Suporta estilo Clássica macOS (full-width) e estilo Flutuante/Ilha (cápsula combinando com a dock).
Window {
    id: topBarWin

    required property var dock

    readonly property bool isSingleFloating: dock.liveTopBarStyle === 1
    readonly property bool isSegmentedIslands: dock.liveTopBarStyle === 2
    readonly property bool isHyprlandNotch: dock.liveTopBarStyle === 3
    readonly property bool isFloating: isSingleFloating || isSegmentedIslands
    readonly property var dockPresetMat: DockTheme.presetMaterial(dock.livePresetName)
    readonly property var activeBarTheme: {
        if (dock.liveTopBarTheme === "follow_dock" && dockPresetMat.pairedTopBarTheme && dockPresetMat.pairedTopBarTheme.length > 0) {
            return DockTheme.topBarThemeById(dockPresetMat.pairedTopBarTheme)
        }
        return DockTheme.topBarThemeById(dock.liveTopBarTheme)
    }
    readonly property bool customBarThemeActive: Boolean(activeBarTheme && !activeBarTheme.followDock)
    readonly property bool isLightTheme: customBarThemeActive ? (activeBarTheme.light === true) : (dock.liveThemeMode === 1)
    readonly property bool hyprNotchWallTint: isHyprlandNotch && dock.liveHyprWallpaperTint && !isLightTheme && Boolean(dock.hyprWallpaperColors)
    readonly property bool isLiquidGlassStyle: dock.liveBg3dStyle !== 0 && dockPresetMat.glassLensEnabled === true
    readonly property color barAccent: hyprNotchWallTint
                                       ? dock.hyprWallpaperColors.topBarAccent
                                       : (customBarThemeActive ? Qt.color(activeBarTheme.accent) : dock.accentFocus)
    readonly property color barAccentInk: hyprNotchWallTint
                                          ? dock.hyprWallpaperColors.topBarAccentInk
                                          : (customBarThemeActive ? Qt.color(activeBarTheme.accentInk) : "#0D1117")
    readonly property color barSheenColor: customBarThemeActive ? Qt.color(activeBarTheme.sheenColor) : Qt.rgba(1, 1, 1, 1.0)
    readonly property real barSheenStrength: customBarThemeActive ? Number(activeBarTheme.sheenStrength || 1.0) : 1.0
    readonly property bool barAmbientWash: customBarThemeActive && activeBarTheme.ambientWash === true

    readonly property int effectiveBarHeight: Math.max(22, Math.min(52, Math.round(dock.liveTopBarHeight)))
    readonly property real barScale: effectiveBarHeight / 26.0
    readonly property int islandPadX: Math.max(8, Math.round(10 * barScale))
    readonly property int barFontPrimaryPx: Math.max(15, Math.min(effectiveBarHeight - 4, Math.round(effectiveBarHeight * 0.62)))
    readonly property int barFontSecondaryPx: Math.max(14, Math.min(effectiveBarHeight - 5, Math.round(effectiveBarHeight * 0.58)))
    readonly property int barFontWorkspacePx: Math.max(12, Math.min(effectiveBarHeight - 6, Math.round(effectiveBarHeight * 0.54)))
    readonly property int barHwLabelPx: Math.max(12, Math.min(effectiveBarHeight - 6, Math.round(effectiveBarHeight * 0.48)))
    readonly property int barHwValuePx: Math.max(14, Math.min(effectiveBarHeight - 4, Math.round(effectiveBarHeight * 0.60)))
    readonly property int barHwNetValuePx: Math.max(13, Math.min(effectiveBarHeight - 5, Math.round(effectiveBarHeight * 0.56)))
    readonly property int barIconPx: Math.max(15, Math.min(effectiveBarHeight - 4, Math.round(effectiveBarHeight * 0.64)))
    readonly property int trayIconSize: Math.max(16, Math.min(effectiveBarHeight - 4, Math.round(effectiveBarHeight * 0.68)))
    readonly property int floatingTopMargin: 6
    readonly property int floatingSideMargin: 12
    readonly property int surfaceTopInset: isFloating ? floatingTopMargin : 0
    readonly property int barCornerRadius: isFloating ? Math.min(Math.round(effectiveBarHeight / 2), Math.max(10, Math.round(dock.liveDockRadius * 0.65))) : 0

    readonly property var popupHost: popupHostLoader.item
    readonly property bool anyPopupOpen: Boolean(popupHost && popupHost.visible)

    readonly property bool fullscreenBrowserRevealActive: dock.fullscreenBrowserRevealActive
    readonly property bool hiddenForFullscreen: dock.liveTopBarHideInFullscreen
        && ((typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland)
            ? taskBackend.fullscreenOnMonitor
            : topBarBackend.activeWindowFullscreen)
        && !fullscreenBrowserRevealActive
    readonly property bool dodgeMaximizedActive: dock.liveTopBarDodgeMaximized && topBarBackend.activeWindowMaximized
    readonly property bool dodgeActiveWindowActive: dock.liveTopBarDodgeActive && topBarBackend.activeWindowOverlapsTopBar
    readonly property bool autoRevealMode: dock.liveTopBarAutoHide || dodgeMaximizedActive || dodgeActiveWindowActive || fullscreenBrowserRevealActive
    property bool autoHideRevealed: false
    readonly property bool barRetracted: hiddenForFullscreen || (autoRevealMode && !autoHideRevealed && !anyPopupOpen)
    property bool barSurfaceRetracted: false
    // Faixa sensora de 4 px lógicos encostados em y=0 fora de tela cheia;
    // sobre vídeos em tela cheia de navegadores, estreita para 2 px lógicos.
    readonly property int topSensorHeight: 4
    readonly property int effectiveTopSensorHeight: fullscreenBrowserRevealActive ? 2 : topSensorHeight
    readonly property bool shouldReserveSpace: dock.liveTopBarEnabled && !hiddenForFullscreen && !fullscreenBrowserRevealActive && !dock.liveTopBarAutoHide && !dodgeMaximizedActive && !dock.liveTopBarDodgeActive

    readonly property real effectiveOpacity: Math.max(0.08, Math.min(0.96, dock.liveTopBarOpacity))

    // Contraste adaptativo estilo macOS Tahoe: analisa a luminosidade real dos 12% superiores do papel de parede.
    property real adaptiveTopWallLum: (dock.liveTopBarAdaptiveContrast && typeof wallpaperSource !== "undefined" && wallpaperSource)
                                      ? wallpaperSource.topStripLuminance
                                      : 0.35
    Behavior on adaptiveTopWallLum { NumberAnimation { duration: 420; easing.type: Easing.InOutQuad } }
    readonly property bool adaptiveDarkInk: !hyprNotchWallTint && !customBarThemeActive && !isLightTheme && dock.liveTopBarAdaptiveContrast
                                            && !topBarBackend.activeWindowMaximized
                                            && effectiveOpacity <= 0.45 && adaptiveTopWallLum >= 0.68
    readonly property color barTextPrimary: hyprNotchWallTint
                                            ? dock.hyprWallpaperColors.topBarTextPrimary
                                            : (customBarThemeActive
                                               ? Qt.color(activeBarTheme.textPrimary)
                                               : (adaptiveDarkInk ? "#14161A" : dock.themeTextPrimary))
    readonly property color barTextSecondary: hyprNotchWallTint
                                              ? dock.hyprWallpaperColors.topBarTextSecondary
                                              : (customBarThemeActive
                                                 ? Qt.color(activeBarTheme.textSecondary)
                                                 : (adaptiveDarkInk ? "#3B404D" : dock.themeTextSecondary))

    readonly property color barBgTop: {
        if (customBarThemeActive) {
            const cTop = Qt.color(activeBarTheme.bgTop)
            const aTop = Math.max(0.08, Math.min(0.96, effectiveOpacity + Number(activeBarTheme.alphaOffset || 0)))
            return Qt.rgba(cTop.r, cTop.g, cTop.b, aTop)
        }
        if (adaptiveDarkInk) {
            return Qt.rgba(0.95, 0.96, 0.99, Math.min(0.46, effectiveOpacity + 0.14))
        }
        if (isLiquidGlassStyle) {
            return isLightTheme
                   ? Qt.rgba(0.96, 0.97, 0.99, Math.min(0.84, effectiveOpacity + 0.10))
                   : Qt.rgba(0.07, 0.08, 0.11, effectiveOpacity)
        }
        const targetAlpha = isLightTheme
            ? Math.min(0.84, Math.max(0.44, effectiveOpacity + 0.16))
            : effectiveOpacity
        return Qt.rgba(Qt.color(dock.liveGradientColorA).r,
                       Qt.color(dock.liveGradientColorA).g,
                       Qt.color(dock.liveGradientColorA).b,
                       targetAlpha)
    }
    readonly property color barBgBottom: {
        if (customBarThemeActive) {
            const cBot = Qt.color(activeBarTheme.bgBottom)
            const aBot = Math.max(0.10, Math.min(0.96, effectiveOpacity + Number(activeBarTheme.alphaOffset || 0) + 0.05))
            return Qt.rgba(cBot.r, cBot.g, cBot.b, aBot)
        }
        if (adaptiveDarkInk) {
            return Qt.rgba(0.91, 0.93, 0.97, Math.min(0.42, effectiveOpacity + 0.10))
        }
        if (isLiquidGlassStyle) {
            return isLightTheme
                   ? Qt.rgba(0.92, 0.94, 0.98, Math.min(0.80, effectiveOpacity + 0.06))
                   : Qt.rgba(0.04, 0.05, 0.08, Math.min(0.90, effectiveOpacity + 0.05))
        }
        const targetAlpha = isLightTheme
            ? Math.min(0.80, Math.max(0.40, effectiveOpacity + 0.12))
            : Math.min(0.96, effectiveOpacity + 0.05)
        return Qt.rgba(Qt.color(dock.liveGradientColorC).r,
                       Qt.color(dock.liveGradientColorC).g,
                       Qt.color(dock.liveGradientColorC).b,
                       targetAlpha)
    }
    readonly property color barBorderColor: {
        if (customBarThemeActive) {
            const cB = Qt.color(activeBarTheme.borderColor)
            return Qt.rgba(cB.r, cB.g, cB.b, Number(activeBarTheme.borderAlpha || 0.24))
        }
        return (isLightTheme || adaptiveDarkInk)
            ? Qt.rgba(0, 0, 0, isFloating ? 0.14 : 0.11)
            : Qt.rgba(1, 1, 1, isFloating ? Math.max(0.18, dock.liveBorderGlow * 0.60) : 0.14)
    }
    readonly property color pillBorderColor: hyprNotchWallTint
        ? dock.hyprWallpaperColors.topBarChipBorder
        : ((isLightTheme || adaptiveDarkInk) ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.16))
    readonly property color pillHoverColor: hyprNotchWallTint
        ? dock.hyprWallpaperColors.topBarPillHover
        : ((isLightTheme || adaptiveDarkInk) ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(1, 1, 1, 0.13))
    readonly property color pillActiveColor: hyprNotchWallTint
        ? dock.hyprWallpaperColors.topBarPillActive
        : ((isLightTheme || adaptiveDarkInk) ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.21))
    readonly property color chipTrackBg: (isLightTheme || adaptiveDarkInk) ? Qt.rgba(0, 0, 0, 0.055) : Qt.rgba(1, 1, 1, 0.06)
    readonly property color chipTrackBorder: hyprNotchWallTint
        ? dock.hyprWallpaperColors.topBarChipBorder
        : ((isLightTheme || adaptiveDarkInk) ? Qt.rgba(0, 0, 0, 0.09) : Qt.rgba(1, 1, 1, 0.11))

    property string clockDateText: ""
    property string clockTimeText: ""
    property string clockText: ""
    property real pendingTrayPopupX: 0
    property bool _awaitingTrayMenu: false
    property bool layerReady: false
    property bool startupLayoutSettled: false
    property Item hoveredTipOwner: null
    property string hoveredTipText: ""
    property real hoveredTipCenterX: 0
    property bool hoveredTipShown: false

    function requestTrayTip(owner, label) {
        if (!owner || !label || label.length === 0 || topBarWin.anyPopupOpen || !topBarWin.visible) {
            hideTrayTip(owner)
            return
        }
        const pt = owner.mapToItem(null, owner.width * 0.5, 0)
        topBarWin.hoveredTipCenterX = pt.x + (topBarWin.isFloating ? topBarWin.floatingSideMargin : 0)
        if (topBarWin.hoveredTipShown && topBarWin.hoveredTipOwner === owner) {
            topBarWin.hoveredTipText = label
            return
        }
        topBarWin.hoveredTipOwner = owner
        topBarWin.hoveredTipText = label
        topBarWin.hoveredTipShown = false
        topBarTipTimer.restart()
    }

    function hideTrayTip(owner) {
        if (!owner || topBarWin.hoveredTipOwner === owner) {
            topBarTipTimer.stop()
            topBarWin.hoveredTipOwner = null
            topBarWin.hoveredTipShown = false
        }
    }

    // Modelo persistente para a bandeja SNI: atualiza pixmapRev no lugar sem destruir/recriar delegates (zero flicker no AgildoThermo!).
    ListModel {
        id: trayListModel
    }

    function syncTrayListModel() {
        var raw = (typeof topBarBackend !== "undefined" && topBarBackend && topBarBackend.trayItems) ? topBarBackend.trayItems : []
        // Remove itens que não existem mais
        for (var i = trayListModel.count - 1; i >= 0; --i) {
            var curKey = trayListModel.get(i).key
            var stillThere = false
            for (var j = 0; j < raw.length; ++j) {
                if (raw[j] && String(raw[j].key) === curKey) {
                    stillThere = true
                    break
                }
            }
            if (!stillThere) {
                trayListModel.remove(i)
            }
        }
        // Atualiza no lugar ou adiciona novos itens preservando delegates vivos
        for (var k = 0; k < raw.length; ++k) {
            var r = raw[k]
            if (!r || !r.key) continue
            var rKey = String(r.key)
            var foundIdx = -1
            for (var m = 0; m < trayListModel.count; ++m) {
                if (trayListModel.get(m).key === rKey) {
                    foundIdx = m
                    break
                }
            }
            var rTitle = String(r.title || "")
            var rIcon = String(r.iconName || "application-x-executable")
            var rHasPix = r.hasPixmap === true
            var rPixRev = Number(r.pixmapRev || 0)
            var rAtt = r.attention === true
            var rItemIsMenu = r.itemIsMenu === true
            if (foundIdx >= 0) {
                var row = trayListModel.get(foundIdx)
                if (row.title !== rTitle) trayListModel.setProperty(foundIdx, "title", rTitle)
                if (row.iconName !== rIcon) trayListModel.setProperty(foundIdx, "iconName", rIcon)
                if (row.hasPixmap !== rHasPix) trayListModel.setProperty(foundIdx, "hasPixmap", rHasPix)
                if (row.pixmapRev !== rPixRev) trayListModel.setProperty(foundIdx, "pixmapRev", rPixRev)
                if (row.attention !== rAtt) trayListModel.setProperty(foundIdx, "attention", rAtt)
                if (row.itemIsMenu !== rItemIsMenu) trayListModel.setProperty(foundIdx, "itemIsMenu", rItemIsMenu)
            } else {
                trayListModel.append({
                    key: rKey,
                    service: String(r.service || ""),
                    path: String(r.path || ""),
                    title: rTitle,
                    iconName: rIcon,
                    hasPixmap: rHasPix,
                    pixmapRev: rPixRev,
                    attention: rAtt,
                    itemIsMenu: rItemIsMenu
                })
            }
        }
    }

    // Largura gerida pelas âncoras Left|Right do LayerShellQt; altura permanece fixa para evitar
    // redimensionamento Wayland/EGL na revelação (quando recolhida, wl_surface.set_input_region
    // restringe o ponteiro estritamente aos topSensorHeight pixels superiores).
    width: (dock && dock.screen) ? (dock.screen.width - (isFloating ? floatingSideMargin * 2 : 0)) : 1920
    height: effectiveBarHeight + surfaceTopInset
    visible: false
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    transientParent: null

    function updateClockText() {
        var now = new Date()
        var loc = Qt.locale()
        var datePart = now.toLocaleDateString(loc, "ddd, d MMM")
        var fmtMode = dock.liveTopBarClockFormat
        var use12h = (fmtMode === 2) || (fmtMode === 0 && /[aA]/.test(loc.timeFormat(Locale.ShortFormat)))
        var timePattern = use12h
            ? (dock.liveTopBarShowSeconds ? "h:mm:ss AP" : "h:mm AP")
            : (dock.liveTopBarShowSeconds ? "HH:mm:ss" : "HH:mm")
        var timePart = now.toLocaleTimeString(loc, timePattern)
        clockDateText = datePart
        clockTimeText = timePart
        clockText = datePart + "   " + timePart
    }

    function syncTopBarBlurOnly() {
        if (typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland) {
            return
        }
        if (typeof topBarBackend === "undefined" || !topBarBackend || !topBarWin.visible) {
            return
        }
        var topY = Math.round(surfaceTopInset + barSurface.slideOffsetY)
        var clampedY = Math.max(0, topY)
        var visibleH = Math.round(topY + effectiveBarHeight - clampedY)
        if (barSurfaceRetracted || effectiveOpacity >= 0.99 || barSurface.width <= 10 || visibleH < 6) {
            if (isSegmentedIslands) {
                topBarBackend.setTopBarBlurRects(topBarWin, [], barCornerRadius)
            } else {
                topBarBackend.setTopBarBlur(topBarWin, false)
            }
            return
        }
        if (isSegmentedIslands) {
            var rects = []
            if (leftIsland.visible && leftIsland.width >= 8) {
                rects.push({
                    x: Math.round(leftIsland.x),
                    y: clampedY,
                    width: Math.round(leftIsland.width),
                    height: Math.min(Math.round(leftIsland.height), visibleH)
                })
            }
            if (centerIsland.visible && centerIsland.width >= 8) {
                rects.push({
                    x: Math.round(centerIsland.x),
                    y: clampedY,
                    width: Math.round(centerIsland.width),
                    height: Math.min(Math.round(centerIsland.height), visibleH)
                })
            }
            if (rightIsland.visible && rightIsland.width >= 8) {
                rects.push({
                    x: Math.round(rightIsland.x),
                    y: clampedY,
                    width: Math.round(rightIsland.width),
                    height: Math.min(Math.round(rightIsland.height), visibleH)
                })
            }
            topBarBackend.setTopBarBlurRects(topBarWin, rects, barCornerRadius)
            return
        }
        if (isHyprlandNotch) {
            var nRects = []
            var nH = Math.min(Math.round(notchBackdrop.height), visibleH)
            if (notchBackdrop.showCenterNotch || notchBackdrop.showTwoWings) {
                nRects.push({ x: 0, y: clampedY, width: Math.round(notchBackdrop.leftEnd), height: nH })
                if (notchBackdrop.showCenterNotch) {
                    nRects.push({
                        x: Math.round(notchBackdrop.centerStart),
                        y: clampedY,
                        width: Math.round(notchBackdrop.centerEnd - notchBackdrop.centerStart),
                        height: nH
                    })
                }
                nRects.push({
                    x: Math.round(notchBackdrop.rightStart),
                    y: clampedY,
                    width: Math.max(0, Math.round(notchBackdrop.width - notchBackdrop.rightStart)),
                    height: nH
                })
                topBarBackend.setTopBarBlurRects(topBarWin, nRects, Math.round(notchBackdrop.r))
                return
            }
        }
        // Mantém o blur ativo na Top Bar translúcida em todos os temas/presets.
        topBarBackend.setTopBarBlur(
            topBarWin,
            true,
            0, clampedY,
            Math.round(barSurface.width),
            Math.min(Math.round(barSurface.height), visibleH),
            barCornerRadius
        )
    }

    function syncLayerShellAndBlur() {
        if (typeof topBarBackend === "undefined" || !topBarBackend) {
            return
        }
        var exGap = Math.max(0, Math.min(24, Math.round(dock.liveTopBarExclusiveGap)))
        var shouldBeMapped = layerReady && dock.liveTopBarEnabled && !hiddenForFullscreen
        if (!shouldBeMapped) {
            blurSettleTimer.stop()
            closeAllPopups()
            barSurfaceRetracted = false
            topBarBackend.setTopBarMapped(
                topBarWin,
                false,
                isFloating,
                effectiveBarHeight,
                floatingTopMargin,
                floatingSideMargin,
                dock.liveDockScreenName,
                autoRevealMode,
                false,
                0
            )
            return
        }

        if (!topBarWin.visible) {
            barSurfaceRetracted = barRetracted
            topBarBackend.setTopBarMapped(
                topBarWin,
                true,
                isFloating,
                effectiveBarHeight,
                floatingTopMargin,
                floatingSideMargin,
                dock.liveDockScreenName,
                autoRevealMode,
                shouldReserveSpace,
                exGap
            )
            if (barSurfaceRetracted) {
                topBarBackend.configureTopBarWindow(
                    topBarWin,
                    isFloating,
                    effectiveBarHeight,
                    floatingTopMargin,
                    floatingSideMargin,
                    dock.liveDockScreenName,
                    autoRevealMode,
                    shouldReserveSpace,
                    true,
                    exGap
                )
            }
            topBarBackend.setTopBarSensorMask(topBarWin, barRetracted || barSurfaceRetracted, effectiveTopSensorHeight, false)
            updateClockText()
            Qt.callLater(syncTopBarBlurOnly)
            blurSettleTimer.restart()
            return
        }

        topBarBackend.configureTopBarWindow(
            topBarWin,
            isFloating,
            effectiveBarHeight,
            floatingTopMargin,
            floatingSideMargin,
            dock.liveDockScreenName,
            autoRevealMode,
            shouldReserveSpace,
            barSurfaceRetracted,
            exGap
        )
        topBarBackend.setTopBarSensorMask(topBarWin, barRetracted || barSurfaceRetracted, effectiveTopSensorHeight, barSurface.slideAnimating)
        syncTopBarBlurOnly()
    }

    function popupTopOffset() {
        return (isFloating ? (floatingTopMargin + effectiveBarHeight + 6) : (effectiveBarHeight + 4))
    }

    property var _pendingHostRequest: null

    function openHostView(viewName, opts) {
        popupHostUnloadTimer.stop()
        topBarBackend.setTopBarPopupOpen(true)
        if (popupHostLoader.active && popupHostLoader.item) {
            popupHostLoader.item.openView(viewName, opts)
            return
        }
        _pendingHostRequest = { viewName: viewName, opts: opts }
        popupHostLoader.active = true
    }

    function closeAllPopups() {
        if (popupHost && popupHost.visible) {
            popupHost.closeHost()
        }
    }

    function openSystemMenu(btnItem) {
        if (popupHost && popupHost.visible && popupHost.activeView === "menu" && popupHost.menuMode === "system") {
            popupHost.closeHost()
            return
        }
        const pt = btnItem.mapToItem(null, 0, 0)
        const leftX = (isFloating ? floatingSideMargin : 0) + pt.x
        openHostView("menu", { menuMode: "system", marginLeft: leftX, marginTop: popupTopOffset(), anchorRight: false, marginRight: 0, menuId: -1 })
    }

    function openActiveAppMenu(btnItem) {
        if (popupHost && popupHost.visible && popupHost.activeView === "menu" && popupHost.menuMode === "app") {
            popupHost.closeHost()
            return
        }
        const pt = btnItem.mapToItem(null, 0, 0)
        const leftX = (isFloating ? floatingSideMargin : 0) + pt.x
        openHostView("menu", { menuMode: "app", marginLeft: leftX, marginTop: popupTopOffset(), anchorRight: false, marginRight: 0, menuId: -1 })
    }

    function openGlobalMenuFor(btnItem, menuId) {
        if (popupHost && popupHost.visible && popupHost.activeView === "menu" && popupHost.menuMode === "dbusmenu" && popupHost.openTopMenuId === menuId) {
            popupHost.closeHost()
            return
        }
        const pt = btnItem.mapToItem(null, 0, 0)
        const leftX = (isFloating ? floatingSideMargin : 0) + pt.x
        topBarBackend.requestGlobalMenuPopup(menuId)
        openHostView("menu", { menuMode: "dbusmenu", marginLeft: leftX, marginTop: popupTopOffset(), anchorRight: false, marginRight: 0, menuId: menuId })
    }

    function openBarContextMenu(localX) {
        const leftX = (isFloating ? floatingSideMargin : 0) + localX
        openHostView("menu", { menuMode: "bar", marginLeft: leftX, marginTop: popupTopOffset(), anchorRight: false, marginRight: 0, menuId: -1 })
    }

    function toggleControlCenter() {
        if (popupHost && popupHost.visible && popupHost.activeView === "controlCenter") {
            popupHost.closeHost()
            return
        }
        openHostView("controlCenter", { marginLeft: 0, marginTop: popupTopOffset(), anchorRight: true, marginRight: isFloating ? floatingSideMargin : 8 })
    }

    function toggleNotifications() {
        if (popupHost && popupHost.visible && popupHost.activeView === "notifications") {
            popupHost.closeHost()
            return
        }
        openHostView("notifications", { marginLeft: 0, marginTop: popupTopOffset(), anchorRight: true, marginRight: isFloating ? floatingSideMargin : 8 })
    }

    function toggleMediaPopup() {
        if (popupHost && popupHost.visible && popupHost.activeView === "media") {
            popupHost.closeHost()
            return
        }
        const screenW = (dock && dock.screen) ? dock.screen.width : topBarWin.width
        const leftX = Math.max(8, Math.round((screenW - 344) / 2))
        openHostView("media", { marginLeft: leftX, marginTop: popupTopOffset(), anchorRight: false, marginRight: 0 })
    }

    function toggleCalendar(clockBtn) {
        if (popupHost && popupHost.visible && popupHost.activeView === "calendar") {
            popupHost.closeHost()
            return
        }
        const anchorRight = dock.liveTopBarClockPosition === 0
        let leftX = 0
        if (!anchorRight && clockBtn) {
            const pt = clockBtn.mapToItem(null, clockBtn.width / 2, 0)
            leftX = Math.max(8, (isFloating ? floatingSideMargin : 0) + pt.x - 148)
        }
        const rightM = isFloating ? floatingSideMargin : 8
        openHostView("calendar", { marginLeft: leftX, marginTop: popupTopOffset(), anchorRight: anchorRight, marginRight: rightM })
    }

    function toggleHardwarePopup(hwBtn) {
        if (popupHost && popupHost.visible && popupHost.activeView === "hardware") {
            popupHost.closeHost()
            return
        }
        let rightM = isFloating ? floatingSideMargin : 8
        if (hwBtn) {
            const pt = hwBtn.mapToItem(null, hwBtn.width / 2, 0)
            rightM = Math.max(8, Math.round((isFloating ? floatingSideMargin : 0) + (topBarWin.width - pt.x) - 164))
        }
        openHostView("hardware", { marginLeft: 0, marginTop: popupTopOffset(), anchorRight: true, marginRight: rightM })
    }

    Timer {
        id: wsWheelCooldown
        interval: 180
        repeat: false
    }

    Timer {
        id: clockTimer
        interval: dock.liveTopBarShowSeconds ? 1000 : 15000
        running: topBarWin.visible && !topBarWin.barRetracted
        repeat: true
        onTriggered: topBarWin.updateClockText()
    }

    Timer {
        id: blurSettleTimer
        interval: 60
        repeat: false
        onTriggered: topBarWin.syncLayerShellAndBlur()
    }

    Timer {
        id: autoHideRevealTimer
        // Pequeno atraso anti-acidente configurável (estilo macOS); sobre vídeos em tela cheia
        // de navegadores usa o dwell dedicado (padrão 280 ms) para evitar abrir por acidente.
        interval: topBarWin.fullscreenBrowserRevealActive
            ? Math.max(100, Math.min(600, Math.round(dock.liveFullscreenBrowserDwellMs)))
            : Math.max(0, Math.min(500, Math.round(dock.liveTopBarRevealDelayMs)))
        repeat: false
        onTriggered: {
            if (topBarWin.autoRevealMode && barHoverHandler.hovered
                    && (topBarWin.barSurfaceRetracted || barHoverHandler.point.position.y <= (topBarWin.effectiveTopSensorHeight + 0.5))) {
                topBarWin.autoHideRevealed = true
            }
        }
    }

    Timer {
        id: autoHideLeaveTimer
        interval: 420
        repeat: false
        onTriggered: {
            if (topBarWin.autoRevealMode && !barHoverHandler.hovered && !topBarWin.anyPopupOpen) {
                topBarWin.autoHideRevealed = false
            }
        }
    }

    Timer {
        id: trayMenuTimeoutTimer
        interval: 2000
        repeat: false
        onTriggered: topBarWin._awaitingTrayMenu = false
    }

    Timer {
        id: topBarTipTimer
        interval: 320
        repeat: false
        onTriggered: {
            if (topBarWin.hoveredTipOwner && topBarWin.hoveredTipText.length > 0
                    && !topBarWin.anyPopupOpen && topBarWin.visible) {
                const pt = topBarWin.hoveredTipOwner.mapToItem(null, topBarWin.hoveredTipOwner.width * 0.5, 0)
                topBarWin.hoveredTipCenterX = pt.x + (topBarWin.isFloating ? topBarWin.floatingSideMargin : 0)
                topBarWin.hoveredTipShown = true
            }
        }
    }

    Connections {
        target: taskBackend
        function onKwinOverviewExited() {
            if (topBarWin.visible) {
                blurSettleTimer.restart()
            }
        }
        function onScreensChanged() {
            syncLayerShellAndBlur()
            if (topBarWin.visible) {
                blurSettleTimer.restart()
            }
        }
    }

    Connections {
        target: topBarBackend
        function onTrayItemsChanged() {
            topBarWin.syncTrayListModel()
        }
        function onTrayMenuReady(service, menuPath) {
            if (!topBarWin._awaitingTrayMenu) {
                return
            }
            topBarWin._awaitingTrayMenu = false
            trayMenuTimeoutTimer.stop()
            const rightEdge = Math.max(8, (topBarWin.isFloating ? topBarWin.floatingSideMargin : 0) + (topBarWin.width - topBarWin.pendingTrayPopupX) - 120)
            topBarWin.openHostView("menu", { menuMode: "dbusmenu", marginLeft: 0, marginTop: topBarWin.popupTopOffset(), anchorRight: true, marginRight: Math.max(8, rightEdge), menuId: -2 })
        }
    }

    Connections {
        target: dock
        function onLiveTopBarEnabledChanged() { syncLayerShellAndBlur() }
        function onLiveTopBarStyleChanged() { syncLayerShellAndBlur(); blurSettleTimer.restart() }
        function onLiveTopBarHeightChanged() { syncLayerShellAndBlur(); blurSettleTimer.restart() }
        function onLiveTopBarExclusiveGapChanged() { syncLayerShellAndBlur() }
        function onLiveTopBarAutoHideChanged() { syncLayerShellAndBlur(); blurSettleTimer.restart() }
        function onLiveTopBarDodgeMaximizedChanged() { syncLayerShellAndBlur(); blurSettleTimer.restart() }
        function onLiveTopBarDodgeActiveChanged() { syncLayerShellAndBlur(); blurSettleTimer.restart() }
        function onLiveTopBarHideInFullscreenChanged() { syncLayerShellAndBlur() }
        function onLiveTopBarShowSecondsChanged() { updateClockText() }
        function onLiveTopBarClockFormatChanged() { updateClockText() }
        function onLiveDockScreenNameChanged() { syncLayerShellAndBlur(); blurSettleTimer.restart() }
        function onLiveBg3dStyleChanged() { blurSettleTimer.restart() }
        function onLivePresetNameChanged() { blurSettleTimer.restart() }
        function onLiveTopBarOpacityChanged() { blurSettleTimer.restart() }
        function onLiveTopBarThemeChanged() { blurSettleTimer.restart() }
        function onLiveDockRadiusChanged() { blurSettleTimer.restart() }
        function onStartupRevealTriggered() { barSurface._runSynchronizedStartupReveal() }
    }

    onHiddenForFullscreenChanged: {
        syncLayerShellAndBlur()
    }

    onFullscreenBrowserRevealActiveChanged: {
        autoHideRevealTimer.stop()
        autoHideLeaveTimer.stop()
        autoHideRevealed = false
        syncLayerShellAndBlur()
    }

    onAutoRevealModeChanged: {
        if (!autoRevealMode) {
            autoHideRevealTimer.stop()
            autoHideLeaveTimer.stop()
            autoHideRevealed = false
        }
        syncLayerShellAndBlur()
    }

    onAnyPopupOpenChanged: {
        topBarBackend.setTopBarPopupOpen(anyPopupOpen)
        if (anyPopupOpen) {
            hideTrayTip(null)
        }
        if (!anyPopupOpen && autoRevealMode && !barHoverHandler.hovered) {
            autoHideLeaveTimer.restart()
        }
    }

    onVisibleChanged: {
        if (typeof topBarBackend !== "undefined" && topBarBackend && dock.liveTopBarEnabled) {
            topBarBackend.setBarSurfaceHidden(!visible || barRetracted)
        }
        if (visible && !barRetracted) {
            topBarWin.updateClockText()
        }
    }

    onBarRetractedChanged: {
        if (typeof topBarBackend !== "undefined" && topBarBackend && dock.liveTopBarEnabled) {
            topBarBackend.setBarSurfaceHidden(!visible || barRetracted)
        }
        if (!barRetracted) {
            topBarWin.updateClockText()
            // Torna a barra visível ANTES do 1º quadro do deslize (sem redimensionar a superfície)
            barSurfaceRetracted = false
            barSurface._startTopBarSlide(false)
            if (typeof topBarBackend !== "undefined" && topBarBackend) {
                topBarBackend.setTopBarSensorMask(topBarWin, false, effectiveTopSensorHeight, barSurface.slideAnimating)
            }
            syncLayerShellAndBlur()
            if (visible) {
                blurSettleTimer.restart()
            }
        } else {
            barSurface._startTopBarSlide(true)
            if (typeof topBarBackend !== "undefined" && topBarBackend) {
                topBarBackend.setTopBarSensorMask(topBarWin, true, effectiveTopSensorHeight, barSurface.slideAnimating)
            }
            // Limpa blur imediatamente e libera exclusiveZone antes/durante o deslize para cima
            syncLayerShellAndBlur()
            if (!visible || hiddenForFullscreen || dock.liveAnimationProfile === 3
                    || (!barSurface.slideAnimating && barSurface.slideNorm >= 0.999)) {
                barSurfaceRetracted = !hiddenForFullscreen
                syncLayerShellAndBlur()
            }
        }
    }

    onWidthChanged: if (visible) blurSettleTimer.restart()
    onHeightChanged: if (visible) blurSettleTimer.restart()

    readonly property real notchSurfaceOpacity: (isLightTheme || adaptiveDarkInk)
        ? Math.max(0.75, effectiveOpacity)
        : Math.max(0.88, Math.min(0.98, effectiveOpacity + 0.64))
    readonly property real effectiveHyprBarAlpha: isHyprlandNotch ? notchSurfaceOpacity : effectiveOpacity

    function syncHyprTopBarBlurAlpha() {
        if (typeof topBarBackend !== "undefined" && topBarBackend
                && typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland) {
            topBarBackend.syncHyprBlurIgnoreAlpha(effectiveHyprBarAlpha)
        }
    }

    onEffectiveHyprBarAlphaChanged: syncHyprTopBarBlurAlpha()

    Component.onCompleted: {
        updateClockText()
        syncTrayListModel()
        // Calibra ignore_alpha no Hyprland ANTES de mapear a superfície Wayland,
        // e aguarda 1 ciclo de layout para leftZone/rightZone/notchBackdrop já
        // estarem com larguras reais no 1º quadro (zero piscada no boot).
        syncHyprTopBarBlurAlpha()
        Qt.callLater(function() {
            layerReady = true
            syncLayerShellAndBlur()
            Qt.callLater(function() { startupLayoutSettled = true })
        })
    }

    HoverHandler {
        id: barHoverHandler
        cursorShape: Qt.ArrowCursor
        onHoveredChanged: {
            if (hovered) {
                autoHideLeaveTimer.stop()
                if (topBarWin.autoRevealMode && topBarWin.barRetracted) {
                    if (topBarWin.barSurfaceRetracted || point.position.y <= (topBarWin.effectiveTopSensorHeight + 0.5)) {
                        autoHideRevealTimer.restart()
                    }
                }
            } else {
                autoHideRevealTimer.stop()
                if (topBarWin.autoRevealMode && !topBarWin.anyPopupOpen) {
                    autoHideLeaveTimer.restart()
                }
            }
        }
        onPointChanged: {
            if (!hovered || !topBarWin.autoRevealMode || !topBarWin.barRetracted) {
                return
            }
            if (topBarWin.barSurfaceRetracted || point.position.y <= (topBarWin.effectiveTopSensorHeight + 0.5)) {
                if (!autoHideRevealTimer.running) {
                    autoHideRevealTimer.restart()
                }
            } else {
                autoHideRevealTimer.stop()
            }
        }
    }

    // ────────────────────────── SUPERFÍCIE VISUAL DA BARRA ──────────────────────────
    Item {
        id: barSurface
        anchors.left: parent.left
        anchors.right: parent.right
        y: topBarWin.surfaceTopInset
        height: topBarWin.effectiveBarHeight
        property bool startupPending: !dock.startupRevealStarted && dock.liveAnimationProfile !== 3
        enabled: !topBarWin.barSurfaceRetracted && !startupPending
        readonly property real slideTravelPx: Math.max(1, topBarWin.effectiveBarHeight + topBarWin.surfaceTopInset + 2)
        // Deslize guiado por FrameAnimation no VSync (idêntico ao da Doca: 0 ms de defasagem e zero batimento de timer).
        property real slideNorm: (topBarWin.barRetracted || startupPending) ? 1.0 : 0.0
        property bool slideAnimating: false
        property real _slideStartNorm: 0.0
        property real _slideTargetNorm: 0.0
        property real _slideElapsedMs: 0.0
        property real _slideDurationMs: 320.0
        property bool _slideRetracting: false
        property bool _slideUseStartupCurve: false
        property bool _slideFirstFrame: false

        readonly property real slideOffsetY: -slideNorm * slideTravelPx
        readonly property real slideProgress: Math.max(0.0, Math.min(1.0, 1.0 - slideNorm))
        // Quando recolhida (barSurfaceRetracted) ou aguardando disparo sincronizado de startup
        // (startupPending), opacity = 0 bloqueia a subárvore no SceneGraph (0 draw calls / 0% GPU)
        // sem derrubar effectiveVisible dos Row/RowLayout. Durante o deslize, mantém opacidade 1.0
        // em todos os estilos para evitar FBO 4K e pop de ignore_alpha no blur.
        opacity: (startupPending || topBarWin.barSurfaceRetracted || (dock.liveAnimationProfile === 3 && topBarWin.barRetracted))
            ? 0.0
            : 1.0
        clip: true

        function _finishTopBarSlide() {
            slideAnimating = false
            _slideUseStartupCurve = false
            topBarWin.barSurfaceRetracted = topBarWin.barRetracted && !topBarWin.hiddenForFullscreen
            if (typeof topBarBackend !== "undefined" && topBarBackend) {
                topBarBackend.setTopBarSensorMask(topBarWin, topBarWin.barRetracted || topBarWin.barSurfaceRetracted,
                                                  topBarWin.effectiveTopSensorHeight, false)
            }
            topBarWin.syncLayerShellAndBlur()
        }

        function _startTopBarSlide(retracted) {
            if (startupPending) {
                if (!retracted) {
                    startupPending = false
                } else {
                    slideNorm = 1.0
                    return
                }
            }
            var target = retracted ? 1.0 : 0.0
            var instant = !topBarWin.visible || topBarWin.hiddenForFullscreen || dock.liveAnimationProfile === 3
            var dist = Math.abs(target - slideNorm)
            if (instant || dist < 0.0005) {
                slideNorm = target
                _finishTopBarSlide()
                return
            }
            _slideStartNorm = slideNorm
            _slideTargetNorm = target
            _slideRetracting = target > slideNorm
            _slideUseStartupCurve = false
            _slideDurationMs = Math.max(1.0, Math.round(DockTheme.slideDuration(dock.liveAnimationProfile, _slideRetracting) * dist))
            _slideElapsedMs = 0.0
            _slideFirstFrame = true
            slideAnimating = true
        }

        function _runSynchronizedStartupReveal() {
            startupPending = false
            if (dock.liveAnimationProfile === 3 || topBarWin.barRetracted || topBarWin.hiddenForFullscreen) {
                slideNorm = topBarWin.barRetracted ? 1.0 : 0.0
                _finishTopBarSlide()
                return
            }
            topBarWin.barSurfaceRetracted = false
            slideNorm = 1.0
            _slideStartNorm = 1.0
            _slideTargetNorm = 0.0
            _slideRetracting = false
            _slideUseStartupCurve = true
            _slideDurationMs = Math.max(1.0, DockTheme.startupDuration(dock.liveAnimationProfile))
            _slideElapsedMs = 0.0
            _slideFirstFrame = true
            slideAnimating = true
        }

        FrameAnimation {
            id: topBarSlideClock
            running: barSurface.slideAnimating
            onTriggered: {
                var dtMs = barSurface._slideFirstFrame
                    ? (1000.0 / 60.0)
                    : (frameTime > 0 ? Math.min(25.0, Math.max(1.0, frameTime * 1000.0)) : (1000.0 / 60.0))
                barSurface._slideFirstFrame = false
                barSurface._slideElapsedMs += dtMs
                var u = Math.min(1.0, barSurface._slideElapsedMs / Math.max(1.0, barSurface._slideDurationMs))
                var eased = barSurface._slideUseStartupCurve
                    ? DockTheme.evalStartupCurve(u)
                    : DockTheme.evalSlideCurve(u, barSurface._slideRetracting)
                barSurface.slideNorm = barSurface._slideStartNorm
                    + ((barSurface._slideTargetNorm - barSurface._slideStartNorm) * eased)
                if (topBarWin.visible && !topBarWin.barSurfaceRetracted) {
                    topBarWin.syncTopBarBlurOnly()
                }
                if (u >= 1.0) {
                    barSurface.slideNorm = barSurface._slideTargetNorm
                    barSurface._finishTopBarSlide()
                }
            }
        }

        readonly property real _barDpr: Math.max(1.0, Screen.devicePixelRatio || 1.0)
        readonly property real snappedSlideOffsetY: Math.round(slideOffsetY * _barDpr) / _barDpr

        transform: [
            Scale {
                readonly property bool disableSlideScale: dock.liveAnimationProfile === 3
                    || topBarWin.isHyprlandNotch
                readonly property real s: disableSlideScale
                    ? 1.0
                    : (0.94 + (0.06 * barSurface.slideProgress))
                xScale: s
                yScale: s
                origin.x: barSurface.width * 0.5
                origin.y: 0
            },
            Translate { y: barSurface.snappedSlideOffsetY }
        ]

        // Fundo único para os modos Clássica (0) e Flutuante (1)
        DockTopBarGlassCapsule {
            id: fullBarBackdrop
            anchors.fill: parent
            opacity: (!topBarWin.isSegmentedIslands && !topBarWin.isHyprlandNotch) ? 1.0 : 0.0
            visible: opacity > 0.005
            Behavior on opacity {
                enabled: dock.presetTransitionActive && dock.liveAnimationProfile !== 3
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
            bgTop: topBarWin.barBgTop
            bgBottom: topBarWin.barBgBottom
            borderColor: topBarWin.barBorderColor
            accentColor: topBarWin.barAccent
            sheenColor: topBarWin.barSheenColor
            sheenStrength: topBarWin.barSheenStrength
            ambientAccentWash: topBarWin.barAmbientWash
            cornerRadius: topBarWin.barCornerRadius
            fullWidthMode: !topBarWin.isFloating
            isLightSurface: topBarWin.isLightTheme || topBarWin.adaptiveDarkInk
        }

        // Ilha Esquerda (modo Ilhas Liquid Glass = 2)
        DockTopBarGlassCapsule {
            id: leftIsland
            opacity: topBarWin.isSegmentedIslands ? 1.0 : 0.0
            visible: opacity > 0.005
            Behavior on opacity {
                enabled: dock.presetTransitionActive && dock.liveAnimationProfile !== 3
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Math.min(parent.width, Math.max(40, Math.round(leftZone.width + topBarWin.islandPadX * 2)))
            bgTop: topBarWin.barBgTop
            bgBottom: topBarWin.barBgBottom
            borderColor: topBarWin.barBorderColor
            accentColor: topBarWin.barAccent
            sheenColor: topBarWin.barSheenColor
            sheenStrength: topBarWin.barSheenStrength
            ambientAccentWash: topBarWin.barAmbientWash
            cornerRadius: topBarWin.barCornerRadius
            fullWidthMode: false
            isLightSurface: topBarWin.isLightTheme || topBarWin.adaptiveDarkInk

            Behavior on width {
                enabled: topBarWin.visible && dock.liveAnimationProfile !== 3
                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
            }
        }

        // Ilha Central dinâmica (modo Ilhas Liquid Glass = 2)
        DockTopBarGlassCapsule {
            id: centerIsland
            opacity: (topBarWin.isSegmentedIslands && centerZone.visible && centerZone.hasContent) ? 1.0 : 0.0
            visible: opacity > 0.005
            Behavior on opacity {
                enabled: dock.presetTransitionActive && dock.liveAnimationProfile !== 3
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Math.min(centerZone.width, Math.max(40, Math.round(centerZone.contentImplicitWidth + topBarWin.islandPadX * 1.4)))
            bgTop: topBarWin.barBgTop
            bgBottom: topBarWin.barBgBottom
            borderColor: topBarWin.barBorderColor
            accentColor: topBarWin.barAccent
            sheenColor: topBarWin.barSheenColor
            sheenStrength: topBarWin.barSheenStrength
            ambientAccentWash: topBarWin.barAmbientWash
            cornerRadius: topBarWin.barCornerRadius
            fullWidthMode: false
            isLightSurface: topBarWin.isLightTheme || topBarWin.adaptiveDarkInk
            accentHighlight: mediaPillBtn.visible && topBarBackend.mediaPlaying

            Behavior on width {
                enabled: topBarWin.visible && dock.liveAnimationProfile !== 3
                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
            }
        }

        // Ilha Direita (modo Ilhas Liquid Glass = 2)
        DockTopBarGlassCapsule {
            id: rightIsland
            opacity: topBarWin.isSegmentedIslands ? 1.0 : 0.0
            visible: opacity > 0.005
            Behavior on opacity {
                enabled: dock.presetTransitionActive && dock.liveAnimationProfile !== 3
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Math.min(parent.width, Math.max(40, Math.round(rightZone.width + topBarWin.islandPadX * 2)))
            bgTop: topBarWin.barBgTop
            bgBottom: topBarWin.barBgBottom
            borderColor: topBarWin.barBorderColor
            accentColor: topBarWin.barAccent
            sheenColor: topBarWin.barSheenColor
            sheenStrength: topBarWin.barSheenStrength
            ambientAccentWash: topBarWin.barAmbientWash
            cornerRadius: topBarWin.barCornerRadius
            fullWidthMode: false
            isLightSurface: topBarWin.isLightTheme || topBarWin.adaptiveDarkInk

            Behavior on width {
                enabled: topBarWin.visible && dock.liveAnimationProfile !== 3
                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
            }
        }

        // Fundo esculpido estilo Hyprland (Notch = 3): filete superior contínuo + 3 abas curvas
        DockTopBarNotchBackdrop {
            id: notchBackdrop
            anchors.fill: parent
            opacity: topBarWin.isHyprlandNotch ? 1.0 : 0.0
            visible: opacity > 0.005
            Behavior on opacity {
                enabled: dock.presetTransitionActive && dock.liveAnimationProfile !== 3
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
            leftContentWidth: leftZone.width + 22
            rightContentWidth: rightZone.width + 22
            hasCenterContent: centerZone.visible && centerZone.hasContent
            centerContentWidth: centerZone.contentImplicitWidth + 24
            bgTop: topBarWin.hyprNotchWallTint
                   ? dock.hyprWallpaperColors.topBarTop
                   : ((topBarWin.isLightTheme || topBarWin.adaptiveDarkInk) ? topBarWin.barBgTop : "#0B0D12")
            bgBottom: topBarWin.hyprNotchWallTint
                      ? dock.hyprWallpaperColors.topBarBottom
                      : ((topBarWin.isLightTheme || topBarWin.adaptiveDarkInk) ? topBarWin.barBgBottom : "#040507")
            surfaceOpacity: topBarWin.notchSurfaceOpacity
            rimColor: topBarWin.hyprNotchWallTint
                      ? dock.hyprWallpaperColors.topBarRim
                      : ((topBarWin.isLightTheme || topBarWin.adaptiveDarkInk)
                         ? Qt.rgba(0, 0, 0, 0.12)
                         : Qt.rgba(1, 1, 1, 0.11))
            isLightSurface: topBarWin.isLightTheme || topBarWin.adaptiveDarkInk
            animateWidths: topBarWin.visible && topBarWin.startupLayoutSettled && dock.liveAnimationProfile !== 3
        }

        // Gestos na área vazia da barra: clique direito = menu rápido; duplo clique esquerdo = Visão Geral (Overview); scroll = trocar área de trabalho.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: (mouse) => {
                if (mouse.button === Qt.RightButton) {
                    topBarWin.openBarContextMenu(mouse.x)
                }
            }
            onDoubleClicked: (mouse) => {
                if (mouse.button === Qt.LeftButton) {
                    topBarWin.closeAllPopups()
                    topBarBackend.triggerWindowOverview()
                }
            }

            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                enabled: topBarBackend.virtualDesktops && topBarBackend.virtualDesktops.length > 1
                onWheel: (ev) => {
                    if (wsWheelCooldown.running) {
                        ev.accepted = true
                        return
                    }
                    var d = ev.angleDelta.y !== 0 ? ev.angleDelta.y : (ev.angleDelta.x !== 0 ? ev.angleDelta.x : ev.pixelDelta.y)
                    if (d !== 0) {
                        wsWheelCooldown.restart()
                        topBarBackend.switchVirtualDesktopDelta(d > 0 ? -1 : 1)
                        ev.accepted = true
                    }
                }
            }
        }

        // ────────── ZONA ESQUERDA: Logo Distro + App em Foco + Menu Global + Workspaces ──────────
        RowLayout {
            id: leftZone
            readonly property real maxAllowedWidth: Math.max(
                80,
                barSurface.width - rightZone.width - (topBarWin.isSegmentedIslands ? (topBarWin.islandPadX * 3) : 24)
            )
            anchors.left: parent.left
            anchors.leftMargin: topBarWin.isSegmentedIslands ? topBarWin.islandPadX : (topBarWin.isFloating ? 10 : 8)
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, maxAllowedWidth)
            clip: true
            spacing: 2

            // Botão Logo colorido original da Distro (Menu do Sistema estilo Apple Menu)
            BarPillButton {
                id: distroBtn
                horizontalPadding: 6
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "menu" && topBarWin.popupHost.menuMode === "system")
                onClicked: topBarWin.openSystemMenu(distroBtn)

                Kirigami.Icon {
                    readonly property int emblemPx: Math.max(16, topBarWin.effectiveBarHeight - 4)
                    source: (typeof taskBackend !== "undefined" && taskBackend) ? taskBackend.detectDistroLogoIcon() : "start-here-kde"
                    implicitWidth: emblemPx
                    implicitHeight: emblemPx
                    smooth: true
                    isMask: false
                }
            }

            // Ícone + Nome do App em Foco (Negrito, estilo macOS)
            BarPillButton {
                id: activeAppBtn
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "menu" && topBarWin.popupHost.menuMode === "app")
                onClicked: topBarWin.openActiveAppMenu(activeAppBtn)

                Kirigami.Icon {
                    readonly property int appIconPx: Math.max(14, Math.min(topBarWin.effectiveBarHeight - 6, Math.round(16 * topBarWin.barScale)))
                    visible: String(topBarBackend.activeAppIcon || "").length > 0
                    source: topBarBackend.activeAppIcon
                    implicitWidth: appIconPx
                    implicitHeight: appIconPx
                    smooth: true
                    isMask: false
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: topBarBackend.activeAppName
                    color: topBarWin.barTextPrimary
                    font.pixelSize: topBarWin.barFontPrimaryPx
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    width: Math.min(implicitWidth, Math.round(200 * topBarWin.barScale))
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            // Indicador reativo de submapa ativo do Hyprland (ex.: resize) — zero polling
            BarPillButton {
                id: hyprSubmapPill
                visible: String(topBarBackend.hyprSubmap || "").length > 0
                active: true
                horizontalPadding: Math.max(6, Math.round(8 * topBarWin.barScale))
                onClicked: topBarBackend.resetHyprSubmap()

                Kirigami.Icon {
                    readonly property int smIconPx: Math.max(12, Math.round(13 * topBarWin.barScale))
                    source: "input-keyboard-symbolic"
                    implicitWidth: smIconPx
                    implicitHeight: smIconPx
                    isMask: true
                    color: topBarWin.barAccent
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: qsTr("Modo: %1 (ESC)").arg(String(topBarBackend.hyprSubmap || "").toUpperCase())
                    color: topBarWin.barTextPrimary
                    font.pixelSize: Math.max(10, Math.round(topBarWin.barFontPrimaryPx * 0.90))
                    font.weight: Font.Bold
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            // Indicador discreto de Modo Jogo ativo (1 clique para sair)
            BarPillButton {
                id: hyprGameModePill
                visible: topBarBackend.hyprGameMode === true
                active: true
                horizontalPadding: Math.max(6, Math.round(8 * topBarWin.barScale))
                onClicked: topBarBackend.toggleHyprGameMode()

                Kirigami.Icon {
                    readonly property int gmIconPx: Math.max(12, Math.round(13 * topBarWin.barScale))
                    source: "input-gaming-symbolic"
                    implicitWidth: gmIconPx
                    implicitHeight: gmIconPx
                    isMask: true
                    color: topBarWin.barAccent
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: qsTr("Jogo")
                    color: topBarWin.barTextPrimary
                    font.pixelSize: Math.max(10, Math.round(topBarWin.barFontPrimaryPx * 0.90))
                    font.weight: Font.DemiBold
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            // Indicador discreto de Modo Zen ativo (sincronizado com AgildoWin; 1 clique para sair)
            BarPillButton {
                id: hyprZenModePill
                visible: topBarBackend.hyprZenMode === true
                active: true
                horizontalPadding: Math.max(6, Math.round(8 * topBarWin.barScale))
                onClicked: topBarBackend.toggleHyprZenMode()

                Kirigami.Icon {
                    readonly property int zenIconPx: Math.max(12, Math.round(13 * topBarWin.barScale))
                    source: "view-fullscreen-symbolic"
                    implicitWidth: zenIconPx
                    implicitHeight: zenIconPx
                    isMask: true
                    color: topBarWin.barAccent
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: qsTr("Zen")
                    color: topBarWin.barTextPrimary
                    font.pixelSize: Math.max(10, Math.round(topBarWin.barFontPrimaryPx * 0.90))
                    font.weight: Font.DemiBold
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            // Pílula reativa quando um workspace especial (ex.: scratchpad term) está ativo
            BarPillButton {
                id: hyprSpecialPill
                visible: String(topBarBackend.hyprSpecialWorkspace || "").length > 0
                active: true
                horizontalPadding: Math.max(6, Math.round(8 * topBarWin.barScale))
                onClicked: topBarBackend.toggleHyprSpecialWorkspace(topBarBackend.hyprSpecialWorkspace)

                Kirigami.Icon {
                    readonly property int spIconPx: Math.max(12, Math.round(13 * topBarWin.barScale))
                    source: "utilities-terminal-symbolic"
                    implicitWidth: spIconPx
                    implicitHeight: spIconPx
                    isMask: true
                    color: topBarWin.barAccent
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: qsTr("Painel: %1").arg(String(topBarBackend.hyprSpecialWorkspace || ""))
                    color: topBarWin.barTextPrimary
                    font.pixelSize: Math.max(10, Math.round(topBarWin.barFontPrimaryPx * 0.90))
                    font.weight: Font.DemiBold
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            // Menu Global nativo (com.canonical.dbusmenu)
            Row {
                visible: dock.liveTopBarShowGlobalMenu && topBarBackend.hasGlobalMenu
                spacing: 1
                Layout.alignment: Qt.AlignVCenter

                Repeater {
                    model: (dock.liveTopBarShowGlobalMenu && topBarBackend.hasGlobalMenu) ? topBarBackend.globalMenuItems : []
                    delegate: BarPillButton {
                        id: gmBtn
                        required property var modelData
                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                        active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "menu" && topBarWin.popupHost.menuMode === "dbusmenu" && topBarWin.popupHost.openTopMenuId === Number(modelData.id))
                        onClicked: topBarWin.openGlobalMenuFor(gmBtn, Number(modelData.id))
                        onEntered: {
                            // Comportamento macOS: se outro menu da barra já estiver aberto, passar o mouse troca na hora!
                            if (topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "menu" && topBarWin.popupHost.menuMode === "dbusmenu" && topBarWin.popupHost.openTopMenuId >= 0 && topBarWin.popupHost.openTopMenuId !== Number(modelData.id)) {
                                topBarWin.openGlobalMenuFor(gmBtn, Number(modelData.id))
                            }
                        }

                        Text {
                            text: String(modelData.label || "")
                            color: topBarWin.barTextPrimary
                            font.pixelSize: topBarWin.barFontPrimaryPx
                            font.weight: Font.Normal
                        }
                    }
                }
            }

            // Separador sutil antes dos Workspaces
            Rectangle {
                visible: workspacesTrack.visible
                implicitWidth: 1
                implicitHeight: Math.max(12, Math.round(topBarWin.effectiveBarHeight * 0.5))
                color: topBarWin.barBorderColor
                Layout.leftMargin: 4
                Layout.rightMargin: 4
            }

            // Indicador de Áreas de Trabalho Virtuais em trilha vítrea com halo de destaque (com scroll direto!)
            Rectangle {
                id: workspacesTrack
                visible: dock.liveTopBarShowWorkspaces && topBarBackend.virtualDesktops && topBarBackend.virtualDesktops.length > 1
                implicitHeight: Math.max(18, Math.min(topBarWin.effectiveBarHeight - 4, Math.round(22 * topBarWin.barScale)))
                implicitWidth: workspacesRow.implicitWidth + 6
                radius: Math.round(implicitHeight / 2)
                color: topBarWin.chipTrackBg
                border.color: topBarWin.chipTrackBorder
                border.width: 1
                Layout.alignment: Qt.AlignVCenter
                Layout.leftMargin: 2

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: (ev) => {
                        if (wsWheelCooldown.running) {
                            ev.accepted = true
                            return
                        }
                        var d = ev.angleDelta.y !== 0 ? ev.angleDelta.y : (ev.angleDelta.x !== 0 ? ev.angleDelta.x : ev.pixelDelta.y)
                        if (d !== 0) {
                            wsWheelCooldown.restart()
                            topBarBackend.switchVirtualDesktopDelta(d > 0 ? -1 : 1)
                            ev.accepted = true
                        }
                    }
                }

                Row {
                    id: workspacesRow
                    anchors.centerIn: parent
                    spacing: 3

                    Repeater {
                        model: workspacesTrack.visible ? topBarBackend.virtualDesktops : []
                        delegate: Item {
                            id: wsDelegate
                            required property var modelData
                            readonly property bool isActive: modelData.active === true
                            readonly property int wsDim: Math.max(14, workspacesTrack.implicitHeight - 4)
                            implicitWidth: isActive ? Math.max(wsDim + 10, wsTxt.implicitWidth + Math.round(12 * topBarWin.barScale)) : wsDim
                            implicitHeight: wsDim

                            Behavior on implicitWidth { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                            // Halo externo sutil no workspace ativo
                            Rectangle {
                                visible: wsDelegate.isActive
                                anchors.fill: wsPill
                                anchors.margins: -2
                                radius: wsPill.radius + 2
                                color: Qt.rgba(topBarWin.barAccent.r, topBarWin.barAccent.g, topBarWin.barAccent.b, 0.24)
                            }

                            Rectangle {
                                id: wsPill
                                anchors.fill: parent
                                radius: Math.round(height / 2)
                                color: wsDelegate.isActive
                                       ? topBarWin.barAccent
                                       : (wsMa.containsMouse ? topBarWin.pillHoverColor : "transparent")
                                border.width: wsDelegate.isActive ? 1 : 0
                                border.color: Qt.rgba(1, 1, 1, 0.35)

                                gradient: wsDelegate.isActive ? wsActiveGrad : null
                                Gradient {
                                    id: wsActiveGrad
                                    orientation: Gradient.Vertical
                                    GradientStop { position: 0.0; color: Qt.lighter(topBarWin.barAccent, 1.15) }
                                    GradientStop { position: 1.0; color: topBarWin.barAccent }
                                }

                                Behavior on color { ColorAnimation { duration: 120 } }

                                Rectangle {
                                    visible: !wsDelegate.isActive && wsDelegate.modelData.occupied === true
                                    width: 3
                                    height: 3
                                    radius: 1.5
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 1
                                    color: topBarWin.barAccent
                                    opacity: 0.85
                                }
                            }

                            Text {
                                id: wsTxt
                                anchors.centerIn: parent
                                text: String(wsDelegate.modelData.index || "")
                                color: wsDelegate.isActive ? topBarWin.barAccentInk : (wsMa.containsMouse ? topBarWin.barTextPrimary : topBarWin.barTextSecondary)
                                font.pixelSize: Math.min(wsDelegate.wsDim - 2, topBarWin.barFontWorkspacePx)
                                font.weight: wsDelegate.isActive ? Font.Bold : Font.Medium
                            }

                            MouseArea {
                                id: wsMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: topBarBackend.activateVirtualDesktop(String(wsDelegate.modelData.id || ""))
                            }
                        }
                    }
                }
            }
        }

        // ────────── ZONA CENTRAL: Relógio Central (se configurado) OU Dynamic Island de Mídia MPRIS2 ──────────
        Item {
            id: centerZone
            readonly property real leftSpan: topBarWin.isSegmentedIslands
                ? leftIsland.width
                : (topBarWin.isHyprlandNotch ? (leftZone.implicitWidth + 32) : (leftZone.implicitWidth + (topBarWin.isFloating ? 10 : 8)))
            readonly property real rightSpan: topBarWin.isSegmentedIslands
                ? rightIsland.width
                : (topBarWin.isHyprlandNotch ? (rightZone.implicitWidth + 32) : (rightZone.implicitWidth + (topBarWin.isFloating ? 10 : 8)))
            readonly property real maxCenteredW: Math.max(0, Math.min((barSurface.width * 0.5) - leftSpan - 16, (barSurface.width * 0.5) - rightSpan - 16) * 2)
            readonly property bool hasContent: centerClockBtn.visible || mediaPillBtn.visible
            readonly property real contentImplicitWidth: centerClockBtn.visible ? centerClockBtn.implicitWidth : (mediaPillBtn.visible ? mediaPillBtn.implicitWidth : 0)

            anchors.centerIn: parent
            height: parent.height
            width: Math.min(Math.round(380 * topBarWin.barScale), maxCenteredW)
            visible: width >= 90

            // Relógio no centro (modo GNOME/Hyprland)
            BarPillButton {
                id: centerClockBtn
                anchors.centerIn: parent
                visible: dock.liveTopBarClockPosition === 1
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "calendar")
                onClicked: topBarWin.toggleCalendar(centerClockBtn)

                TopBarClockLabel {}
            }

            // Cápsula estilo Dynamic Island de Mídia ao vivo (clique abre popup "Tocando Agora"; clique do meio Play/Pause; scroll controla volume)
            BarPillButton {
                id: mediaPillBtn
                anchors.centerIn: parent
                visible: dock.liveTopBarClockPosition === 0 && dock.liveTopBarShowMedia && topBarBackend.mediaActive
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "media")
                horizontalPadding: Math.max(7, Math.round(9 * topBarWin.barScale))
                maxContentWidth: parent.width - 8
                idleColor: topBarWin.isSegmentedIslands
                           ? "transparent"
                           : ((topBarWin.isLightTheme || topBarWin.adaptiveDarkInk) ? Qt.rgba(0, 0, 0, 0.06) : Qt.rgba(0.05, 0.07, 0.11, 0.42))
                idleBorderColor: topBarWin.isSegmentedIslands
                                 ? "transparent"
                                 : (topBarBackend.mediaPlaying
                                    ? Qt.rgba(topBarWin.barAccent.r, topBarWin.barAccent.g, topBarWin.barAccent.b, 0.36)
                                    : topBarWin.chipTrackBorder)
                backdropImageUrl: String(topBarBackend.mediaArtUrl || "")
                onClicked: topBarWin.toggleMediaPopup()
                onMiddleClicked: topBarBackend.mediaPlayPause()

                readonly property bool eqAnimated: topBarWin.visible && !topBarWin.barRetracted
                    && visible && topBarBackend.mediaPlaying && dock.liveAnimationProfile !== 3

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: (ev) => {
                        var d = ev.angleDelta.y !== 0 ? ev.angleDelta.y : ev.pixelDelta.y
                        if (d !== 0) {
                            topBarBackend.adjustVolumeStep(d > 0 ? 1 : -1)
                            ev.accepted = true
                        }
                    }
                }

                Row {
                    spacing: Math.max(5, Math.round(6 * topBarWin.barScale))

                    // Miniatura arredondada da capa do álbum (quando disponível no MPRIS2)
                    Rectangle {
                        id: mediaArtFrame
                        readonly property int artDim: Math.max(16, Math.min(topBarWin.effectiveBarHeight - 6, Math.round(19 * topBarWin.barScale)))
                        visible: String(topBarBackend.mediaArtUrl || "").length > 0 && mediaArtThumb.status === Image.Ready
                        implicitWidth: artDim
                        implicitHeight: artDim
                        radius: Math.max(4, Math.round(artDim * 0.28))
                        color: Qt.rgba(topBarWin.barAccent.r, topBarWin.barAccent.g, topBarWin.barAccent.b, 0.18)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.22)
                        clip: true
                        anchors.verticalCenter: parent.verticalCenter

                        Image {
                            id: mediaArtThumb
                            anchors.fill: parent
                            anchors.margins: 1
                            source: topBarBackend.mediaArtUrl
                            sourceSize: Qt.size(Math.round(mediaArtFrame.artDim * Screen.devicePixelRatio),
                                                Math.round(mediaArtFrame.artDim * Screen.devicePixelRatio))
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                            smooth: true
                        }
                    }

                    // Mini equalizador animado de 3 barrinhas enquanto toca (0 ticks quando pausado/oculto)
                    Row {
                        visible: topBarBackend.mediaPlaying
                        spacing: 1.5
                        height: Math.max(12, Math.round(12 * topBarWin.barScale))
                        anchors.verticalCenter: parent.verticalCenter

                        Rectangle {
                            width: 2; radius: 1; color: topBarWin.barAccent; anchors.bottom: parent.bottom; height: 6
                            SequentialAnimation on height {
                                running: mediaPillBtn.eqAnimated
                                loops: Animation.Infinite
                                NumberAnimation { from: 4; to: 11; duration: 420; easing.type: Easing.InOutSine }
                                NumberAnimation { from: 11; to: 4; duration: 420; easing.type: Easing.InOutSine }
                            }
                        }
                        Rectangle {
                            width: 2; radius: 1; color: topBarWin.barAccent; anchors.bottom: parent.bottom; height: 10
                            SequentialAnimation on height {
                                running: mediaPillBtn.eqAnimated
                                loops: Animation.Infinite
                                NumberAnimation { from: 11; to: 3; duration: 360; easing.type: Easing.InOutSine }
                                NumberAnimation { from: 3; to: 11; duration: 360; easing.type: Easing.InOutSine }
                            }
                        }
                        Rectangle {
                            width: 2; radius: 1; color: topBarWin.barAccent; anchors.bottom: parent.bottom; height: 7
                            SequentialAnimation on height {
                                running: mediaPillBtn.eqAnimated
                                loops: Animation.Infinite
                                NumberAnimation { from: 5; to: 10; duration: 480; easing.type: Easing.InOutSine }
                                NumberAnimation { from: 10; to: 5; duration: 480; easing.type: Easing.InOutSine }
                            }
                        }
                    }

                    Kirigami.Icon {
                        visible: !topBarBackend.mediaPlaying
                        source: "media-playback-pause-symbolic"
                        implicitWidth: Math.max(12, topBarWin.barIconPx - 3)
                        implicitHeight: Math.max(12, topBarWin.barIconPx - 3)
                        isMask: true
                        color: topBarWin.barTextSecondary
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Row {
                        spacing: Math.max(4, Math.round(4 * topBarWin.barScale))
                        anchors.verticalCenter: parent.verticalCenter
                        readonly property real textReserveW: (mediaArtFrame.visible ? (mediaArtFrame.implicitWidth + 6) : 0) + 34
                        readonly property real availTextW: Math.max(40, Math.min(Math.round(250 * topBarWin.barScale), centerZone.width - textReserveW))

                        Text {
                            id: mediaTitleTxt
                            text: topBarBackend.mediaTitle
                            color: topBarWin.barTextPrimary
                            font.pixelSize: topBarWin.barFontSecondaryPx
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, parent.availTextW)
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            visible: topBarBackend.mediaArtist.length > 0 && (parent.availTextW - mediaTitleTxt.width) > 48
                            text: "· " + topBarBackend.mediaArtist
                            color: topBarWin.barTextSecondary
                            font.pixelSize: Math.max(12, topBarWin.barFontSecondaryPx - 1)
                            font.weight: Font.Normal
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, Math.max(0, parent.availTextW - mediaTitleTxt.width - 4))
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }
        }

        // ────────── ZONA DIREITA: Foco + Monitor de Hardware + Bandeja SNI + Status + Centro de Controle + Relógio ──────────
        RowLayout {
            id: rightZone
            anchors.right: parent.right
            anchors.rightMargin: topBarWin.isSegmentedIslands ? topBarWin.islandPadX : (topBarWin.isFloating ? 10 : 8)
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(120, barSurface.width - 104))
            clip: true
            spacing: 2

            // Pílula discreta do Modo Foco / Pomodoro (visível apenas quando rodando)
            BarPillButton {
                id: focusPillBtn
                visible: topBarBackend.focusRunning
                horizontalPadding: 7
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "calendar")
                onClicked: topBarWin.toggleCalendar(rightClockBtn)
                onMiddleClicked: topBarBackend.togglePauseFocusTimer()
                onRightClicked: topBarBackend.stopFocusTimer()

                Kirigami.Icon {
                    source: topBarBackend.focusPaused ? "media-playback-pause-symbolic" : "chronometer-symbolic"
                    implicitWidth: Math.max(13, topBarWin.barIconPx - 2)
                    implicitHeight: Math.max(13, topBarWin.barIconPx - 2)
                    isMask: true
                    color: topBarWin.barAccent
                }
                Text {
                    text: topBarBackend.focusTimeText
                    color: topBarWin.barAccent
                    font.pixelSize: topBarWin.barFontSecondaryPx
                    font.weight: Font.Bold
                    font.features: ({ "tnum": 1 })
                    width: Math.round(44 * topBarWin.barScale)
                    horizontalAlignment: Text.AlignHCenter
                }
            }

            // Monitor de Hardware nativo em micro-chips estilizados (CPU, GPU, RAM, NET)
            BarPillButton {
                id: hwMonitorBtn
                readonly property var hw: topBarBackend.hardware
                readonly property color tempCoolColor: topBarWin.hyprNotchWallTint
                                                     ? "#38BDF8"
                                                     : (topBarWin.customBarThemeActive
                                                        ? Qt.color(topBarWin.activeBarTheme.hwCool)
                                                        : ((topBarWin.isLightTheme || topBarWin.adaptiveDarkInk) ? "#0284C7" : "#38BDF8"))
                readonly property color netColor: topBarWin.hyprNotchWallTint
                                                ? "#4ADE80"
                                                : (topBarWin.customBarThemeActive
                                                   ? Qt.color(topBarWin.activeBarTheme.hwNet)
                                                   : ((topBarWin.isLightTheme || topBarWin.adaptiveDarkInk) ? "#16A34A" : "#4ADE80"))
                readonly property color ramNormalColor: topBarWin.hyprNotchWallTint
                                                      ? "#94A3B8"
                                                      : ((topBarWin.isLightTheme || topBarWin.adaptiveDarkInk) ? "#475569" : "#94A3B8")
                function colorForTemp(c) {
                    if (c >= 85) return "#FF5C5C"
                    if (c >= 72) return "#F59E0B"
                    return tempCoolColor
                }
                visible: dock.liveTopBarShowHardwareMonitor && hw !== null
                horizontalPadding: Math.max(2, Math.round(3 * topBarWin.barScale))
                implicitHeight: Math.max(20, topBarWin.effectiveBarHeight - 2)
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "hardware")
                onClicked: topBarWin.toggleHardwarePopup(hwMonitorBtn)
                onMiddleClicked: if (hw) hw.refreshNow()

                Row {
                    spacing: Math.max(4, Math.round(5 * topBarWin.barScale))

                    // CPU
                    HwMetricChip {
                        readonly property int cpuTemp: hwMonitorBtn.hw ? hwMonitorBtn.hw.cpuTempC : 0
                        readonly property bool hasTemp: Boolean(hwMonitorBtn.hw && hwMonitorBtn.hw.hasCpuTemp)
                        labelText: "CPU"
                        valueText: hwMonitorBtn.hw
                                   ? (hasTemp ? (cpuTemp + "°") : (hwMonitorBtn.hw.cpuUsagePercent + "%"))
                                   : "--"
                        accentColor: hasTemp ? hwMonitorBtn.colorForTemp(cpuTemp) : hwMonitorBtn.tempCoolColor
                        valueColor: accentColor
                        elevated: hasTemp ? (cpuTemp >= 72) : Boolean(hwMonitorBtn.hw && hwMonitorBtn.hw.cpuUsagePercent >= 80)
                        valuePixelSize: topBarWin.barHwValuePx
                        minValueWidth: Math.round(28 * topBarWin.barScale)
                    }

                    // GPU (exibe apenas quando sensor de GPU ou uso está disponível)
                    HwMetricChip {
                        readonly property int gpuTemp: hwMonitorBtn.hw ? hwMonitorBtn.hw.gpuTempC : 0
                        readonly property bool hasTemp: Boolean(hwMonitorBtn.hw && hwMonitorBtn.hw.hasGpuTemp)
                        visible: Boolean(hwMonitorBtn.hw && (hwMonitorBtn.hw.hasGpuTemp || hwMonitorBtn.hw.hasGpuUsage))
                        labelText: "GPU"
                        valueText: hwMonitorBtn.hw
                                   ? (hasTemp ? (gpuTemp + "°") : (hwMonitorBtn.hw.gpuUsagePercent + "%"))
                                   : "--"
                        accentColor: hasTemp ? hwMonitorBtn.colorForTemp(gpuTemp) : hwMonitorBtn.tempCoolColor
                        valueColor: accentColor
                        elevated: hasTemp ? (gpuTemp >= 72) : Boolean(hwMonitorBtn.hw && hwMonitorBtn.hw.gpuUsagePercent >= 85)
                        valuePixelSize: topBarWin.barHwValuePx
                        minValueWidth: Math.round(28 * topBarWin.barScale)
                    }

                    // RAM
                    HwMetricChip {
                        readonly property int ramPct: hwMonitorBtn.hw ? hwMonitorBtn.hw.ramPercent : 0
                        labelText: "RAM"
                        valueText: ramPct + "%"
                        accentColor: ramPct >= 88 ? "#FF5C5C" : hwMonitorBtn.ramNormalColor
                        valueColor: ramPct >= 88 ? "#FF5C5C" : topBarWin.barTextPrimary
                        elevated: ramPct >= 88
                        valuePixelSize: topBarWin.barHwValuePx
                        minValueWidth: Math.round(28 * topBarWin.barScale)
                    }

                    // NET
                    HwMetricChip {
                        labelText: "NET"
                        valueText: hwMonitorBtn.hw ? String(hwMonitorBtn.hw.netRateText || "0B/s") : "0B/s"
                        accentColor: hwMonitorBtn.netColor
                        valueColor: hwMonitorBtn.netColor
                        elevated: false
                        valuePixelSize: topBarWin.barHwNetValuePx
                        minValueWidth: Math.round(58 * topBarWin.barScale)
                    }
                }
            }

            Rectangle {
                visible: hwMonitorBtn.visible
                implicitWidth: 1
                implicitHeight: Math.max(12, Math.round(topBarWin.effectiveBarHeight * 0.5))
                color: topBarWin.barBorderColor
                Layout.leftMargin: 2
                Layout.rightMargin: 2
            }

            // Bandeja do Sistema real (StatusNotifierItem — delegates persistentes, sem flicker)
            Row {
                visible: dock.liveTopBarShowTray && trayListModel.count > 0
                spacing: 2
                Layout.alignment: Qt.AlignVCenter

                Repeater {
                    model: dock.liveTopBarShowTray ? trayListModel : null
                    delegate: BarPillButton {
                        id: trayBtn
                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                        horizontalPadding: 3
                        implicitHeight: Math.max(20, topBarWin.effectiveBarHeight - 2)
                        readonly property string tipTitle: model.title

                        onHoveredChanged: {
                            if (hovered) topBarWin.requestTrayTip(trayBtn, tipTitle)
                            else topBarWin.hideTrayTip(trayBtn)
                        }
                        onTipTitleChanged: {
                            if (trayBtn.hovered) topBarWin.requestTrayTip(trayBtn, tipTitle)
                        }

                        onClicked: {
                            topBarWin.hideTrayTip(null)
                            var pt = trayBtn.mapToItem(null, trayBtn.width / 2, topBarWin.effectiveBarHeight)
                            var sc = topBarWin.screen || dock.screen
                            var gx = Math.round((sc ? sc.virtualX : 0) + (topBarWin.isFloating ? topBarWin.floatingSideMargin : 0) + pt.x)
                            var gy = Math.round((sc ? sc.virtualY : 0) + pt.y)
                            topBarWin.pendingTrayPopupX = pt.x
                            if (model.itemIsMenu === true) {
                                topBarWin._awaitingTrayMenu = true
                                trayMenuTimeoutTimer.restart()
                            }
                            topBarBackend.activateTrayItem(model.service, model.path, gx, gy)
                        }
                        onMiddleClicked: {
                            topBarWin.hideTrayTip(null)
                            var pt = trayBtn.mapToItem(null, trayBtn.width / 2, topBarWin.effectiveBarHeight)
                            var sc = topBarWin.screen || dock.screen
                            var gx = Math.round((sc ? sc.virtualX : 0) + (topBarWin.isFloating ? topBarWin.floatingSideMargin : 0) + pt.x)
                            var gy = Math.round((sc ? sc.virtualY : 0) + pt.y)
                            topBarBackend.secondaryActivateTrayItem(model.service, model.path, gx, gy)
                        }
                        onRightClicked: {
                            topBarWin.hideTrayTip(null)
                            var pt = trayBtn.mapToItem(null, trayBtn.width / 2, topBarWin.effectiveBarHeight)
                            var sc = topBarWin.screen || dock.screen
                            var gx = Math.round((sc ? sc.virtualX : 0) + (topBarWin.isFloating ? topBarWin.floatingSideMargin : 0) + pt.x)
                            var gy = Math.round((sc ? sc.virtualY : 0) + pt.y)
                            topBarWin.pendingTrayPopupX = pt.x
                            topBarWin._awaitingTrayMenu = true
                            trayMenuTimeoutTimer.restart()
                            topBarBackend.openTrayContextMenu(model.service, model.path, gx, gy)
                        }

                        Item {
                            readonly property int iconDim: model.hasPixmap === true ? topBarWin.trayIconSize : Math.max(16, topBarWin.barIconPx)
                            implicitWidth: iconDim
                            implicitHeight: iconDim

                            WheelHandler {
                                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                onWheel: (ev) => {
                                    const dy = ev.angleDelta.y
                                    const dx = ev.angleDelta.x
                                    if (dy !== 0) {
                                        topBarBackend.scrollTrayItem(model.service, model.path, dy, "vertical")
                                        ev.accepted = true
                                    } else if (dx !== 0) {
                                        topBarBackend.scrollTrayItem(model.service, model.path, dx, "horizontal")
                                        ev.accepted = true
                                    }
                                }
                            }

                            Image {
                                id: sniPix
                                anchors.fill: parent
                                visible: model.hasPixmap === true && status === Image.Ready
                                source: model.hasPixmap === true
                                        ? ("image://sniicon/" + encodeURIComponent(model.key) + "?r=" + model.pixmapRev)
                                        : ""
                                sourceSize: Qt.size(Math.round(parent.iconDim * Screen.devicePixelRatio),
                                                    Math.round(parent.iconDim * Screen.devicePixelRatio))
                                fillMode: Image.PreserveAspectFit
                                asynchronous: false
                                smooth: true
                                cache: false
                            }

                            Kirigami.Icon {
                                anchors.fill: parent
                                visible: !(model.hasPixmap === true && sniPix.status === Image.Ready)
                                source: model.iconName || "application-x-executable"
                                smooth: true
                            }

                            Rectangle {
                                visible: model.attention === true
                                anchors.right: parent.right
                                anchors.top: parent.top
                                width: 5
                                height: 5
                                radius: 2.5
                                color: "#FF6B6B"
                            }
                        }
                    }
                }
            }

            Rectangle {
                visible: dock.liveTopBarShowTray && trayListModel.count > 0
                implicitWidth: 1
                implicitHeight: Math.max(12, Math.round(topBarWin.effectiveBarHeight * 0.5))
                color: topBarWin.barBorderColor
                Layout.leftMargin: 3
                Layout.rightMargin: 3
            }

            // Indicador discreto de "Manter Tela Acesa" (só aparece quando bloqueio está impedido)
            BarPillButton {
                visible: topBarBackend.screenLockInhibited
                horizontalPadding: 6
                onClicked: topBarWin.toggleControlCenter()
                onMiddleClicked: topBarBackend.toggleScreenLockInhibited()

                Kirigami.Icon {
                    source: "object-unlocked-symbolic"
                    implicitWidth: Math.max(14, topBarWin.barIconPx - 1)
                    implicitHeight: Math.max(14, topBarWin.barIconPx - 1)
                    isMask: true
                    color: topBarWin.barAccent
                }
            }

            // Rede
            BarPillButton {
                horizontalPadding: 6
                onClicked: topBarWin.toggleControlCenter()

                Kirigami.Icon {
                    source: topBarBackend.networkIcon
                    implicitWidth: topBarWin.barIconPx
                    implicitHeight: topBarWin.barIconPx
                    isMask: true
                    color: topBarBackend.networkConnected ? topBarWin.barTextPrimary : topBarWin.barTextSecondary
                }
            }

            // Volume (com scroll direto na barra!)
            BarPillButton {
                horizontalPadding: 6
                onClicked: topBarWin.toggleControlCenter()
                onMiddleClicked: topBarBackend.toggleMute()

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: (ev) => {
                        var d = ev.angleDelta.y !== 0 ? ev.angleDelta.y : ev.pixelDelta.y
                        if (d !== 0) {
                            topBarBackend.adjustVolumeStep(d > 0 ? 1 : -1)
                            ev.accepted = true
                        }
                    }
                }

                Kirigami.Icon {
                    source: (topBarBackend.volumeMuted || topBarBackend.volumePercent === 0)
                            ? "audio-volume-muted-symbolic"
                            : (topBarBackend.volumePercent < 40 ? "audio-volume-low-symbolic" : "audio-volume-high-symbolic")
                    implicitWidth: topBarWin.barIconPx
                    implicitHeight: topBarWin.barIconPx
                    isMask: true
                    color: topBarBackend.volumeMuted ? topBarWin.barTextSecondary : topBarWin.barTextPrimary
                }
            }

            // Bateria (somente laptops)
            BarPillButton {
                visible: topBarBackend.hasBattery
                horizontalPadding: 6
                onClicked: topBarWin.toggleControlCenter()

                Row {
                    spacing: 4
                    Kirigami.Icon {
                        source: topBarBackend.batteryCharging ? "battery-charging-symbolic" : "battery-good-symbolic"
                        implicitWidth: topBarWin.barIconPx
                        implicitHeight: topBarWin.barIconPx
                        isMask: true
                        color: topBarBackend.batteryPercent <= 15 && !topBarBackend.batteryCharging ? "#FF6B6B" : topBarWin.barTextPrimary
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: topBarBackend.batteryPercent + "%"
                        color: topBarWin.barTextPrimary
                        font.pixelSize: topBarWin.barFontSecondaryPx
                        font.weight: Font.Medium
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }

            // Lupa Spotlight (abre Menu de Apps Liquid Glass no Hyprland ou KRunner no KDE)
            BarPillButton {
                visible: dock.liveTopBarShowSearch
                horizontalPadding: 6
                onClicked: {
                    topBarWin.closeAllPopups()
                    if (typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland) {
                        dock.toggleAppMenuGlobal()
                    } else {
                        topBarBackend.openSearch()
                    }
                }

                Kirigami.Icon {
                    source: "edit-find-symbolic"
                    implicitWidth: Math.max(14, topBarWin.barIconPx - 1)
                    implicitHeight: Math.max(14, topBarWin.barIconPx - 1)
                    isMask: true
                    color: topBarWin.barTextPrimary
                }
            }

            // Ícone do Centro de Controle (dois seletores estilo macOS)
            BarPillButton {
                horizontalPadding: 7
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "controlCenter")
                onClicked: topBarWin.toggleControlCenter()

                Item {
                    implicitWidth: Math.round(15 * topBarWin.barScale)
                    implicitHeight: Math.round(14 * topBarWin.barScale)

                    Item {
                        anchors.centerIn: parent
                        width: 15
                        height: 14
                        scale: Math.max(1.0, topBarWin.barScale)

                        // Pill superior (knob à esquerda)
                        Rectangle {
                            x: 0; y: 1
                            width: 15; height: 5.5; radius: 2.75
                            color: "transparent"
                            border.color: topBarWin.barTextPrimary
                            border.width: 1.2
                            Rectangle {
                                x: 1.2; anchors.verticalCenter: parent.verticalCenter
                                width: 3.4; height: 3.4; radius: 1.7
                                color: topBarWin.barTextPrimary
                            }
                        }
                        // Pill inferior (knob à direita)
                        Rectangle {
                            x: 0; y: 7.5
                            width: 15; height: 5.5; radius: 2.75
                            color: "transparent"
                            border.color: topBarWin.barTextPrimary
                            border.width: 1.2
                            Rectangle {
                                x: parent.width - width - 1.2; anchors.verticalCenter: parent.verticalCenter
                                width: 3.4; height: 3.4; radius: 1.7
                                color: topBarWin.barTextPrimary
                            }
                        }
                    }
                }
            }

            // Sino de Notificações (clique abre Central de Notificações; clique direito/meio alterna Não Perturbe)
            BarPillButton {
                visible: dock.liveTopBarShowNotifications
                horizontalPadding: 6
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "notifications")
                onClicked: topBarWin.toggleNotifications()
                onMiddleClicked: {
                    topBarBackend.toggleDoNotDisturb()
                    dock.liveTopBarDoNotDisturb = topBarBackend.doNotDisturb
                    dock.appSettings.topBarDoNotDisturb = dock.liveTopBarDoNotDisturb
                    if (typeof dock.appSettings.sync === "function") dock.appSettings.sync()
                }
                onRightClicked: {
                    topBarBackend.toggleDoNotDisturb()
                    dock.liveTopBarDoNotDisturb = topBarBackend.doNotDisturb
                    dock.appSettings.topBarDoNotDisturb = dock.liveTopBarDoNotDisturb
                    if (typeof dock.appSettings.sync === "function") dock.appSettings.sync()
                }

                Item {
                    implicitWidth: topBarWin.barIconPx + 1
                    implicitHeight: topBarWin.barIconPx

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        source: topBarBackend.doNotDisturb ? "notifications-disabled-symbolic" : "notifications-symbolic"
                        implicitWidth: topBarWin.barIconPx
                        implicitHeight: topBarWin.barIconPx
                        isMask: true
                        color: topBarBackend.doNotDisturb
                               ? topBarWin.barTextSecondary
                               : (topBarBackend.unreadNotificationCount > 0 ? topBarWin.barAccent : topBarWin.barTextPrimary)
                    }

                    Rectangle {
                        visible: !topBarBackend.doNotDisturb && topBarBackend.unreadNotificationCount > 0
                        anchors.right: parent.right
                        anchors.top: parent.top
                        width: Math.max(6, Math.round(6 * topBarWin.barScale))
                        height: width
                        radius: width / 2
                        color: topBarWin.barAccent
                    }
                }
            }

            // Chip inline discreto de clima ao vivo (quando ativado nas preferências)
            BarPillButton {
                id: weatherChipBtn
                visible: dock.liveTopBarShowWeather && topBarBackend.weatherLoaded
                horizontalPadding: Math.max(5, Math.round(6 * topBarWin.barScale))
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "calendar")
                onClicked: topBarWin.toggleCalendar(dock.liveTopBarClockPosition === 0 ? rightClockBtn : weatherChipBtn)

                Kirigami.Icon {
                    source: topBarBackend.weatherIconName || "weather-clear-symbolic"
                    implicitWidth: Math.max(14, topBarWin.barIconPx - 1)
                    implicitHeight: Math.max(14, topBarWin.barIconPx - 1)
                    isMask: false
                    smooth: true
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: topBarBackend.weatherTempC + "°"
                    color: topBarWin.barTextPrimary
                    font.pixelSize: topBarWin.barFontSecondaryPx
                    font.weight: Font.DemiBold
                    font.features: ({ "tnum": 1 })
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            // Relógio à direita (estilo macOS padrão)
            BarPillButton {
                id: rightClockBtn
                visible: dock.liveTopBarClockPosition === 0
                active: Boolean(topBarWin.popupHost && topBarWin.popupHost.visible && topBarWin.popupHost.activeView === "calendar")
                onClicked: topBarWin.toggleCalendar(rightClockBtn)

                TopBarClockLabel {}
            }
        }
    }

    // ────────────────────────── HOST ÚNICO DE POPUPS DA BARRA SUPERIOR ──────────────────────────
    // Compartilha 1 única QQuickWindow + 1 único contexto OpenGL/Mesa entre todos os popups;
    // após 25s fechado, descarrega o host inteiro devolvendo memória ao sistema.
    Timer {
        id: popupHostUnloadTimer
        interval: 25000
        repeat: false
        onTriggered: {
            if (popupHostLoader.active && (!popupHostLoader.item || !popupHostLoader.item.visible)) {
                popupHostLoader.active = false
                gc()
                taskBackend.trimMemory()
            }
        }
    }

    Loader {
        id: popupHostLoader
        active: false
        sourceComponent: DockTopBarPopupHost {
            dock: topBarWin.dock
            topBar: topBarWin
            backend: topBarBackend
            task: taskBackend
            onVisibleChanged: {
                if (visible) popupHostUnloadTimer.stop()
                else popupHostUnloadTimer.restart()
            }
        }
        onLoaded: {
            if (item && topBarWin._pendingHostRequest) {
                const req = topBarWin._pendingHostRequest
                topBarWin._pendingHostRequest = null
                item.openView(req.viewName, req.opts)
            }
        }
    }

    Loader {
        id: toastLoader
        active: dock.liveTopBarEnabled && typeof topBarBackend !== "undefined" && topBarBackend !== null
                && Number(topBarBackend.activeToast.id || 0) > 0
        sourceComponent: DockTopBarNotificationToast {
            dock: topBarWin.dock
            topBar: topBarWin
        }
    }

    Loader {
        id: osdLoader
        active: dock.liveTopBarEnabled && dock.liveTopBarShowOsd
                && typeof topBarBackend !== "undefined" && topBarBackend !== null
                && topBarBackend.osdState && topBarBackend.osdState.active === true
        sourceComponent: DockTopBarOsdWindow {
            dock: topBarWin.dock
            backend: topBarBackend
        }
    }

    // Tooltip click-through sob demanda para ícones da bandeja na Barra Superior (posicionado abaixo da barra)
    Loader {
        id: trayTipLoader
        active: dock.liveTopBarEnabled && topBarWin.hoveredTipShown
                && topBarWin.hoveredTipText.length > 0 && !topBarWin.anyPopupOpen
        sourceComponent: Component {
            Window {
                id: tipWin
                readonly property int tipW: Math.min(260, Math.max(48, Math.round(tipTxt.implicitWidth + 20)))
                readonly property int tipH: Math.max(24, Math.round(tipTxt.implicitHeight + 10))
                width: tipW
                height: tipH
                minimumWidth: width
                minimumHeight: height
                visible: false
                color: "transparent"
                flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput | Qt.NoDropShadowWindowHint
                transientParent: null

                function syncTipPos() {
                    if (typeof topBarBackend === "undefined" || !topBarBackend) {
                        return
                    }
                    const screenW = (dock && dock.screen) ? dock.screen.width : 1920
                    const leftM = Math.max(8, Math.min(screenW - tipW - 8, Math.round(topBarWin.hoveredTipCenterX - (tipW * 0.5))))
                    topBarBackend.positionTopBarPopup(tipWin, leftM, topBarWin.popupTopOffset(), false, 0, tipW, tipH, false)
                }

                Component.onCompleted: {
                    if (typeof topBarBackend !== "undefined" && topBarBackend) {
                        topBarBackend.initTopBarPopup(tipWin, "agildodock-topbar-tip", true)
                        syncTipPos()
                    }
                    tipWin.show()
                }
                onWidthChanged: syncTipPos()
                Connections {
                    target: topBarWin
                    function onHoveredTipCenterXChanged() { tipWin.syncTipPos() }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: 8
                    color: dock.themeMenuBg
                    border.color: topBarWin.barBorderColor
                    border.width: 1

                    Text {
                        id: tipTxt
                        anchors.centerIn: parent
                        width: Math.min(240, implicitWidth)
                        text: topBarWin.hoveredTipText
                        color: topBarWin.barTextPrimary
                        font.pixelSize: Math.max(12, Math.round(12.5 * topBarWin.barScale))
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }

    // Relógio formatado com data suave e hora em destaque tabular
    component TopBarClockLabel: Row {
        spacing: Math.max(5, Math.round(6 * topBarWin.barScale))

        Text {
            text: topBarWin.clockDateText
            color: topBarWin.barTextSecondary
            font.pixelSize: Math.max(12, topBarWin.barFontPrimaryPx - 2)
            font.weight: Font.Medium
            anchors.verticalCenter: parent.verticalCenter
        }

        Rectangle {
            width: Math.max(3, Math.round(3 * topBarWin.barScale))
            height: width
            radius: width / 2
            color: topBarWin.barTextSecondary
            opacity: 0.45
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            text: topBarWin.clockTimeText
            color: topBarWin.barTextPrimary
            font.pixelSize: topBarWin.barFontPrimaryPx
            font.weight: Font.Bold
            font.features: ({ "tnum": 1 })
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    // Micro-chip vítreo para métricas do Monitor de Hardware
    component HwMetricChip: Rectangle {
        id: hwChip
        property string labelText: ""
        property string valueText: "--"
        property color accentColor: "#38BDF8"
        property color valueColor: "#38BDF8"
        property bool elevated: false
        property int minValueWidth: 28
        property int valuePixelSize: topBarWin.barHwValuePx

        readonly property int chipPadX: Math.max(5, Math.round(6 * topBarWin.barScale))

        implicitWidth: hwChipRow.implicitWidth + chipPadX * 2
        implicitHeight: Math.max(18, Math.min(topBarWin.effectiveBarHeight - 4, Math.round(21 * topBarWin.barScale)))
        radius: Math.round(implicitHeight / 2)
        color: Qt.rgba(accentColor.r, accentColor.g, accentColor.b,
                       elevated ? 0.20 : ((topBarWin.isLightTheme || topBarWin.adaptiveDarkInk) ? 0.11 : 0.12))
        border.width: 1
        border.color: Qt.rgba(accentColor.r, accentColor.g, accentColor.b,
                              elevated ? 0.55 : ((topBarWin.isLightTheme || topBarWin.adaptiveDarkInk) ? 0.26 : 0.24))
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined

        Row {
            id: hwChipRow
            anchors.centerIn: parent
            spacing: Math.max(3, Math.round(4 * topBarWin.barScale))

            Item {
                readonly property int dotPx: Math.max(4, Math.round(5 * topBarWin.barScale))
                width: dotPx
                height: dotPx
                anchors.verticalCenter: parent.verticalCenter

                Rectangle {
                    visible: hwChip.elevated
                    anchors.centerIn: parent
                    width: parent.width + 4
                    height: width
                    radius: width / 2
                    color: hwChip.accentColor
                    opacity: 0.35
                }

                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: hwChip.accentColor
                }
            }

            Text {
                text: hwChip.labelText
                color: hwChip.elevated ? hwChip.accentColor : topBarWin.barTextSecondary
                font.pixelSize: topBarWin.barHwLabelPx
                font.weight: Font.DemiBold
                opacity: 0.88
                anchors.verticalCenter: parent.verticalCenter
            }

            Text {
                text: hwChip.valueText
                color: hwChip.valueColor
                font.pixelSize: hwChip.valuePixelSize
                font.weight: Font.Bold
                font.features: ({ "tnum": 1 })
                width: Math.max(implicitWidth, hwChip.minValueWidth)
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    // Botão pill reutilizável da barra superior
    component BarPillButton: Rectangle {
        id: pill
        default property alias innerContent: innerBox.data
        property bool active: false
        property int horizontalPadding: Math.max(6, Math.round(8 * topBarWin.barScale))
        property real maxContentWidth: 9999
        property color idleColor: "transparent"
        property color idleBorderColor: "transparent"
        property string backdropImageUrl: ""
        readonly property bool hovered: pillMa.containsMouse
        signal clicked()
        signal middleClicked()
        signal rightClicked()
        signal entered()

        implicitWidth: Math.min(maxContentWidth, innerBox.implicitWidth + horizontalPadding * 2)
        implicitHeight: Math.max(20, topBarWin.effectiveBarHeight - 2)
        radius: Math.min(Math.round(9 * topBarWin.barScale), Math.round(implicitHeight / 2))
        color: active ? topBarWin.pillActiveColor : (pillMa.containsMouse ? topBarWin.pillHoverColor : idleColor)
        border.width: 1
        border.color: active
                      ? topBarWin.pillBorderColor
                      : (pillMa.containsMouse
                         ? Qt.rgba(topBarWin.pillBorderColor.r, topBarWin.pillBorderColor.g, topBarWin.pillBorderColor.b, 0.70)
                         : idleBorderColor)
        scale: pillMa.pressed ? 0.96 : 1.0
        clip: true
        Layout.alignment: Qt.AlignVCenter

        Behavior on color { ColorAnimation { duration: 90 } }
        Behavior on border.color { ColorAnimation { duration: 90 } }
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

        // Brilho ambiente opcional de miniatura (Dynamic Island Mídia)
        Item {
            anchors.fill: parent
            visible: pill.backdropImageUrl.length > 0 && pillBgImg.status === Image.Ready
            opacity: pill.hovered || pill.active ? 0.22 : 0.14

            Image {
                id: pillBgImg
                anchors.fill: parent
                source: pill.backdropImageUrl
                sourceSize: Qt.size(24, 24)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                smooth: true
            }

            Rectangle {
                id: pillFadeRect
                anchors.fill: parent
                readonly property color tintBase: (topBarWin.isLightTheme || topBarWin.adaptiveDarkInk)
                                                  ? Qt.rgba(0.95, 0.96, 0.99, 1.0)
                                                  : Qt.rgba(0.05, 0.06, 0.09, 1.0)
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Qt.rgba(pillFadeRect.tintBase.r, pillFadeRect.tintBase.g, pillFadeRect.tintBase.b, 0.78) }
                    GradientStop { position: 0.35; color: Qt.rgba(pillFadeRect.tintBase.r, pillFadeRect.tintBase.g, pillFadeRect.tintBase.b, 0.25) }
                    GradientStop { position: 1.0; color: Qt.rgba(pillFadeRect.tintBase.r, pillFadeRect.tintBase.g, pillFadeRect.tintBase.b, 0.85) }
                }
            }
        }

        Row {
            id: innerBox
            anchors.centerIn: parent
            spacing: 5
        }

        MouseArea {
            id: pillMa
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onEntered: pill.entered()
            onClicked: (mouse) => {
                if (mouse.button === Qt.RightButton) pill.rightClicked()
                else if (mouse.button === Qt.MiddleButton) pill.middleClicked()
                else pill.clicked()
            }
        }
    }
}
