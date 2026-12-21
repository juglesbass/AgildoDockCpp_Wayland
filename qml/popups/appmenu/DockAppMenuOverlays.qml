import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Popovers de opções (•••) e menu de contexto por aplicativo.
Item {
    id: overlaysRoot

    required property var appMenuWin
    required property var dock
    required property Item panelItem

    anchors.fill: parent

    readonly property alias contextMenuOpened: appContextMenu.opened

    function openAppContextMenu(px, py, app) {
        appContextMenu.openAt(px, py, app)
    }

    function closeAppContextMenu() {
        if (appContextMenu.opened) {
            appContextMenu.close()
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
            var targetX = Math.min(px, overlaysRoot.panelItem.width - width - 12)
            var targetY = Math.min(py, overlaysRoot.panelItem.height - implicitHeight - 12)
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

                Item {
                    readonly property int ctxIconPx: Math.round(19 * dock.liveScaleFactor)
                    readonly property real iconDpr: Math.round(Math.max(1.0, (appMenuWin && appMenuWin.screen) ? appMenuWin.screen.devicePixelRatio : 1.0) * 100) / 100
                    readonly property int reqPx: Math.max(32, Math.min(128, Math.ceil(ctxIconPx * iconDpr)))
                    implicitWidth: ctxIconPx
                    implicitHeight: ctxIconPx

                    Image {
                        readonly property string rawIcon: appContextMenu.targetApp ? String(appContextMenu.targetApp.icon || "application-x-executable") : ""
                        source: rawIcon.length > 0
                                ? ("image://dockicon/" + encodeURIComponent(rawIcon)
                                   + "?v=" + taskBackend.iconThemeRevision
                                   + "&dpr=" + parent.iconDpr)
                                : ""
                        anchors.centerIn: parent
                        width: parent.ctxIconPx
                        height: parent.ctxIconPx
                        sourceSize: Qt.size(parent.reqPx, parent.reqPx)
                        fillMode: Image.PreserveAspectFit
                        mipmap: true
                        smooth: true
                        cache: true
                    }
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
                        appMenuWin._suggestedDirty = true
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
                readonly property bool isPermanentPinned: Boolean(isPinned && appContextMenu.targetApp && appContextMenu.targetApp.cmd && dock.isPermanentPinnedCommand(appContextMenu.targetApp.cmd))
                visible: !pinItemDelegate.isPermanentPinned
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
                            var targetCanon = dock.normalizeAppCommandKey(cmd)
                            for (var i = 0; i < dock.appModel.count; ++i) {
                                var pinnedCmd = dock.appModel.get(i).cmd
                                if (pinnedCmd === cmd || (targetCanon.length > 0 && dock.normalizeAppCommandKey(pinnedCmd) === targetCanon)) {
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
}
