import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami

// Faixa direita do modo Barra de Tarefas (estilo Windows 11):
// Monitor de hardware compacto (opcional), Bandeja do Sistema (SNI),
// Pílula de Acesso Rápido (Rede/Volume/Bateria -> Centro de Controle),
// Sino de Notificações e Relógio/Data de 2 linhas (-> Calendário).
// Todas as larguras são independentes de axisFitFactor para evitar ciclos de binding.
Item {
    id: rightZoneRoot

    required property var dock

    readonly property var popupHost: popupHostLoader.item
    readonly property bool anyPopupOpen: Boolean(popupHost && popupHost.visible)
    readonly property bool zoneHovered: zoneHoverHandler.hovered
    readonly property bool isLightTheme: dock.liveThemeMode === 1
    readonly property color textPrimary: dock.themeTextPrimary
    readonly property color textSecondary: dock.themeTextSecondary
    readonly property color dividerColor: dock.themeDivider
    readonly property color pillHoverColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(1, 1, 1, 0.12)
    readonly property color pillActiveColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.20)
    readonly property int pillHeightPx: Math.max(26, Math.min(40, Math.round(dock.liveDockThickness * 0.74)))
    readonly property int maxInlineTrayIcons: 2

    property string clockTimeText: ""
    property string clockDateText: ""
    property real pendingTrayPopupX: 0
    property bool _awaitingTrayMenu: false
    property var _pendingHostRequest: null
    property Item _tipOwner: null

    function showZoneTip(owner, text) {
        if (!owner || !text || text.length === 0 || rightZoneRoot.anyPopupOpen) {
            hideZoneTip(owner)
            return
        }
        _tipOwner = owner
        dock.showDockIconTip(owner, text, "", dock.accentFocus, "", null)
    }

    function hideZoneTip(owner) {
        if (!owner || _tipOwner === owner) {
            _tipOwner = null
            dock.hideDockIconTip()
        }
    }

    onAnyPopupOpenChanged: {
        if (anyPopupOpen) {
            hideZoneTip(null)
        }
    }

    width: rightRow.implicitWidth
    implicitWidth: rightRow.implicitWidth
    implicitHeight: pillHeightPx

    ListModel {
        id: trayListModel
    }

    function updateClockText() {
        var now = new Date()
        var loc = Qt.locale()
        var fmtMode = dock.liveTopBarClockFormat
        var use12h = (fmtMode === 2) || (fmtMode === 0 && /[aA]/.test(loc.timeFormat(Locale.ShortFormat)))
        var timePattern = use12h
            ? (dock.liveTopBarShowSeconds ? "h:mm:ss AP" : "h:mm AP")
            : (dock.liveTopBarShowSeconds ? "HH:mm:ss" : "HH:mm")
        clockTimeText = now.toLocaleTimeString(loc, timePattern)
        clockDateText = now.toLocaleDateString(loc, Locale.ShortFormat)
    }

    function syncTrayListModel() {
        var raw = (typeof topBarBackend !== "undefined" && topBarBackend && topBarBackend.trayItems) ? topBarBackend.trayItems : []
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
        if (trayListModel.count <= rightZoneRoot.maxInlineTrayIcons
                && popupHost && popupHost.visible && popupHost.activeView === "trayOverflow") {
            popupHost.closeHost()
        }
    }

    function popupEdgeOffset() {
        return Math.round(dock.effectiveBarThickness + (dock.liveDockMargin * dock.liveScaleFactor) + 8)
    }

    function openHostView(viewName, opts) {
        popupHostUnloadTimer.stop()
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

    function toggleControlCenter() {
        if (popupHost && popupHost.visible && popupHost.activeView === "controlCenter") {
            popupHost.closeHost()
            return
        }
        openHostView("controlCenter", {
            marginLeft: 0,
            marginTop: popupEdgeOffset(),
            anchorRight: true,
            anchorBottom: dock.liveDockEdge !== 1,
            marginRight: 8
        })
    }

    function toggleNotifications() {
        if (popupHost && popupHost.visible && popupHost.activeView === "notifications") {
            popupHost.closeHost()
            return
        }
        openHostView("notifications", {
            marginLeft: 0,
            marginTop: popupEdgeOffset(),
            anchorRight: true,
            anchorBottom: dock.liveDockEdge !== 1,
            marginRight: 8
        })
    }

    function toggleCalendar() {
        if (popupHost && popupHost.visible && popupHost.activeView === "calendar") {
            popupHost.closeHost()
            return
        }
        openHostView("calendar", {
            marginLeft: 0,
            marginTop: popupEdgeOffset(),
            anchorRight: true,
            anchorBottom: dock.liveDockEdge !== 1,
            marginRight: 8
        })
    }

    function toggleHardwarePopup(hwBtn) {
        if (popupHost && popupHost.visible && popupHost.activeView === "hardware") {
            popupHost.closeHost()
            return
        }
        var rightM = 8
        if (hwBtn && rightZoneRoot.Window.window) {
            var pt = hwBtn.mapToItem(null, hwBtn.width / 2, 0)
            rightM = Math.max(8, Math.round((rightZoneRoot.Window.window.width - pt.x) - 164))
        }
        openHostView("hardware", {
            marginLeft: 0,
            marginTop: popupEdgeOffset(),
            anchorRight: true,
            anchorBottom: dock.liveDockEdge !== 1,
            marginRight: rightM
        })
    }

    function toggleTrayOverflow(btn) {
        if (popupHost && popupHost.visible && popupHost.activeView === "trayOverflow") {
            popupHost.closeHost()
            return
        }
        var rightM = 8
        if (btn && rightZoneRoot.Window.window) {
            var pt = btn.mapToItem(null, btn.width / 2, 0)
            rightM = Math.max(8, Math.round((rightZoneRoot.Window.window.width - pt.x) - 82))
        }
        openHostView("trayOverflow", {
            marginLeft: 0,
            marginTop: popupEdgeOffset(),
            anchorRight: true,
            anchorBottom: dock.liveDockEdge !== 1,
            marginRight: rightM
        })
    }

    HoverHandler {
        id: zoneHoverHandler
    }

    Timer {
        id: clockTimer
        interval: dock.liveTopBarShowSeconds ? 1000 : 15000
        running: rightZoneRoot.visible && !dock.dockRetracted
        repeat: true
        onTriggered: rightZoneRoot.updateClockText()
    }

    Timer {
        id: trayMenuTimeoutTimer
        interval: 2000
        repeat: false
        onTriggered: rightZoneRoot._awaitingTrayMenu = false
    }

    Connections {
        target: topBarBackend
        function onTrayItemsChanged() {
            rightZoneRoot.syncTrayListModel()
        }
        function onTrayMenuReady(service, menuPath) {
            if (!rightZoneRoot._awaitingTrayMenu) {
                return
            }
            rightZoneRoot._awaitingTrayMenu = false
            trayMenuTimeoutTimer.stop()
            var winW = rightZoneRoot.Window.window ? rightZoneRoot.Window.window.width : dock.width
            var rightEdge = Math.max(8, Math.round((winW - rightZoneRoot.pendingTrayPopupX) - 120))
            rightZoneRoot.openHostView("menu", {
                menuMode: "dbusmenu",
                marginLeft: 0,
                marginTop: rightZoneRoot.popupEdgeOffset(),
                anchorRight: true,
                anchorBottom: dock.liveDockEdge !== 1,
                marginRight: Math.max(8, rightEdge),
                menuId: -2
            })
        }
    }

    Connections {
        target: dock
        function onLiveTopBarShowSecondsChanged() {
            rightZoneRoot.updateClockText()
        }
        function onLiveTopBarClockFormatChanged() {
            rightZoneRoot.updateClockText()
        }
        function onDockRetractedChanged() {
            if (!dock.dockRetracted) {
                rightZoneRoot.updateClockText()
            }
            if (!dock.liveTopBarEnabled && typeof topBarBackend !== "undefined" && topBarBackend) {
                topBarBackend.setBarSurfaceHidden(!rightZoneRoot.visible || dock.dockRetracted)
            }
        }
    }

    onVisibleChanged: {
        if (!dock.liveTopBarEnabled && typeof topBarBackend !== "undefined" && topBarBackend) {
            topBarBackend.setBarSurfaceHidden(!visible || dock.dockRetracted)
        }
    }

    Component.onCompleted: {
        updateClockText()
        syncTrayListModel()
    }

    RowLayout {
        id: rightRow
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        // Pílula do Modo Foco / Pomodoro (visível apenas quando rodando)
        TaskbarPillButton {
            visible: topBarBackend.focusRunning
            horizontalPadding: 7
            active: Boolean(rightZoneRoot.popupHost && rightZoneRoot.popupHost.visible && rightZoneRoot.popupHost.activeView === "calendar")
            onClicked: rightZoneRoot.toggleCalendar()
            onMiddleClicked: topBarBackend.togglePauseFocusTimer()
            onRightClicked: topBarBackend.stopFocusTimer()

            Kirigami.Icon {
                source: topBarBackend.focusPaused ? "media-playback-pause-symbolic" : "chronometer-symbolic"
                implicitWidth: 14
                implicitHeight: 14
                isMask: true
                color: dock.accentFocus
            }
            Text {
                text: topBarBackend.focusTimeText
                color: dock.accentFocus
                font.pixelSize: 12
                font.weight: Font.Bold
                font.features: ({ "tnum": 1 })
                width: 40
                horizontalAlignment: Text.AlignHCenter
            }
        }

        // Monitor de Hardware compacto (CPU + RAM em 2 linhas, largura fixa)
        TaskbarPillButton {
            id: hwMonitorBtn
            readonly property var hw: topBarBackend.hardware
            readonly property color tempCoolColor: rightZoneRoot.isLightTheme ? "#0284C7" : "#38BDF8"
            function colorForTemp(c) {
                if (c >= 85) return "#FF5C5C"
                if (c >= 72) return "#F59E0B"
                return tempCoolColor
            }
            visible: dock.liveTopBarShowHardwareMonitor && hw !== null
            horizontalPadding: 6
            active: Boolean(rightZoneRoot.popupHost && rightZoneRoot.popupHost.visible && rightZoneRoot.popupHost.activeView === "hardware")
            onClicked: rightZoneRoot.toggleHardwarePopup(hwMonitorBtn)
            onMiddleClicked: if (hw) hw.refreshNow()

            Row {
                spacing: 6

                Column {
                    width: 28
                    spacing: -1
                    anchors.verticalCenter: parent.verticalCenter
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: "CPU"
                        color: hwMonitorBtn.hw && hwMonitorBtn.hw.hasCpuTemp
                               ? hwMonitorBtn.colorForTemp(hwMonitorBtn.hw.cpuTempC)
                               : hwMonitorBtn.tempCoolColor
                        font.pixelSize: 8
                        font.weight: Font.Bold
                    }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: hwMonitorBtn.hw
                              ? (hwMonitorBtn.hw.hasCpuTemp ? (hwMonitorBtn.hw.cpuTempC + "°") : (hwMonitorBtn.hw.cpuUsagePercent + "%"))
                              : "--"
                        color: hwMonitorBtn.hw && hwMonitorBtn.hw.hasCpuTemp
                               ? hwMonitorBtn.colorForTemp(hwMonitorBtn.hw.cpuTempC)
                               : hwMonitorBtn.tempCoolColor
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.features: ({ "tnum": 1 })
                    }
                }

                Column {
                    width: 30
                    spacing: -1
                    anchors.verticalCenter: parent.verticalCenter
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: "RAM"
                        color: hwMonitorBtn.hw && hwMonitorBtn.hw.ramPercent >= 88 ? "#FF5C5C" : rightZoneRoot.textPrimary
                        font.pixelSize: 8
                        font.weight: Font.Bold
                    }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: (hwMonitorBtn.hw ? hwMonitorBtn.hw.ramPercent : 0) + "%"
                        color: hwMonitorBtn.hw && hwMonitorBtn.hw.ramPercent >= 88 ? "#FF5C5C" : rightZoneRoot.textPrimary
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.features: ({ "tnum": 1 })
                    }
                }
            }
        }

        // Bandeja do Sistema (SNI)
        Row {
            visible: dock.liveTopBarShowTray && trayListModel.count > 0
            spacing: 2
            Layout.alignment: Qt.AlignVCenter

            TaskbarPillButton {
                id: trayOverflowBtn
                visible: trayListModel.count > rightZoneRoot.maxInlineTrayIcons
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                horizontalPadding: 4
                active: Boolean(rightZoneRoot.popupHost && rightZoneRoot.popupHost.visible && rightZoneRoot.popupHost.activeView === "trayOverflow")
                onHoveredChanged: {
                    if (hovered) rightZoneRoot.showZoneTip(trayOverflowBtn, qsTr("Ícones ocultos"))
                    else rightZoneRoot.hideZoneTip(trayOverflowBtn)
                }
                onClicked: {
                    rightZoneRoot.hideZoneTip(null)
                    rightZoneRoot.toggleTrayOverflow(trayOverflowBtn)
                }

                Kirigami.Icon {
                    source: trayOverflowBtn.active ? "arrow-down-symbolic" : "arrow-up-symbolic"
                    implicitWidth: 12
                    implicitHeight: 12
                    isMask: true
                    color: rightZoneRoot.textPrimary
                }
            }

            Repeater {
                model: dock.liveTopBarShowTray ? trayListModel : null
                delegate: TaskbarPillButton {
                    id: trayBtn
                    visible: index < rightZoneRoot.maxInlineTrayIcons
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                    horizontalPadding: 4
                    readonly property string tipTitle: model.title

                    onHoveredChanged: {
                        if (hovered) rightZoneRoot.showZoneTip(trayBtn, tipTitle)
                        else rightZoneRoot.hideZoneTip(trayBtn)
                    }
                    onTipTitleChanged: {
                        if (trayBtn.hovered) rightZoneRoot.showZoneTip(trayBtn, tipTitle)
                    }

                    onClicked: {
                        rightZoneRoot.hideZoneTip(null)
                        var pt = trayBtn.mapToItem(null, trayBtn.width / 2, 0)
                        var sc = dock.screen
                        var gx = Math.round((sc ? sc.virtualX : 0) + pt.x)
                        var gy = Math.round((sc ? sc.virtualY : 0) + (dock.liveDockEdge === 1 ? pt.y : ((sc ? sc.height : dock.height) - dock.height + pt.y)))
                        rightZoneRoot.pendingTrayPopupX = pt.x
                        if (model.itemIsMenu === true) {
                            rightZoneRoot._awaitingTrayMenu = true
                            trayMenuTimeoutTimer.restart()
                        }
                        topBarBackend.activateTrayItem(model.service, model.path, gx, gy)
                    }
                    onMiddleClicked: {
                        rightZoneRoot.hideZoneTip(null)
                        var pt = trayBtn.mapToItem(null, trayBtn.width / 2, 0)
                        var sc = dock.screen
                        var gx = Math.round((sc ? sc.virtualX : 0) + pt.x)
                        var gy = Math.round((sc ? sc.virtualY : 0) + (dock.liveDockEdge === 1 ? pt.y : ((sc ? sc.height : dock.height) - dock.height + pt.y)))
                        topBarBackend.secondaryActivateTrayItem(model.service, model.path, gx, gy)
                    }
                    onRightClicked: {
                        rightZoneRoot.hideZoneTip(null)
                        var pt = trayBtn.mapToItem(null, trayBtn.width / 2, 0)
                        var sc = dock.screen
                        var gx = Math.round((sc ? sc.virtualX : 0) + pt.x)
                        var gy = Math.round((sc ? sc.virtualY : 0) + (dock.liveDockEdge === 1 ? pt.y : ((sc ? sc.height : dock.height) - dock.height + pt.y)))
                        rightZoneRoot.pendingTrayPopupX = pt.x
                        rightZoneRoot._awaitingTrayMenu = true
                        trayMenuTimeoutTimer.restart()
                        topBarBackend.openTrayContextMenu(model.service, model.path, gx, gy)
                    }

                    Item {
                        implicitWidth: 16
                        implicitHeight: 16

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
                            visible: trayBtn.visible && model.hasPixmap === true && status === Image.Ready
                            source: (trayBtn.visible && model.hasPixmap === true)
                                    ? ("image://sniicon/" + encodeURIComponent(model.key) + "?r=" + model.pixmapRev)
                                    : ""
                            sourceSize: Qt.size(Math.round(16 * Screen.devicePixelRatio),
                                                Math.round(16 * Screen.devicePixelRatio))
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
            implicitHeight: 16
            color: rightZoneRoot.dividerColor
            Layout.leftMargin: 3
            Layout.rightMargin: 3
            Layout.alignment: Qt.AlignVCenter
        }

        // Pílula unificada estilo Windows 11: Configurações Rápidas (Rede, Volume, Bateria -> Centro de Controle)
        TaskbarPillButton {
            id: quickSettingsBtn
            horizontalPadding: 7
            active: Boolean(rightZoneRoot.popupHost && rightZoneRoot.popupHost.visible && rightZoneRoot.popupHost.activeView === "controlCenter")
            onClicked: rightZoneRoot.toggleControlCenter()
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

            Row {
                spacing: 7

                Kirigami.Icon {
                    visible: topBarBackend.screenLockInhibited
                    source: "object-unlocked-symbolic"
                    implicitWidth: 15
                    implicitHeight: 15
                    isMask: true
                    color: dock.accentFocus
                    anchors.verticalCenter: parent.verticalCenter
                }

                Kirigami.Icon {
                    source: topBarBackend.networkIcon
                    implicitWidth: 16
                    implicitHeight: 16
                    isMask: true
                    color: topBarBackend.networkConnected ? rightZoneRoot.textPrimary : rightZoneRoot.textSecondary
                    anchors.verticalCenter: parent.verticalCenter
                }

                Kirigami.Icon {
                    source: (topBarBackend.volumeMuted || topBarBackend.volumePercent === 0)
                            ? "audio-volume-muted-symbolic"
                            : (topBarBackend.volumePercent < 40 ? "audio-volume-low-symbolic" : "audio-volume-high-symbolic")
                    implicitWidth: 16
                    implicitHeight: 16
                    isMask: true
                    color: topBarBackend.volumeMuted ? rightZoneRoot.textSecondary : rightZoneRoot.textPrimary
                    anchors.verticalCenter: parent.verticalCenter
                }

                Row {
                    visible: topBarBackend.hasBattery
                    spacing: 3
                    anchors.verticalCenter: parent.verticalCenter

                    Kirigami.Icon {
                        source: topBarBackend.batteryCharging ? "battery-charging-symbolic" : "battery-good-symbolic"
                        implicitWidth: 16
                        implicitHeight: 16
                        isMask: true
                        color: topBarBackend.batteryPercent <= 15 && !topBarBackend.batteryCharging ? "#FF6B6B" : rightZoneRoot.textPrimary
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: topBarBackend.batteryPercent + "%"
                        color: rightZoneRoot.textPrimary
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
        }

        // Sino de Notificações (clique abre Central de Notificações; clique direito/meio alterna Não Perturbe)
        TaskbarPillButton {
            visible: dock.liveTopBarShowNotifications
            horizontalPadding: 6
            active: Boolean(rightZoneRoot.popupHost && rightZoneRoot.popupHost.visible && rightZoneRoot.popupHost.activeView === "notifications")
            onClicked: rightZoneRoot.toggleNotifications()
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
                implicitWidth: 16
                implicitHeight: 16

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: topBarBackend.doNotDisturb ? "notifications-disabled-symbolic" : "notifications-symbolic"
                    implicitWidth: 15
                    implicitHeight: 15
                    isMask: true
                    color: topBarBackend.doNotDisturb
                           ? rightZoneRoot.textSecondary
                           : (topBarBackend.unreadNotificationCount > 0 ? dock.accentFocus : rightZoneRoot.textPrimary)
                }

                Rectangle {
                    visible: !topBarBackend.doNotDisturb && topBarBackend.unreadNotificationCount > 0
                    anchors.right: parent.right
                    anchors.top: parent.top
                    width: 6
                    height: 6
                    radius: 3
                    color: dock.accentFocus
                }
            }
        }

        // Relógio e Data empilhados em 2 linhas (estilo Windows 11, abre Calendário para cima)
        TaskbarPillButton {
            id: clockDateBtn
            horizontalPadding: 8
            active: Boolean(rightZoneRoot.popupHost && rightZoneRoot.popupHost.visible && rightZoneRoot.popupHost.activeView === "calendar")
            onClicked: rightZoneRoot.toggleCalendar()

            Column {
                id: clockCol
                width: Math.max(clockTimeTxt.implicitWidth, clockDateTxt.implicitWidth)
                spacing: 0

                Text {
                    id: clockTimeTxt
                    width: clockCol.width
                    horizontalAlignment: Text.AlignRight
                    text: rightZoneRoot.clockTimeText
                    color: rightZoneRoot.textPrimary
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    font.features: ({ "tnum": 1 })
                }

                Text {
                    id: clockDateTxt
                    width: clockCol.width
                    horizontalAlignment: Text.AlignRight
                    text: rightZoneRoot.clockDateText
                    color: rightZoneRoot.textSecondary
                    font.pixelSize: 10
                    font.weight: Font.Normal
                    font.features: ({ "tnum": 1 })
                }
            }
        }

        // Faixa fina "Mostrar área de trabalho" no canto direito (estilo Windows 11)
        Rectangle {
            id: showDesktopStrip
            visible: typeof topBarBackend === "undefined" || !topBarBackend || topBarBackend.showDesktopSupported
            implicitWidth: 10
            implicitHeight: rightZoneRoot.pillHeightPx
            radius: 3
            color: showDesktopMa.containsMouse ? rightZoneRoot.pillHoverColor : "transparent"
            Layout.leftMargin: 2
            Layout.alignment: Qt.AlignVCenter

            Behavior on color { ColorAnimation { duration: 90 } }

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.topMargin: 4
                anchors.bottomMargin: 4
                width: 1
                color: rightZoneRoot.dividerColor
            }

            MouseArea {
                id: showDesktopMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onContainsMouseChanged: {
                    if (containsMouse) rightZoneRoot.showZoneTip(showDesktopStrip, qsTr("Mostrar área de trabalho"))
                    else rightZoneRoot.hideZoneTip(showDesktopStrip)
                }
                onClicked: {
                    rightZoneRoot.hideZoneTip(null)
                    topBarBackend.toggleShowDesktop()
                }
            }
        }
    }

    // Host único compartilhado de popups quando a Barra Superior não está em uso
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
            dock: rightZoneRoot.dock
            topBar: null
            backend: topBarBackend
            task: taskBackend
            onVisibleChanged: {
                if (visible) popupHostUnloadTimer.stop()
                else popupHostUnloadTimer.restart()
            }
        }
        onLoaded: {
            if (item && rightZoneRoot._pendingHostRequest) {
                var req = rightZoneRoot._pendingHostRequest
                rightZoneRoot._pendingHostRequest = null
                item.openView(req.viewName, req.opts)
            }
        }
    }

    // Toast de notificações e OSD apenas quando a Barra Superior separada estiver desligada
    Loader {
        id: toastLoader
        active: !dock.liveTopBarEnabled && dock.isTaskbarMode
                && typeof topBarBackend !== "undefined" && topBarBackend !== null
                && Number(topBarBackend.activeToast.id || 0) > 0
        sourceComponent: DockTopBarNotificationToast {
            dock: rightZoneRoot.dock
            topBar: null
        }
    }

    Loader {
        id: osdLoader
        active: !dock.liveTopBarEnabled && dock.isTaskbarMode && dock.liveTopBarShowOsd
                && typeof topBarBackend !== "undefined" && topBarBackend !== null
                && topBarBackend.osdState && topBarBackend.osdState.active === true
        sourceComponent: DockTopBarOsdWindow {
            dock: rightZoneRoot.dock
            backend: topBarBackend
        }
    }

    component TaskbarPillButton: Rectangle {
        id: pill
        default property alias innerContent: innerBox.data
        property bool active: false
        property int horizontalPadding: 6
        readonly property bool hovered: pillMa.containsMouse
        signal clicked()
        signal middleClicked()
        signal rightClicked()

        implicitWidth: innerBox.implicitWidth + horizontalPadding * 2
        implicitHeight: rightZoneRoot.pillHeightPx
        radius: 6
        color: active ? rightZoneRoot.pillActiveColor : (pillMa.containsMouse ? rightZoneRoot.pillHoverColor : "transparent")
        Layout.alignment: Qt.AlignVCenter

        Behavior on color { ColorAnimation { duration: 90 } }

        Row {
            id: innerBox
            anchors.centerIn: parent
            spacing: 4
        }

        MouseArea {
            id: pillMa
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: (mouse) => {
                if (mouse.button === Qt.RightButton) pill.rightClicked()
                else if (mouse.button === Qt.MiddleButton) pill.middleClicked()
                else pill.clicked()
            }
        }
    }
}
