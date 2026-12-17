pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Conteúdo leve de menu da Barra Superior renderizado dentro do DockTopBarPopupHost único:
// modos "system" (Menu da Distro), "app" (App em foco), "dbusmenu" (Menu Global / Tray SNI) e "bar" (Configuração rápida).
Item {
    id: menuView

    required property var dock
    required property var host
    required property var backend
    required property var task

    readonly property string menuMode: menuView.host.menuMode
    property var submenuStack: []
    property string submenuTitle: ""
    property int pendingNestedSubmenuId: -1
    property string pendingNestedSubmenuTitle: ""

    readonly property real padW: menuView.host.sp(7)
    readonly property real padH: menuView.host.sp(7)
    readonly property real rowH: menuView.host.sp(30)
    readonly property real contentW: menuView.menuMode === "dbusmenu" ? menuView.host.sp(264) : menuView.host.sp(254)
    readonly property real maxListH: menuView.host.sp(520)

    readonly property var currentDbusItems: {
        if (menuView.submenuStack && menuView.submenuStack.length > 0) {
            return menuView.submenuStack[menuView.submenuStack.length - 1].items || []
        }
        return (menuView.backend && menuView.backend.popupMenuItems)
            ? menuView.backend.popupMenuItems
            : []
    }

    readonly property real popupWidth: Math.round(menuView.contentW + menuView.padW * 2)
    readonly property real popupHeight: {
        if (menuView.menuMode === "dbusmenu") {
            let total = menuView.padH * 2
            if (menuView.submenuStack.length > 0) total += menuView.rowH + 9
            const arr = menuView.currentDbusItems || []
            if (arr.length === 0) return Math.max(48, total + 34)
            for (let i = 0; i < arr.length; ++i) {
                total += (arr[i] && arr[i].isSeparator === true) ? 9 : (menuView.rowH + 2)
            }
            return Math.min(menuView.maxListH, Math.max(44, total))
        }
        return Math.max(44, Math.round(staticColumn.implicitHeight + menuView.padH * 2))
    }

    function onReopened() {
        menuView.submenuStack = []
        menuView.submenuTitle = ""
        menuView.pendingNestedSubmenuId = -1
        menuView.pendingNestedSubmenuTitle = ""
    }

    function pushSubmenu(title, items) {
        const next = menuView.submenuStack.slice(0)
        next.push({ title: title, items: items || [] })
        menuView.submenuStack = next
        menuView.submenuTitle = title
    }

    function popSubmenu() {
        if (menuView.submenuStack.length === 0) return
        const next = menuView.submenuStack.slice(0, menuView.submenuStack.length - 1)
        menuView.submenuStack = next
        menuView.submenuTitle = next.length > 0 ? next[next.length - 1].title : ""
    }

    Connections {
        target: menuView.backend
        function onNestedSubmenuReady(submenuId, items) {
            if (menuView.host.visible && menuView.menuMode === "dbusmenu" && submenuId === menuView.pendingNestedSubmenuId) {
                const title = menuView.pendingNestedSubmenuTitle
                menuView.pendingNestedSubmenuId = -1
                menuView.pendingNestedSubmenuTitle = ""
                if (items && items.length > 0) {
                    menuView.pushSubmenu(title, items)
                }
            }
        }
    }

    Connections {
        target: menuView.host
        function onVisibleChanged() {
            if (!menuView.host.visible) {
                menuView.onReopened()
            }
        }
    }

    // ─────── CONTEÚDO ESTÁTICO (Distro / App / Barra) ───────
    Column {
        id: staticColumn
        visible: menuView.menuMode !== "dbusmenu"
        x: menuView.padW
        y: menuView.padH
        width: menuView.contentW
        spacing: 2

        // Cabeçalho do Menu da Distro
        Item {
            visible: menuView.menuMode === "system"
            width: staticColumn.width
            height: visible ? menuView.host.sp(52) : 0

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: menuView.host.sp(10)
                anchors.rightMargin: menuView.host.sp(10)
                spacing: menuView.host.sp(10)

                Kirigami.Icon {
                    source: menuView.task ? menuView.task.detectDistroLogoIcon() : "start-here-kde"
                    implicitWidth: menuView.host.sp(28)
                    implicitHeight: menuView.host.sp(28)
                    smooth: true
                    Layout.alignment: Qt.AlignVCenter
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Layout.alignment: Qt.AlignVCenter

                    Text {
                        Layout.fillWidth: true
                        text: menuView.backend.distroPrettyName
                        color: menuView.dock.themeTextPrimary
                        font.pixelSize: menuView.host.sp(13)
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        text: "Linux " + menuView.backend.kernelVersion + (menuView.backend.memorySummary ? (" · " + menuView.backend.memorySummary) : "")
                        color: menuView.dock.themeTextSecondary
                        font.pixelSize: menuView.host.sp(11)
                        elide: Text.ElideRight
                    }
                }
            }
        }

        MenuSep { rowVisible: menuView.menuMode === "system" }

        MenuRow {
            rowVisible: menuView.menuMode === "system"
            iconName: "help-about-symbolic"
            label: qsTr("Sobre este sistema…")
            onRowClicked: { menuView.backend.openAboutSystem(); menuView.host.closeHost() }
        }
        MenuRow {
            rowVisible: menuView.menuMode === "system"
            iconName: "configure"
            label: qsTr("Configurações do Sistema…")
            onRowClicked: { menuView.backend.openSystemSettings(); menuView.host.closeHost() }
        }
        MenuRow {
            rowVisible: menuView.menuMode === "system"
            iconName: "preferences-desktop-plasma-theme"
            iconColor: menuView.dock.accentIdle
            label: qsTr("Preferências da AgildoDock…")
            onRowClicked: { menuView.host.closeHost(); menuView.dock.openSettingsGlobal() }
        }
        MenuRow {
            rowVisible: menuView.menuMode === "system"
            iconName: "speedometer-symbolic"
            label: qsTr("Monitor do Sistema")
            onRowClicked: { menuView.backend.openSystemMonitor(); menuView.host.closeHost() }
        }
        MenuRow {
            rowVisible: menuView.menuMode === "system"
            iconName: "camera-photo-symbolic"
            label: qsTr("Capturar Tela (Região)")
            onRowClicked: { menuView.host.closeHost(); menuView.backend.takeScreenshot("region") }
        }

        MenuSep { rowVisible: menuView.menuMode === "system" }

        MenuRow {
            rowVisible: menuView.menuMode === "system"
            iconName: "system-lock-screen-symbolic"
            label: qsTr("Bloquear tela")
            onRowClicked: { menuView.host.closeHost(); menuView.backend.lockScreen() }
        }
        MenuRow {
            rowVisible: menuView.menuMode === "system"
            iconName: "system-suspend-symbolic"
            label: qsTr("Suspender")
            onRowClicked: { menuView.host.closeHost(); menuView.backend.suspendSystem() }
        }
        MenuRow {
            rowVisible: menuView.menuMode === "system"
            iconName: "system-reboot-symbolic"
            label: qsTr("Reiniciar…")
            onRowClicked: { menuView.host.closeHost(); menuView.backend.rebootSystem() }
        }
        MenuRow {
            rowVisible: menuView.menuMode === "system"
            iconName: "system-shutdown-symbolic"
            label: qsTr("Desligar…")
            isDanger: true
            onRowClicked: { menuView.host.closeHost(); menuView.backend.shutdownSystem() }
        }

        MenuSep { rowVisible: menuView.menuMode === "system" }

        MenuRow {
            rowVisible: menuView.menuMode === "system"
            iconName: "system-log-out-symbolic"
            label: qsTr("Encerrar sessão")
            onRowClicked: { menuView.host.closeHost(); menuView.backend.logoutSession() }
        }

        // ── Modo "app" (Ações rápidas do app em foco) ──
        Item {
            visible: menuView.menuMode === "app"
            width: staticColumn.width
            height: visible ? menuView.host.sp(32) : 0
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: menuView.host.sp(10)
                anchors.rightMargin: menuView.host.sp(10)
                spacing: menuView.host.sp(8)
                Kirigami.Icon {
                    visible: menuView.backend.activeAppIcon.length > 0
                    source: menuView.backend.activeAppIcon
                    implicitWidth: menuView.host.sp(18)
                    implicitHeight: menuView.host.sp(18)
                }
                Text {
                    Layout.fillWidth: true
                    text: menuView.backend.activeAppName
                    color: menuView.dock.themeTextPrimary
                    font.pixelSize: menuView.host.sp(13)
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
            }
        }
        MenuSep { rowVisible: menuView.menuMode === "app" }
        MenuRow {
            rowVisible: menuView.menuMode === "app" && menuView.backend.activeAppCmd.length > 0
            iconName: "window-new-symbolic"
            label: qsTr("Nova janela")
            onRowClicked: { menuView.backend.newWindowForActiveApp(); menuView.host.closeHost() }
        }
        MenuRow {
            rowVisible: menuView.menuMode === "app" && menuView.backend.activeWindowUuid.length > 0
            iconName: "window-minimize-pip"
            label: qsTr("Minimizar janela")
            onRowClicked: { menuView.backend.minimizeActiveWindow(); menuView.host.closeHost() }
        }
        MenuSep {
            rowVisible: menuView.menuMode === "app" && menuView.backend.activeWindowUuid.length > 0
                        && Boolean(menuView.task && menuView.task.isHyprland)
        }
        MenuRow {
            rowVisible: menuView.menuMode === "app" && menuView.backend.activeWindowUuid.length > 0
                        && Boolean(menuView.task && menuView.task.isHyprland)
            iconName: "window-restore-symbolic"
            label: qsTr("Alternar flutuante")
            onRowClicked: { menuView.backend.toggleActiveWindowFloating(); menuView.host.closeHost() }
        }
        MenuRow {
            rowVisible: menuView.menuMode === "app" && menuView.backend.activeWindowUuid.length > 0
                        && Boolean(menuView.task && menuView.task.isHyprland)
            iconName: "window-pin-symbolic"
            label: qsTr("Fixar em todas as áreas")
            onRowClicked: { menuView.backend.toggleActiveWindowPin(); menuView.host.closeHost() }
        }
        MenuRow {
            rowVisible: menuView.menuMode === "app" && menuView.backend.activeWindowUuid.length > 0
                        && Boolean(menuView.task && menuView.task.isHyprland)
            iconName: "view-fullscreen-symbolic"
            label: qsTr("Tela cheia")
            onRowClicked: { menuView.backend.toggleActiveWindowFullscreen(); menuView.host.closeHost() }
        }
        Item {
            readonly property bool wsRowVisible: menuView.menuMode === "app"
                && menuView.backend.activeWindowUuid.length > 0
                && Boolean(menuView.task && menuView.task.isHyprland)
            visible: wsRowVisible
            width: staticColumn.width
            height: wsRowVisible ? menuView.rowH : 0

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: menuView.host.sp(10)
                anchors.rightMargin: menuView.host.sp(10)
                spacing: menuView.host.sp(6)

                Text {
                    Layout.fillWidth: true
                    text: qsTr("Mover p/ área")
                    color: menuView.dock.themeTextSecondary
                    font.pixelSize: menuView.host.sp(12)
                    elide: Text.ElideRight
                    Layout.alignment: Qt.AlignVCenter
                }

                Row {
                    spacing: menuView.host.sp(4)
                    Layout.alignment: Qt.AlignVCenter

                    Repeater {
                        model: [1, 2, 3, 4, 5]
                        delegate: Rectangle {
                            id: wsMoveBtn
                            required property int modelData
                            implicitWidth: menuView.host.sp(22)
                            implicitHeight: menuView.host.sp(22)
                            radius: menuView.host.sp(6)
                            color: wsMoveMa.containsMouse
                                   ? menuView.dock.accentFocus
                                   : (menuView.host.isLightTheme ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(1, 1, 1, 0.11))

                            Text {
                                anchors.centerIn: parent
                                text: String(wsMoveBtn.modelData)
                                color: wsMoveMa.containsMouse ? "#12141A" : menuView.dock.themeTextPrimary
                                font.pixelSize: menuView.host.sp(11)
                                font.weight: Font.DemiBold
                            }

                            MouseArea {
                                id: wsMoveMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    menuView.backend.moveActiveWindowToWorkspace(wsMoveBtn.modelData)
                                    menuView.host.closeHost()
                                }
                            }
                        }
                    }
                }
            }
        }
        MenuSep { rowVisible: menuView.menuMode === "app" && menuView.backend.activeWindowUuid.length > 0 }
        MenuRow {
            rowVisible: menuView.menuMode === "app" && menuView.backend.activeWindowUuid.length > 0
            iconName: "window-close-symbolic"
            label: qsTr("Fechar janela")
            isDanger: true
            onRowClicked: { menuView.backend.closeActiveWindow(); menuView.host.closeHost() }
        }
        MenuRow {
            rowVisible: menuView.menuMode === "app" && menuView.backend.activeWindowUuid.length === 0
            iconName: "configure"
            label: qsTr("Preferências da Barra Superior…")
            onRowClicked: { menuView.host.closeHost(); menuView.dock.openSettingsGlobal() }
        }

        // ── Modo "bar" (Botão direito na barra superior) ──
        MenuRow {
            rowVisible: menuView.menuMode === "bar"
            iconName: "configure"
            iconColor: menuView.dock.accentIdle
            label: qsTr("Configurar Barra Superior…")
            onRowClicked: { menuView.host.closeHost(); menuView.dock.openSettingsGlobal() }
        }
        MenuRow {
            rowVisible: menuView.menuMode === "bar"
            iconName: "view-split-top-bottom-symbolic"
            label: menuView.dock.liveTopBarStyle === 0
                   ? qsTr("Mudar para estilo Flutuante (Barra Única)")
                   : (menuView.dock.liveTopBarStyle === 1
                      ? qsTr("Mudar para estilo Ilhas (Liquid Glass)")
                      : (menuView.dock.liveTopBarStyle === 2
                         ? qsTr("Mudar para estilo Hyprland (Notch)")
                         : qsTr("Mudar para estilo Clássica (macOS)")))
            onRowClicked: {
                menuView.dock.liveTopBarStyle = (menuView.dock.liveTopBarStyle + 1) % 4
                menuView.dock.appSettings.topBarStyle = menuView.dock.liveTopBarStyle
                if (typeof menuView.dock.appSettings.sync === "function") menuView.dock.appSettings.sync()
                menuView.host.closeHost()
            }
        }
        MenuSep { rowVisible: menuView.menuMode === "bar" }
        MenuRow {
            rowVisible: menuView.menuMode === "bar"
            iconName: "view-hidden-symbolic"
            label: qsTr("Desativar Barra Superior")
            isDanger: true
            onRowClicked: {
                menuView.host.closeHost()
                menuView.dock.liveTopBarEnabled = false
                menuView.dock.appSettings.topBarEnabled = false
                if (typeof menuView.dock.appSettings.sync === "function") menuView.dock.appSettings.sync()
            }
        }
    }

    // ─────── CONTEÚDO DINÂMICO (Menu Global & Tray SNI dbusmenu) ───────
    Column {
        visible: menuView.menuMode === "dbusmenu"
        x: menuView.padW
        y: menuView.padH
        width: menuView.contentW
        spacing: 2

        MenuRow {
            rowVisible: menuView.submenuStack.length > 0
            iconName: "go-previous-symbolic"
            iconColor: menuView.dock.accentIdle
            label: qsTr("Voltar") + (menuView.submenuTitle ? (" · " + menuView.submenuTitle) : "")
            onRowClicked: menuView.popSubmenu()
        }
        MenuSep { rowVisible: menuView.submenuStack.length > 0 }

        Item {
            width: menuView.contentW
            height: Math.max(30, menuView.popupHeight - menuView.padH * 2 - (menuView.submenuStack.length > 0 ? (menuView.rowH + 11) : 0))
            clip: true

            Text {
                anchors.centerIn: parent
                visible: (menuView.currentDbusItems || []).length === 0
                text: qsTr("A carregar menu…")
                color: menuView.dock.themeTextSecondary
                font.pixelSize: menuView.host.sp(12)
            }

            ListView {
                id: dbusList
                anchors.fill: parent
                visible: (menuView.currentDbusItems || []).length > 0
                model: menuView.currentDbusItems
                spacing: 2
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                delegate: Item {
                    id: dbusDelegate
                    required property var modelData
                    readonly property bool isSep: dbusDelegate.modelData.isSeparator === true
                    readonly property bool isEnabled: dbusDelegate.modelData.enabled !== false
                    readonly property bool hasSub: dbusDelegate.modelData.hasChildren === true
                    readonly property bool hasInlineChildren: Boolean(dbusDelegate.modelData.children && dbusDelegate.modelData.children.length > 0)
                    width: dbusList.width
                    height: dbusDelegate.isSep ? (String(dbusDelegate.modelData.label || "").length > 0 ? menuView.host.sp(22) : 9) : menuView.rowH

                    Rectangle {
                        visible: dbusDelegate.isSep && String(dbusDelegate.modelData.label || "").length === 0
                        anchors.centerIn: parent
                        width: parent.width - 14
                        height: 1
                        color: menuView.host.separatorColor
                    }

                    Text {
                        visible: dbusDelegate.isSep && String(dbusDelegate.modelData.label || "").length > 0
                        anchors.left: parent.left
                        anchors.leftMargin: menuView.host.sp(10)
                        anchors.verticalCenter: parent.verticalCenter
                        text: String(dbusDelegate.modelData.label || "").toUpperCase()
                        color: menuView.dock.themeTextSecondary
                        font.pixelSize: menuView.host.sp(10)
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.5
                    }

                    Rectangle {
                        visible: !dbusDelegate.isSep
                        anchors.fill: parent
                        radius: menuView.host.sp(7)
                        color: (dbusRowMouse.containsMouse && dbusDelegate.isEnabled) ? menuView.dock.themeMenuHover : "transparent"
                        Behavior on color { ColorAnimation { duration: 80 } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: menuView.host.sp(10)
                            anchors.rightMargin: menuView.host.sp(10)
                            spacing: menuView.host.sp(8)
                            opacity: dbusDelegate.isEnabled ? 1.0 : 0.42

                            Item {
                                implicitWidth: menuView.host.sp(15)
                                implicitHeight: menuView.host.sp(15)
                                visible: Boolean((dbusDelegate.modelData.toggleType && dbusDelegate.modelData.toggleType.length > 0)
                                                 || (dbusDelegate.modelData.iconName && dbusDelegate.modelData.iconName.length > 0))
                                Layout.alignment: Qt.AlignVCenter

                                Text {
                                    anchors.centerIn: parent
                                    visible: dbusDelegate.modelData.toggleType === "checkmark" && dbusDelegate.modelData.toggleState === 1
                                    text: "✓"
                                    color: menuView.dock.accentFocus
                                    font.pixelSize: menuView.host.sp(12)
                                    font.bold: true
                                }

                                Rectangle {
                                    anchors.centerIn: parent
                                    visible: dbusDelegate.modelData.toggleType === "radio" && dbusDelegate.modelData.toggleState === 1
                                    width: menuView.host.sp(6)
                                    height: menuView.host.sp(6)
                                    radius: Math.round(width / 2)
                                    color: menuView.dock.accentFocus
                                }

                                Kirigami.Icon {
                                    anchors.fill: parent
                                    visible: (!dbusDelegate.modelData.toggleType || dbusDelegate.modelData.toggleType.length === 0)
                                             && Boolean(dbusDelegate.modelData.iconName && dbusDelegate.modelData.iconName.length > 0)
                                    source: dbusDelegate.modelData.iconName || ""
                                    smooth: true
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                text: String(dbusDelegate.modelData.label || "")
                                color: menuView.dock.themeTextPrimary
                                font.pixelSize: menuView.host.sp(13)
                                elide: Text.ElideRight
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Text {
                                visible: Boolean(dbusDelegate.modelData.shortcut && String(dbusDelegate.modelData.shortcut).length > 0 && !dbusDelegate.hasSub)
                                text: String(dbusDelegate.modelData.shortcut || "")
                                color: menuView.dock.themeTextSecondary
                                font.pixelSize: menuView.host.sp(11)
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Kirigami.Icon {
                                visible: dbusDelegate.hasSub
                                source: "go-next-context-symbolic"
                                implicitWidth: menuView.host.sp(12)
                                implicitHeight: menuView.host.sp(12)
                                isMask: true
                                color: menuView.dock.themeTextSecondary
                                Layout.alignment: Qt.AlignVCenter
                            }
                        }

                        MouseArea {
                            id: dbusRowMouse
                            anchors.fill: parent
                            enabled: !dbusDelegate.isSep && dbusDelegate.isEnabled
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (dbusDelegate.hasSub) {
                                    if (dbusDelegate.hasInlineChildren) {
                                        menuView.pushSubmenu(String(dbusDelegate.modelData.label || ""), dbusDelegate.modelData.children)
                                    } else {
                                        menuView.pendingNestedSubmenuId = Number(dbusDelegate.modelData.id)
                                        menuView.pendingNestedSubmenuTitle = String(dbusDelegate.modelData.label || "")
                                        menuView.backend.requestNestedSubmenu(Number(dbusDelegate.modelData.id))
                                    }
                                } else {
                                    menuView.backend.triggerActivePopupItem(Number(dbusDelegate.modelData.id))
                                    menuView.host.closeHost()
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
            color: menuView.host.separatorColor
        }
    }

    component MenuRow: Rectangle {
        id: mRow
        required property string label
        property string iconName: ""
        property color iconColor: mRow.isDanger ? menuView.host.dangerColor : menuView.dock.themeTextSecondary
        property bool isDanger: false
        property bool rowVisible: true
        signal rowClicked()

        width: staticColumn.width
        height: mRow.rowVisible ? menuView.rowH : 0
        visible: mRow.rowVisible
        radius: menuView.host.sp(7)
        color: rowMa.containsMouse
               ? (mRow.isDanger ? menuView.host.dangerHoverBg : menuView.dock.themeMenuHover)
               : "transparent"

        Behavior on color { ColorAnimation { duration: 80 } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: menuView.host.sp(10)
            anchors.rightMargin: menuView.host.sp(10)
            spacing: menuView.host.sp(9)

            Kirigami.Icon {
                visible: mRow.iconName.length > 0
                source: mRow.iconName
                implicitWidth: menuView.host.sp(15)
                implicitHeight: menuView.host.sp(15)
                isMask: true
                color: rowMa.containsMouse && !mRow.isDanger ? menuView.dock.themeTextPrimary : mRow.iconColor
                Layout.alignment: Qt.AlignVCenter
            }

            Text {
                Layout.fillWidth: true
                text: mRow.label
                color: mRow.isDanger ? menuView.host.dangerColor : menuView.dock.themeTextPrimary
                font.pixelSize: menuView.host.sp(13)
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
