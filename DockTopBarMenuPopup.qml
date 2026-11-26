import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami

// Menu flutuante Liquid Glass compartilhado pela Barra Superior:
// modo "system" (Menu da Distro), "app" (App em foco), "dbusmenu" (Menu Global / Tray SNI) e "bar" (Configuração rápida).
Window {
    id: popupWin

    required property var dock
    required property var topBar

    property string menuMode: "system" // "system" | "app" | "dbusmenu" | "bar"
    property int openTopMenuId: -1
    property var submenuStack: [] // para submenus aninhados no dbusmenu
    property string submenuTitle: ""
    property int pendingNestedSubmenuId: -1
    property string pendingNestedSubmenuTitle: ""
    property real anchorMarginLeft: 8
    property real anchorMarginTop: 34
    property bool anchorToRight: false
    property real anchorMarginRight: 8

    readonly property bool isLightTheme: dock.liveThemeMode === 1
    readonly property bool isLiquidGlassStyle: dock.liveBg3dStyle !== 0 && dock.livePresetName === "Liquid Glass"

    readonly property color panelBgColor: {
        if (isLiquidGlassStyle) {
            return isLightTheme ? Qt.rgba(0.96, 0.97, 0.99, 0.72) : Qt.rgba(0.08, 0.09, 0.12, 0.64)
        }
        return dock.themeMenuBg
    }
    readonly property color panelBorderColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.18)
    readonly property color panelInnerRimColor: isLightTheme ? Qt.rgba(1, 1, 1, 0.45) : Qt.rgba(1, 1, 1, 0.08)
    readonly property color separatorColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.11)
    readonly property color dangerColor: isLightTheme ? "#DC2626" : "#FF6B6B"
    readonly property color dangerHoverBg: isLightTheme ? Qt.rgba(0.86, 0.15, 0.15, 0.12) : Qt.rgba(1.0, 0.36, 0.36, 0.18)

    readonly property real padW: 7
    readonly property real padH: 7
    readonly property real shadowPad: 10
    readonly property real rowH: 30
    readonly property real contentW: menuMode === "dbusmenu" ? 264 : 254
    readonly property real maxListH: 520

    readonly property var currentDbusItems: {
        if (submenuStack && submenuStack.length > 0) {
            return submenuStack[submenuStack.length - 1].items || []
        }
        return (typeof topBarBackend !== "undefined" && topBarBackend && topBarBackend.popupMenuItems)
            ? topBarBackend.popupMenuItems
            : []
    }

    readonly property real contentH: {
        if (menuMode === "dbusmenu") {
            var total = padH * 2
            if (submenuStack.length > 0) total += rowH + 9
            var arr = currentDbusItems || []
            if (arr.length === 0) return Math.max(48, total + 34)
            for (var i = 0; i < arr.length; ++i) {
                total += (arr[i] && arr[i].isSeparator === true) ? 9 : (rowH + 2)
            }
            return Math.min(maxListH, Math.max(44, total))
        }
        return Math.max(44, Math.round(staticColumn.implicitHeight + padH * 2))
    }

    width: Math.round(contentW + padW * 2 + shadowPad * 2)
    height: Math.round(contentH + shadowPad * 2)
    minimumWidth: width
    minimumHeight: height
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
    color: "transparent"
    transientParent: null

    function applyPopupBlur() {
        if (!visible || typeof topBarBackend === "undefined" || !topBarBackend) {
            return
        }
        if (panelRect.width > 10 && panelRect.height > 10) {
            topBarBackend.setTopBarBlur(
                popupWin, true,
                Math.round(panelRect.x),
                Math.round(panelRect.y),
                Math.round(panelRect.width),
                Math.round(panelRect.height),
                Math.round(panelRect.radius)
            )
        }
    }

    Timer {
        id: blurSettleTimer
        interval: 40
        repeat: false
        onTriggered: popupWin.applyPopupBlur()
    }

    Timer {
        id: openGraceTimer
        interval: 180
        repeat: false
    }

    Timer {
        id: focusDismissTimer
        interval: 80
        repeat: false
        onTriggered: {
            if (popupWin.visible && !popupWin.active) {
                popupWin.closePopup()
            }
        }
    }

    Component.onCompleted: {
        if (typeof topBarBackend !== "undefined" && topBarBackend) {
            topBarBackend.initTopBarPopup(popupWin, "agildodock-topbar-menu")
        }
    }

    Connections {
        target: topBarBackend
        function onNestedSubmenuReady(submenuId, items) {
            if (popupWin.visible && popupWin.menuMode === "dbusmenu" && submenuId === popupWin.pendingNestedSubmenuId) {
                var title = popupWin.pendingNestedSubmenuTitle
                popupWin.pendingNestedSubmenuId = -1
                popupWin.pendingNestedSubmenuTitle = ""
                if (items && items.length > 0) {
                    popupWin.pushSubmenu(title, items)
                }
            }
        }
    }

    onContentHChanged: {
        if (visible) {
            applyPopupBlur()
            blurSettleTimer.restart()
        }
    }

    onActiveChanged: {
        if (!active && visible && !openGraceTimer.running) {
            focusDismissTimer.restart()
        } else if (active) {
            focusDismissTimer.stop()
        }
    }

    onVisibleChanged: {
        if (visible) {
            openGraceTimer.restart()
            applyPopupBlur()
            Qt.callLater(applyPopupBlur)
            blurSettleTimer.restart()
        } else {
            blurSettleTimer.stop()
            focusDismissTimer.stop()
            submenuStack = []
            submenuTitle = ""
            if (typeof topBarBackend !== "undefined" && topBarBackend) {
                topBarBackend.setTopBarBlur(popupWin, false)
            }
        }
    }

    Shortcut {
        sequences: [StandardKey.Cancel]
        onActivated: popupWin.closePopup()
    }

    function openAt(mode, marginLeft, marginTop, anchorRight, marginRight, menuId) {
        menuMode = mode
        openTopMenuId = (menuId !== undefined) ? menuId : -1
        submenuStack = []
        submenuTitle = ""
        anchorMarginLeft = Math.max(0, Math.round(marginLeft - shadowPad))
        anchorMarginTop = Math.max(0, Math.round(marginTop - shadowPad))
        anchorToRight = anchorRight === true
        anchorMarginRight = Math.max(0, Math.round((marginRight || 0) - shadowPad))

        if (typeof topBarBackend !== "undefined" && topBarBackend) {
            topBarBackend.positionTopBarPopup(popupWin, anchorMarginLeft, anchorMarginTop, anchorToRight, anchorMarginRight)
        }
        openGraceTimer.restart()
        popupWin.show()
        popupWin.requestActivate()
        Qt.callLater(applyPopupBlur)
    }

    function closePopup() {
        focusDismissTimer.stop()
        blurSettleTimer.stop()
        openTopMenuId = -1
        submenuStack = []
        submenuTitle = ""
        if (typeof topBarBackend !== "undefined" && topBarBackend) {
            topBarBackend.closeActivePopupMenu()
        }
        popupWin.visible = false
    }

    function pushSubmenu(title, items) {
        var next = submenuStack.slice(0)
        next.push({ title: title, items: items || [] })
        submenuStack = next
        submenuTitle = title
    }

    function popSubmenu() {
        if (submenuStack.length === 0) return
        var next = submenuStack.slice(0, submenuStack.length - 1)
        submenuStack = next
        submenuTitle = next.length > 0 ? next[next.length - 1].title : ""
    }

    Item {
        anchors.fill: parent

        Rectangle {
            id: panelRect
            x: popupWin.shadowPad
            y: popupWin.shadowPad
            width: Math.round(popupWin.contentW + popupWin.padW * 2)
            height: popupWin.contentH
            radius: 13
            color: popupWin.panelBgColor
            border.color: popupWin.panelBorderColor
            border.width: 1
            clip: true

            scale: popupWin.visible ? 1.0 : 0.96
            opacity: popupWin.visible ? 1.0 : 0.0
            transformOrigin: Item.Top

            Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }

            // Realce vítreo superior
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: Math.max(16, Math.round(parent.height * 0.24))
                radius: parent.radius
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: popupWin.isLightTheme ? Qt.rgba(1, 1, 1, 0.25) : Qt.rgba(1, 1, 1, 0.075) }
                    GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                }
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Math.max(0, parent.radius - 1)
                color: "transparent"
                border.color: popupWin.panelInnerRimColor
                border.width: 1
            }

            // ─────── CONTEÚDO ESTÁTICO (Distro / App / Barra) ───────
            Column {
                id: staticColumn
                visible: popupWin.menuMode !== "dbusmenu"
                x: popupWin.padW
                y: popupWin.padH
                width: popupWin.contentW
                spacing: 2

                // Cabeçalho do Menu da Distro
                Item {
                    visible: popupWin.menuMode === "system"
                    width: staticColumn.width
                    height: visible ? 52 : 0

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10

                        Kirigami.Icon {
                            source: (typeof taskBackend !== "undefined" && taskBackend) ? taskBackend.detectDistroLogoIcon() : "start-here-kde"
                            implicitWidth: 28
                            implicitHeight: 28
                            smooth: true
                            Layout.alignment: Qt.AlignVCenter
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Layout.alignment: Qt.AlignVCenter

                            Text {
                                Layout.fillWidth: true
                                text: topBarBackend.distroPrettyName
                                color: dock.themeTextPrimary
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: "Linux " + topBarBackend.kernelVersion + (topBarBackend.memorySummary ? (" · " + topBarBackend.memorySummary) : "")
                                color: dock.themeTextSecondary
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                MenuSep { rowVisible: popupWin.menuMode === "system" }

                MenuRow {
                    rowVisible: popupWin.menuMode === "system"
                    iconName: "help-about-symbolic"
                    label: qsTr("Sobre este sistema…")
                    onRowClicked: { topBarBackend.openAboutSystem(); popupWin.closePopup() }
                }
                MenuRow {
                    rowVisible: popupWin.menuMode === "system"
                    iconName: "configure"
                    label: qsTr("Configurações do Sistema…")
                    onRowClicked: { topBarBackend.openSystemSettings(); popupWin.closePopup() }
                }
                MenuRow {
                    rowVisible: popupWin.menuMode === "system"
                    iconName: "preferences-desktop-plasma-theme"
                    iconColor: dock.accentIdle
                    label: qsTr("Preferências da AgildoDock…")
                    onRowClicked: { popupWin.closePopup(); dock.openSettingsGlobal() }
                }
                MenuRow {
                    rowVisible: popupWin.menuMode === "system"
                    iconName: "utilities-system-monitor-symbolic"
                    label: qsTr("Monitor do Sistema")
                    onRowClicked: { topBarBackend.openSystemMonitor(); popupWin.closePopup() }
                }
                MenuRow {
                    rowVisible: popupWin.menuMode === "system"
                    iconName: "camera-photo-symbolic"
                    label: qsTr("Capturar Tela (Região)")
                    onRowClicked: { popupWin.closePopup(); topBarBackend.takeScreenshot("region") }
                }

                MenuSep { rowVisible: popupWin.menuMode === "system" }

                MenuRow {
                    rowVisible: popupWin.menuMode === "system"
                    iconName: "system-lock-screen-symbolic"
                    label: qsTr("Bloquear tela")
                    onRowClicked: { popupWin.closePopup(); topBarBackend.lockScreen() }
                }
                MenuRow {
                    rowVisible: popupWin.menuMode === "system"
                    iconName: "system-suspend-symbolic"
                    label: qsTr("Suspender")
                    onRowClicked: { popupWin.closePopup(); topBarBackend.suspendSystem() }
                }
                MenuRow {
                    rowVisible: popupWin.menuMode === "system"
                    iconName: "system-reboot-symbolic"
                    label: qsTr("Reiniciar…")
                    onRowClicked: { popupWin.closePopup(); topBarBackend.rebootSystem() }
                }
                MenuRow {
                    rowVisible: popupWin.menuMode === "system"
                    iconName: "system-shutdown-symbolic"
                    label: qsTr("Desligar…")
                    isDanger: true
                    onRowClicked: { popupWin.closePopup(); topBarBackend.shutdownSystem() }
                }

                MenuSep { rowVisible: popupWin.menuMode === "system" }

                MenuRow {
                    rowVisible: popupWin.menuMode === "system"
                    iconName: "system-log-out-symbolic"
                    label: qsTr("Encerrar sessão")
                    onRowClicked: { popupWin.closePopup(); topBarBackend.logoutSession() }
                }

                // ── Modo "app" (Ações rápidas do app em foco) ──
                Item {
                    visible: popupWin.menuMode === "app"
                    width: staticColumn.width
                    height: visible ? 32 : 0
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8
                        Kirigami.Icon {
                            visible: topBarBackend.activeAppIcon.length > 0
                            source: topBarBackend.activeAppIcon
                            implicitWidth: 18
                            implicitHeight: 18
                        }
                        Text {
                            Layout.fillWidth: true
                            text: topBarBackend.activeAppName
                            color: dock.themeTextPrimary
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                    }
                }
                MenuSep { rowVisible: popupWin.menuMode === "app" }
                MenuRow {
                    rowVisible: popupWin.menuMode === "app" && topBarBackend.activeAppCmd.length > 0
                    iconName: "window-new-symbolic"
                    label: qsTr("Nova janela")
                    onRowClicked: { topBarBackend.newWindowForActiveApp(); popupWin.closePopup() }
                }
                MenuRow {
                    rowVisible: popupWin.menuMode === "app" && topBarBackend.activeWindowUuid.length > 0
                    iconName: "window-minimize-pip"
                    label: qsTr("Minimizar janela")
                    onRowClicked: { topBarBackend.minimizeActiveWindow(); popupWin.closePopup() }
                }
                MenuSep { rowVisible: popupWin.menuMode === "app" && topBarBackend.activeWindowUuid.length > 0 }
                MenuRow {
                    rowVisible: popupWin.menuMode === "app" && topBarBackend.activeWindowUuid.length > 0
                    iconName: "window-close-symbolic"
                    label: qsTr("Fechar janela")
                    isDanger: true
                    onRowClicked: { topBarBackend.closeActiveWindow(); popupWin.closePopup() }
                }
                MenuRow {
                    rowVisible: popupWin.menuMode === "app" && topBarBackend.activeWindowUuid.length === 0
                    iconName: "configure"
                    label: qsTr("Preferências da Barra Superior…")
                    onRowClicked: { popupWin.closePopup(); dock.openSettingsGlobal() }
                }

                // ── Modo "bar" (Botão direito na barra superior) ──
                MenuRow {
                    rowVisible: popupWin.menuMode === "bar"
                    iconName: "configure"
                    iconColor: dock.accentIdle
                    label: qsTr("Configurar Barra Superior…")
                    onRowClicked: { popupWin.closePopup(); dock.openSettingsGlobal() }
                }
                MenuRow {
                    rowVisible: popupWin.menuMode === "bar"
                    iconName: "view-split-top-bottom-symbolic"
                    label: dock.liveTopBarStyle === 0 ? qsTr("Mudar para estilo Flutuante (Ilha)") : qsTr("Mudar para estilo Clássica (macOS)")
                    onRowClicked: {
                        dock.liveTopBarStyle = dock.liveTopBarStyle === 0 ? 1 : 0
                        dock.appSettings.topBarStyle = dock.liveTopBarStyle
                        if (typeof dock.appSettings.sync === "function") dock.appSettings.sync()
                        popupWin.closePopup()
                    }
                }
                MenuSep { rowVisible: popupWin.menuMode === "bar" }
                MenuRow {
                    rowVisible: popupWin.menuMode === "bar"
                    iconName: "view-hidden-symbolic"
                    label: qsTr("Desativar Barra Superior")
                    isDanger: true
                    onRowClicked: {
                        popupWin.closePopup()
                        dock.liveTopBarEnabled = false
                        dock.appSettings.topBarEnabled = false
                        if (typeof dock.appSettings.sync === "function") dock.appSettings.sync()
                    }
                }
            }

            // ─────── CONTEÚDO DINÂMICO (Menu Global & Tray SNI dbusmenu) ───────
            Column {
                visible: popupWin.menuMode === "dbusmenu"
                x: popupWin.padW
                y: popupWin.padH
                width: popupWin.contentW
                spacing: 2

                MenuRow {
                    rowVisible: popupWin.submenuStack.length > 0
                    iconName: "go-previous-symbolic"
                    iconColor: dock.accentIdle
                    label: qsTr("Voltar") + (popupWin.submenuTitle ? (" · " + popupWin.submenuTitle) : "")
                    onRowClicked: popupWin.popSubmenu()
                }
                MenuSep { rowVisible: popupWin.submenuStack.length > 0 }

                Item {
                    width: popupWin.contentW
                    height: Math.max(30, popupWin.contentH - popupWin.padH * 2 - (popupWin.submenuStack.length > 0 ? (popupWin.rowH + 11) : 0))
                    clip: true

                    Text {
                        anchors.centerIn: parent
                        visible: (popupWin.currentDbusItems || []).length === 0
                        text: qsTr("A carregar menu…")
                        color: dock.themeTextSecondary
                        font.pixelSize: 12
                    }

                    ListView {
                        id: dbusList
                        anchors.fill: parent
                        visible: (popupWin.currentDbusItems || []).length > 0
                        model: popupWin.currentDbusItems
                        spacing: 2
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        delegate: Item {
                            required property var modelData
                            readonly property bool isSep: modelData.isSeparator === true
                            readonly property bool isEnabled: modelData.enabled !== false
                            readonly property bool hasSub: modelData.hasChildren === true
                            readonly property bool hasInlineChildren: modelData.children && modelData.children.length > 0
                            width: dbusList.width
                            height: isSep ? (String(modelData.label || "").length > 0 ? 22 : 9) : popupWin.rowH

                            Rectangle {
                                visible: isSep && String(modelData.label || "").length === 0
                                anchors.centerIn: parent
                                width: parent.width - 14
                                height: 1
                                color: popupWin.separatorColor
                            }

                            Text {
                                visible: isSep && String(modelData.label || "").length > 0
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                text: String(modelData.label || "").toUpperCase()
                                color: dock.themeTextSecondary
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                font.letterSpacing: 0.5
                            }

                            Rectangle {
                                visible: !isSep
                                anchors.fill: parent
                                radius: 7
                                color: (dbusRowMouse.containsMouse && isEnabled) ? dock.themeMenuHover : "transparent"
                                Behavior on color { ColorAnimation { duration: 80 } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 8
                                    opacity: isEnabled ? 1.0 : 0.42

                                    // Checkmark / Radio / Ícone
                                    Item {
                                        implicitWidth: 15
                                        implicitHeight: 15
                                        visible: (modelData.toggleType && modelData.toggleType.length > 0) || (modelData.iconName && modelData.iconName.length > 0)
                                        Layout.alignment: Qt.AlignVCenter

                                        Text {
                                            anchors.centerIn: parent
                                            visible: modelData.toggleType === "checkmark" && modelData.toggleState === 1
                                            text: "✓"
                                            color: dock.accentFocus
                                            font.pixelSize: 12
                                            font.bold: true
                                        }

                                        Rectangle {
                                            anchors.centerIn: parent
                                            visible: modelData.toggleType === "radio" && modelData.toggleState === 1
                                            width: 6
                                            height: 6
                                            radius: 3
                                            color: dock.accentFocus
                                        }

                                        Kirigami.Icon {
                                            anchors.fill: parent
                                            visible: (!modelData.toggleType || modelData.toggleType.length === 0) && modelData.iconName && modelData.iconName.length > 0
                                            source: modelData.iconName || ""
                                            smooth: true
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: String(modelData.label || "")
                                        color: dock.themeTextPrimary
                                        font.pixelSize: 13
                                        elide: Text.ElideRight
                                        Layout.alignment: Qt.AlignVCenter
                                    }

                                    Text {
                                        visible: modelData.shortcut && String(modelData.shortcut).length > 0 && !hasSub
                                        text: String(modelData.shortcut || "")
                                        color: dock.themeTextSecondary
                                        font.pixelSize: 11
                                        Layout.alignment: Qt.AlignVCenter
                                    }

                                    Kirigami.Icon {
                                        visible: hasSub
                                        source: "go-next-context-symbolic"
                                        implicitWidth: 12
                                        implicitHeight: 12
                                        isMask: true
                                        color: dock.themeTextSecondary
                                        Layout.alignment: Qt.AlignVCenter
                                    }
                                }

                                MouseArea {
                                    id: dbusRowMouse
                                    anchors.fill: parent
                                    enabled: !isSep && isEnabled
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (hasSub) {
                                            if (hasInlineChildren) {
                                                popupWin.pushSubmenu(String(modelData.label || ""), modelData.children)
                                            } else {
                                                popupWin.pendingNestedSubmenuId = Number(modelData.id)
                                                popupWin.pendingNestedSubmenuTitle = String(modelData.label || "")
                                                topBarBackend.requestNestedSubmenu(Number(modelData.id))
                                            }
                                        } else {
                                            topBarBackend.triggerActivePopupItem(Number(modelData.id))
                                            popupWin.closePopup()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    component MenuSep: Item {
        property bool rowVisible: true
        width: staticColumn.width
        height: rowVisible ? 9 : 0
        visible: rowVisible
        Rectangle {
            anchors.centerIn: parent
            width: parent.width - 14
            height: 1
            color: popupWin.separatorColor
        }
    }

    component MenuRow: Rectangle {
        id: mRow
        required property string label
        property string iconName: ""
        property color iconColor: isDanger ? popupWin.dangerColor : dock.themeTextSecondary
        property bool isDanger: false
        property bool rowVisible: true
        signal rowClicked()

        width: staticColumn.width
        height: rowVisible ? popupWin.rowH : 0
        visible: rowVisible
        radius: 7
        color: rowMa.containsMouse
               ? (mRow.isDanger ? popupWin.dangerHoverBg : dock.themeMenuHover)
               : "transparent"

        Behavior on color { ColorAnimation { duration: 80 } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 9

            Kirigami.Icon {
                visible: mRow.iconName.length > 0
                source: mRow.iconName
                implicitWidth: 15
                implicitHeight: 15
                isMask: true
                color: rowMa.containsMouse && !mRow.isDanger ? dock.themeTextPrimary : mRow.iconColor
                Layout.alignment: Qt.AlignVCenter
            }

            Text {
                Layout.fillWidth: true
                text: mRow.label
                color: mRow.isDanger ? popupWin.dangerColor : dock.themeTextPrimary
                font.pixelSize: 13
                elide: Text.ElideRight
                Layout.alignment: Qt.AlignVCenter
            }
        }

        MouseArea {
            id: rowMa
            anchors.fill: parent
            enabled: mRow.rowVisible
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: mRow.rowClicked()
        }
    }
}
