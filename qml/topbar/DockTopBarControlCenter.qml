pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Conteúdo leve do Centro de Controle estilo macOS Liquid Glass (renderizado no DockTopBarPopupHost único).
Item {
    id: ccView

    required property var dock
    required property var host
    required property var backend

    property bool audioOutputsExpanded: false
    property bool networkExpanded: false
    property bool bluetoothExpanded: false

    readonly property real popupWidth: ccView.host.sp(336)
    readonly property real maxPopupHeight: Math.max(
        ccView.host.sp(360),
        Math.round(((ccView.dock && ccView.dock.screen) ? ccView.dock.screen.height : 1080) - ccView.host.sp(96))
    )
    readonly property real popupHeight: Math.min(maxPopupHeight, Math.round(mainCol.implicitHeight + ccView.host.sp(24)))

    function onReopened() {
        ccView.audioOutputsExpanded = false
        ccView.networkExpanded = false
        ccView.bluetoothExpanded = false
        ccFlick.contentY = 0
        if (ccView.backend) {
            ccView.backend.refreshControlCenter()
        }
    }

    Component.onCompleted: {
        if (ccView.backend) {
            ccView.backend.refreshControlCenter()
        }
    }

    Connections {
        target: ccView.host
        function onVisibleChanged() {
            if (!ccView.host.visible) {
                ccView.audioOutputsExpanded = false
                ccView.networkExpanded = false
                ccView.bluetoothExpanded = false
            }
        }
    }

    Flickable {
        id: ccFlick
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: mainCol.implicitHeight + ccView.host.sp(24)
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: (ev) => {
                const lim = Math.max(0, ccFlick.contentHeight - ccFlick.height)
                if (lim <= 0) return
                const delta = ev.pixelDelta.y !== 0 ? -ev.pixelDelta.y : -(ev.angleDelta.y / 120) * 56
                if (delta === 0) return
                ccFlick.contentY = Math.max(0, Math.min(lim, ccFlick.contentY + delta))
                ev.accepted = true
            }
        }

        ColumnLayout {
            id: mainCol
            x: ccView.host.sp(12)
            y: ccView.host.sp(12)
            width: Math.max(100, ccFlick.width - ccView.host.sp(24))
            spacing: ccView.host.sp(10)

        // ─────── GRELHA 2×2 DE ATALHOS RÁPIDOS ───────
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            rowSpacing: ccView.host.sp(8)
            columnSpacing: ccView.host.sp(8)

            QuickTile {
                iconName: ccView.backend.networkIcon
                title: ccView.backend.networkType === "wifi" ? qsTr("Wi-Fi") : qsTr("Rede")
                subtitle: ccView.backend.networkConnected
                          ? (ccView.backend.networkName || qsTr("Conectado"))
                          : qsTr("Desconectado")
                active: ccView.backend.networkConnected
                expandable: true
                expanded: ccView.networkExpanded
                onTileClicked: {
                    ccView.networkExpanded = !ccView.networkExpanded
                    if (ccView.networkExpanded) {
                        ccView.bluetoothExpanded = false
                        ccView.audioOutputsExpanded = false
                        ccView.backend.refreshNetworkDetails(false)
                    }
                }
                onExpandClicked: {
                    ccView.networkExpanded = !ccView.networkExpanded
                    if (ccView.networkExpanded) {
                        ccView.bluetoothExpanded = false
                        ccView.audioOutputsExpanded = false
                        ccView.backend.refreshNetworkDetails(false)
                    }
                }
            }

            QuickTile {
                iconName: ccView.backend.doNotDisturb ? "notifications-disabled-symbolic" : "notifications-symbolic"
                title: qsTr("Não Perturbe")
                subtitle: ccView.backend.doNotDisturb
                          ? qsTr("Silenciado")
                          : (ccView.backend.unreadNotificationCount > 0
                             ? qsTr("%1 nova(s)").arg(ccView.backend.unreadNotificationCount)
                             : qsTr("Desativado"))
                active: ccView.backend.doNotDisturb
                onTileClicked: {
                    ccView.backend.toggleDoNotDisturb()
                    ccView.dock.liveTopBarDoNotDisturb = ccView.backend.doNotDisturb
                    ccView.dock.appSettings.topBarDoNotDisturb = ccView.dock.liveTopBarDoNotDisturb
                    if (typeof ccView.dock.appSettings.sync === "function") ccView.dock.appSettings.sync()
                }
            }

            QuickTile {
                iconName: ccView.backend.screenLockInhibited ? "object-unlocked-symbolic" : "system-lock-screen-symbolic"
                title: qsTr("Manter Tela Acesa")
                subtitle: ccView.backend.screenLockInhibited ? qsTr("Bloqueio impedido") : qsTr("Normal")
                active: ccView.backend.screenLockInhibited
                onTileClicked: ccView.backend.toggleScreenLockInhibited()
            }

            QuickTile {
                visible: ccView.backend.bluetoothAvailable
                iconName: "network-bluetooth-symbolic"
                title: qsTr("Bluetooth")
                subtitle: {
                    if (!ccView.backend.bluetoothPowered) return qsTr("Desativado")
                    const devs = ccView.backend.bluetoothDevices || []
                    let connCount = 0
                    let firstName = ""
                    for (let i = 0; i < devs.length; ++i) {
                        if (devs[i] && devs[i].connected === true) {
                            connCount++
                            if (firstName.length === 0) firstName = String(devs[i].name || "")
                        }
                    }
                    if (connCount === 1 && firstName.length > 0) return firstName
                    if (connCount > 1) return qsTr("%1 conectados").arg(connCount)
                    return qsTr("Ativado")
                }
                active: ccView.backend.bluetoothPowered
                expandable: true
                expanded: ccView.bluetoothExpanded
                onTileClicked: ccView.backend.toggleBluetooth()
                onExpandClicked: {
                    ccView.bluetoothExpanded = !ccView.bluetoothExpanded
                    if (ccView.bluetoothExpanded) {
                        ccView.networkExpanded = false
                        ccView.audioOutputsExpanded = false
                        ccView.backend.refreshBluetoothDevices()
                    }
                }
            }

            QuickTile {
                visible: !ccView.backend.bluetoothAvailable
                iconName: ccView.host.isLightTheme ? "weather-clear-symbolic" : "weather-clear-night-symbolic"
                title: qsTr("Aparência")
                subtitle: ccView.host.isLightTheme ? qsTr("Claro") : qsTr("Escuro")
                active: !ccView.host.isLightTheme
                onTileClicked: {
                    ccView.dock.liveFollowSystemTheme = false
                    ccView.dock.liveThemeMode = ccView.host.isLightTheme ? 0 : 1
                    ccView.dock.appSettings.followSystemTheme = false
                    ccView.dock.appSettings.themeMode = ccView.dock.liveThemeMode
                    if (typeof ccView.dock.appSettings.sync === "function") ccView.dock.appSettings.sync()
                }
            }

            QuickTile {
                visible: typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland
                Layout.columnSpan: 2
                iconName: "input-gaming-symbolic"
                title: qsTr("Modo Jogo")
                subtitle: ccView.backend.hyprGameMode ? qsTr("Efeitos pausados (VRAM/GPU)") : qsTr("Desativado")
                active: ccView.backend.hyprGameMode
                onTileClicked: ccView.backend.toggleHyprGameMode()
            }
        }

        // ─────── PAINEL EXPANSÍVEL DE REDE (WI-FI & VPN) ───────
        Rectangle {
            visible: ccView.networkExpanded
            Layout.fillWidth: true
            implicitHeight: Math.round(netExpCol.implicitHeight + ccView.host.sp(18))
            radius: ccView.host.sp(13)
            color: ccView.host.tileBgColor
            border.color: ccView.host.panelBorderColor
            border.width: 1
            clip: true

            ColumnLayout {
                id: netExpCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: ccView.host.sp(9)
                spacing: ccView.host.sp(5)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: ccView.host.sp(6)

                    Text {
                        Layout.fillWidth: true
                        text: ccView.backend.networkDetailsBusy ? qsTr("Procurando redes…") : qsTr("Redes Wi-Fi e VPN")
                        color: ccView.dock.themeTextPrimary
                        font.pixelSize: ccView.host.sp(12)
                        font.weight: Font.DemiBold
                    }

                    Rectangle {
                        implicitWidth: ccView.host.sp(22)
                        implicitHeight: ccView.host.sp(22)
                        radius: ccView.host.sp(6)
                        color: netScanMa.containsMouse ? ccView.host.tileHoverColor : "transparent"
                        Kirigami.Icon {
                            anchors.centerIn: parent
                            source: "view-refresh-symbolic"
                            implicitWidth: ccView.host.sp(12)
                            implicitHeight: ccView.host.sp(12)
                            isMask: true
                            color: ccView.dock.themeTextSecondary
                        }
                        MouseArea {
                            id: netScanMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ccView.backend.refreshNetworkDetails(true)
                        }
                    }

                    Rectangle {
                        implicitWidth: ccView.host.sp(22)
                        implicitHeight: ccView.host.sp(22)
                        radius: ccView.host.sp(6)
                        color: netCfgMa.containsMouse ? ccView.host.tileHoverColor : "transparent"
                        Kirigami.Icon {
                            anchors.centerIn: parent
                            source: "configure"
                            implicitWidth: ccView.host.sp(12)
                            implicitHeight: ccView.host.sp(12)
                            isMask: true
                            color: ccView.dock.themeTextSecondary
                        }
                        MouseArea {
                            id: netCfgMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                ccView.backend.openSystemSettings("kcm_networkmanagement")
                                ccView.host.closeHost()
                            }
                        }
                    }
                }

                // VPNs salvas
                Repeater {
                    model: ccView.networkExpanded ? ccView.backend.vpnConnections : []
                    delegate: Rectangle {
                        id: vpnRow
                        required property var modelData
                        readonly property bool isActive: vpnRow.modelData.active === true
                        Layout.fillWidth: true
                        implicitHeight: ccView.host.sp(30)
                        radius: ccView.host.sp(8)
                        color: vpnRow.isActive
                               ? Qt.rgba(ccView.dock.accentFocus.r, ccView.dock.accentFocus.g, ccView.dock.accentFocus.b, 0.16)
                               : (vpnRowMa.containsMouse ? ccView.host.tileHoverColor : "transparent")

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: ccView.host.sp(8)
                            anchors.rightMargin: ccView.host.sp(8)
                            spacing: ccView.host.sp(7)

                            Kirigami.Icon {
                                source: "network-vpn-symbolic"
                                implicitWidth: ccView.host.sp(14)
                                implicitHeight: ccView.host.sp(14)
                                isMask: true
                                color: vpnRow.isActive ? ccView.dock.accentFocus : ccView.dock.themeTextSecondary
                            }

                            Text {
                                Layout.fillWidth: true
                                text: String(vpnRow.modelData.name || "")
                                color: ccView.dock.themeTextPrimary
                                font.pixelSize: ccView.host.sp(12)
                                font.weight: vpnRow.isActive ? Font.DemiBold : Font.Normal
                                elide: Text.ElideRight
                            }

                            Text {
                                text: vpnRow.isActive ? qsTr("VPN Ativa") : qsTr("Conectar")
                                color: vpnRow.isActive ? ccView.dock.accentFocus : ccView.dock.themeTextSecondary
                                font.pixelSize: ccView.host.sp(10)
                                font.weight: Font.Medium
                            }
                        }

                        MouseArea {
                            id: vpnRowMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ccView.backend.toggleVpnConnection(String(vpnRow.modelData.name || ""), vpnRow.isActive)
                        }
                    }
                }

                // Redes Wi-Fi detectadas
                Repeater {
                    model: ccView.networkExpanded ? ccView.backend.wifiNetworks : []
                    delegate: Rectangle {
                        id: wifiRow
                        required property var modelData
                        readonly property bool isActive: wifiRow.modelData.active === true
                        Layout.fillWidth: true
                        implicitHeight: ccView.host.sp(30)
                        radius: ccView.host.sp(8)
                        color: wifiRow.isActive
                               ? Qt.rgba(ccView.dock.accentFocus.r, ccView.dock.accentFocus.g, ccView.dock.accentFocus.b, 0.16)
                               : (wifiRowMa.containsMouse ? ccView.host.tileHoverColor : "transparent")

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: ccView.host.sp(8)
                            anchors.rightMargin: ccView.host.sp(8)
                            spacing: ccView.host.sp(7)

                            Kirigami.Icon {
                                source: String(wifiRow.modelData.iconName || "network-wireless-signal-good-symbolic")
                                implicitWidth: ccView.host.sp(14)
                                implicitHeight: ccView.host.sp(14)
                                isMask: true
                                color: wifiRow.isActive ? ccView.dock.accentFocus : ccView.dock.themeTextSecondary
                            }

                            Text {
                                Layout.fillWidth: true
                                text: String(wifiRow.modelData.ssid || "")
                                color: ccView.dock.themeTextPrimary
                                font.pixelSize: ccView.host.sp(12)
                                font.weight: wifiRow.isActive ? Font.DemiBold : Font.Normal
                                elide: Text.ElideRight
                            }

                            Kirigami.Icon {
                                visible: wifiRow.modelData.secured === true
                                source: "object-locked-symbolic"
                                implicitWidth: ccView.host.sp(11)
                                implicitHeight: ccView.host.sp(11)
                                isMask: true
                                color: ccView.dock.themeTextSecondary
                                opacity: 0.75
                            }

                            Kirigami.Icon {
                                visible: wifiRow.isActive
                                source: "checkmark-symbolic"
                                implicitWidth: ccView.host.sp(13)
                                implicitHeight: ccView.host.sp(13)
                                isMask: true
                                color: ccView.dock.accentFocus
                            }
                        }

                        MouseArea {
                            id: wifiRowMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!wifiRow.isActive) {
                                    ccView.backend.connectWifiNetwork(String(wifiRow.modelData.ssid || ""))
                                }
                            }
                        }
                    }
                }

                Text {
                    visible: !ccView.backend.networkDetailsBusy
                             && (!ccView.backend.wifiNetworks || ccView.backend.wifiNetworks.length === 0)
                             && (!ccView.backend.vpnConnections || ccView.backend.vpnConnections.length === 0)
                    Layout.fillWidth: true
                    text: ccView.backend.networkType === "ethernet"
                          ? qsTr("Conectado via cabo Ethernet (%1).").arg(ccView.backend.networkName || qsTr("ativo"))
                          : qsTr("Nenhuma rede Wi-Fi ou VPN encontrada.")
                    color: ccView.dock.themeTextSecondary
                    font.pixelSize: ccView.host.sp(11)
                    wrapMode: Text.WordWrap
                }
            }
        }

        // ─────── PAINEL EXPANSÍVEL DE DISPOSITIVOS BLUETOOTH ───────
        Rectangle {
            visible: ccView.bluetoothExpanded && ccView.backend.bluetoothAvailable
            Layout.fillWidth: true
            implicitHeight: Math.round(btExpCol.implicitHeight + ccView.host.sp(18))
            radius: ccView.host.sp(13)
            color: ccView.host.tileBgColor
            border.color: ccView.host.panelBorderColor
            border.width: 1
            clip: true

            ColumnLayout {
                id: btExpCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: ccView.host.sp(9)
                spacing: ccView.host.sp(5)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: ccView.host.sp(6)

                    Text {
                        Layout.fillWidth: true
                        text: qsTr("Dispositivos Bluetooth")
                        color: ccView.dock.themeTextPrimary
                        font.pixelSize: ccView.host.sp(12)
                        font.weight: Font.DemiBold
                    }

                    Rectangle {
                        implicitWidth: ccView.host.sp(22)
                        implicitHeight: ccView.host.sp(22)
                        radius: ccView.host.sp(6)
                        color: btCfgMa.containsMouse ? ccView.host.tileHoverColor : "transparent"
                        Kirigami.Icon {
                            anchors.centerIn: parent
                            source: "configure"
                            implicitWidth: ccView.host.sp(12)
                            implicitHeight: ccView.host.sp(12)
                            isMask: true
                            color: ccView.dock.themeTextSecondary
                        }
                        MouseArea {
                            id: btCfgMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                ccView.backend.openSystemSettings("kcm_bluetooth")
                                ccView.host.closeHost()
                            }
                        }
                    }
                }

                Repeater {
                    model: ccView.bluetoothExpanded ? ccView.backend.bluetoothDevices : []
                    delegate: Rectangle {
                        id: btRow
                        required property var modelData
                        readonly property bool isConn: btRow.modelData.connected === true
                        readonly property int batPct: Number(btRow.modelData.batteryPercent !== undefined ? btRow.modelData.batteryPercent : -1)
                        Layout.fillWidth: true
                        implicitHeight: ccView.host.sp(30)
                        radius: ccView.host.sp(8)
                        color: btRow.isConn
                               ? Qt.rgba(ccView.dock.accentFocus.r, ccView.dock.accentFocus.g, ccView.dock.accentFocus.b, 0.16)
                               : (btRowMa.containsMouse ? ccView.host.tileHoverColor : "transparent")

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: ccView.host.sp(8)
                            anchors.rightMargin: ccView.host.sp(8)
                            spacing: ccView.host.sp(7)

                            Kirigami.Icon {
                                source: String(btRow.modelData.iconName || "network-bluetooth-symbolic")
                                implicitWidth: ccView.host.sp(14)
                                implicitHeight: ccView.host.sp(14)
                                isMask: true
                                color: btRow.isConn ? ccView.dock.accentFocus : ccView.dock.themeTextSecondary
                            }

                            Text {
                                Layout.fillWidth: true
                                text: String(btRow.modelData.name || "")
                                color: ccView.dock.themeTextPrimary
                                font.pixelSize: ccView.host.sp(12)
                                font.weight: btRow.isConn ? Font.DemiBold : Font.Normal
                                elide: Text.ElideRight
                            }

                            Text {
                                visible: btRow.batPct >= 0
                                text: btRow.batPct + "%"
                                color: ccView.dock.themeTextSecondary
                                font.pixelSize: ccView.host.sp(10)
                            }

                            Text {
                                text: btRow.isConn ? qsTr("Conectado") : qsTr("Conectar")
                                color: btRow.isConn ? ccView.dock.accentFocus : ccView.dock.themeTextSecondary
                                font.pixelSize: ccView.host.sp(10)
                                font.weight: Font.Medium
                            }
                        }

                        MouseArea {
                            id: btRowMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ccView.backend.toggleBluetoothDevice(String(btRow.modelData.path || ""), !btRow.isConn)
                        }
                    }
                }

                Text {
                    visible: !ccView.backend.bluetoothDevices || ccView.backend.bluetoothDevices.length === 0
                    Layout.fillWidth: true
                    text: qsTr("Nenhum dispositivo Bluetooth pareado.")
                    color: ccView.dock.themeTextSecondary
                    font.pixelSize: ccView.host.sp(11)
                }
            }
        }

        // ─────── CARTÃO DE PERFIL DE ENERGIA ───────
        Rectangle {
            id: powerProfileCard
            visible: ccView.backend.hasPowerProfiles
            Layout.fillWidth: true
            implicitHeight: ccView.host.sp(68)
            radius: ccView.host.sp(13)
            color: ccView.host.tileBgColor
            border.color: ccView.host.panelBorderColor
            border.width: 1

            function profileLabel(id) {
                if (id === "power-saver") return qsTr("Economia")
                if (id === "performance") return qsTr("Desempenho")
                return qsTr("Equilibrado")
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: ccView.host.sp(9)
                spacing: ccView.host.sp(6)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: ccView.host.sp(6)

                    Text {
                        text: qsTr("Perfil de Energia")
                        color: ccView.dock.themeTextPrimary
                        font.pixelSize: ccView.host.sp(12)
                        font.weight: Font.DemiBold
                        Layout.fillWidth: true
                    }

                    Text {
                        text: powerProfileCard.profileLabel(ccView.backend.powerProfile)
                        color: ccView.dock.accentFocus
                        font.pixelSize: ccView.host.sp(11)
                        font.weight: Font.Medium
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: ccView.host.sp(5)

                    Repeater {
                        model: ccView.backend.powerProfileChoices
                        delegate: Rectangle {
                            id: profBtn
                            required property string modelData
                            readonly property bool selected: ccView.backend.powerProfile === profBtn.modelData

                            Layout.fillWidth: true
                            implicitHeight: ccView.host.sp(28)
                            radius: ccView.host.sp(8)
                            color: profBtn.selected
                                   ? ccView.dock.accentFocus
                                   : (profMa.containsMouse ? ccView.host.tileHoverColor : ccView.host.trackBgColor)

                            Behavior on color { ColorAnimation { duration: 120 } }

                            Row {
                                anchors.centerIn: parent
                                spacing: ccView.host.sp(4)

                                Kirigami.Icon {
                                    source: profBtn.modelData === "power-saver"
                                            ? "battery-profile-powersave-symbolic"
                                            : (profBtn.modelData === "performance"
                                               ? "battery-profile-performance-symbolic"
                                               : "battery-profile-balanced-symbolic")
                                    implicitWidth: ccView.host.sp(13)
                                    implicitHeight: ccView.host.sp(13)
                                    isMask: true
                                    color: profBtn.selected ? "#12141A" : ccView.dock.themeTextPrimary
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Text {
                                    text: profBtn.modelData === "power-saver"
                                          ? qsTr("Economia")
                                          : (profBtn.modelData === "performance"
                                             ? qsTr("Desempenho")
                                             : qsTr("Equilibrado"))
                                    color: profBtn.selected ? "#12141A" : ccView.dock.themeTextPrimary
                                    font.pixelSize: ccView.host.sp(11)
                                    font.weight: profBtn.selected ? Font.DemiBold : Font.Medium
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            MouseArea {
                                id: profMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ccView.backend.setPowerProfile(profBtn.modelData)
                            }
                        }
                    }
                }
            }
        }

        // ─────── CARTÃO DE SOM (VOLUME + SELETOR DE SAÍDA DE ÁUDIO) ───────
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: Math.round(somCol.implicitHeight + ccView.host.sp(20))
            radius: ccView.host.sp(13)
            color: ccView.host.tileBgColor
            border.color: ccView.host.panelBorderColor
            border.width: 1
            clip: true

            ColumnLayout {
                id: somCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: ccView.host.sp(10)
                spacing: ccView.host.sp(6)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: ccView.host.sp(6)

                    Text {
                        text: qsTr("Som")
                        color: ccView.dock.themeTextPrimary
                        font.pixelSize: ccView.host.sp(12)
                        font.weight: Font.DemiBold
                    }

                    Rectangle {
                        visible: Boolean(ccView.backend.audioOutputs && ccView.backend.audioOutputs.length > 0)
                        Layout.fillWidth: true
                        implicitHeight: ccView.host.sp(20)
                        radius: ccView.host.sp(6)
                        color: outToggleMa.containsMouse ? ccView.host.tileHoverColor : "transparent"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: ccView.host.sp(4)
                            anchors.rightMargin: ccView.host.sp(4)
                            spacing: ccView.host.sp(4)

                            Text {
                                Layout.fillWidth: true
                                text: {
                                    const list = ccView.backend.audioOutputs || []
                                    for (let i = 0; i < list.length; ++i) {
                                        if (list[i] && list[i].active === true) return String(list[i].label || "")
                                    }
                                    return list.length > 0 ? String(list[0].label || "") : ""
                                }
                                color: ccView.dock.themeTextSecondary
                                font.pixelSize: ccView.host.sp(11)
                                elide: Text.ElideRight
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Kirigami.Icon {
                                source: ccView.audioOutputsExpanded ? "go-up-symbolic" : "go-down-symbolic"
                                implicitWidth: ccView.host.sp(11)
                                implicitHeight: ccView.host.sp(11)
                                isMask: true
                                color: ccView.audioOutputsExpanded ? ccView.dock.accentFocus : ccView.dock.themeTextSecondary
                                Layout.alignment: Qt.AlignVCenter
                            }
                        }

                        MouseArea {
                            id: outToggleMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                ccView.audioOutputsExpanded = !ccView.audioOutputsExpanded
                                if (ccView.audioOutputsExpanded) {
                                    ccView.backend.refreshAudioOutputs()
                                }
                            }
                        }
                    }

                    Item {
                        visible: !(ccView.backend.audioOutputs && ccView.backend.audioOutputs.length > 0)
                        Layout.fillWidth: true
                    }

                    Text {
                        text: ccView.backend.volumeMuted ? qsTr("Mudo") : (ccView.backend.volumePercent + "%")
                        color: ccView.dock.themeTextSecondary
                        font.pixelSize: ccView.host.sp(12)
                        font.weight: Font.Medium
                    }

                    Rectangle {
                        implicitWidth: ccView.host.sp(22)
                        implicitHeight: ccView.host.sp(22)
                        radius: ccView.host.sp(6)
                        color: audioCfgMa.containsMouse ? ccView.host.tileHoverColor : "transparent"
                        Kirigami.Icon {
                            anchors.centerIn: parent
                            source: "configure"
                            implicitWidth: ccView.host.sp(13)
                            implicitHeight: ccView.host.sp(13)
                            isMask: true
                            color: ccView.dock.themeTextSecondary
                        }
                        MouseArea {
                            id: audioCfgMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                ccView.backend.openSystemSettings("kcm_pulseaudio")
                                ccView.host.closeHost()
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: ccView.host.sp(8)

                    Rectangle {
                        implicitWidth: ccView.host.sp(24)
                        implicitHeight: ccView.host.sp(24)
                        radius: Math.round(implicitHeight / 2)
                        color: muteMa.containsMouse ? ccView.host.tileHoverColor : "transparent"
                        Kirigami.Icon {
                            anchors.centerIn: parent
                            source: (ccView.backend.volumeMuted || ccView.backend.volumePercent === 0)
                                    ? "audio-volume-muted-symbolic"
                                    : (ccView.backend.volumePercent < 40 ? "audio-volume-low-symbolic" : "audio-volume-high-symbolic")
                            implicitWidth: ccView.host.sp(15)
                            implicitHeight: ccView.host.sp(15)
                            isMask: true
                            color: ccView.backend.volumeMuted ? ccView.dock.themeTextSecondary : ccView.dock.accentFocus
                        }
                        MouseArea {
                            id: muteMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ccView.backend.toggleMute()
                        }
                    }

                    GlassSlider {
                        id: volSlider
                        Layout.fillWidth: true
                        // Preserva 0..100% no uso normal, mas acompanha até 150% sem salto brusco quando o volume já está amplificado.
                        property real effectiveMaxVol: 100
                        readonly property int backendVol: ccView.backend.volumePercent
                        onBackendVolChanged: {
                            if (!dragging) {
                                effectiveMaxVol = backendVol > 100 ? 150 : 100
                            }
                        }
                        Component.onCompleted: effectiveMaxVol = backendVol > 100 ? 150 : 100
                        value: Math.min(effectiveMaxVol, backendVol)
                        maxValue: effectiveMaxVol
                        onSliderMoved: (val) => ccView.backend.setVolumePercent(Math.round(val))
                    }
                }

                // Lista expansível de dispositivos de saída de áudio (PipeWire / PulseAudio)
                ColumnLayout {
                    visible: ccView.audioOutputsExpanded && Boolean(ccView.backend.audioOutputs && ccView.backend.audioOutputs.length > 0)
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    spacing: 3

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        color: ccView.host.panelBorderColor
                        opacity: 0.7
                    }

                    Text {
                        Layout.topMargin: 2
                        text: qsTr("Saída de Áudio")
                        color: ccView.dock.themeTextSecondary
                        font.pixelSize: ccView.host.sp(10)
                        font.weight: Font.DemiBold
                    }

                    Repeater {
                        model: ccView.audioOutputsExpanded ? ccView.backend.audioOutputs : []
                        delegate: Rectangle {
                            id: outRow
                            required property var modelData
                            readonly property bool isSelected: outRow.modelData.active === true
                            Layout.fillWidth: true
                            implicitHeight: ccView.host.sp(30)
                            radius: ccView.host.sp(8)
                            color: outRow.isSelected
                                   ? Qt.rgba(ccView.dock.accentFocus.r, ccView.dock.accentFocus.g, ccView.dock.accentFocus.b, 0.16)
                                   : (outRowMa.containsMouse ? ccView.host.tileHoverColor : "transparent")

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: ccView.host.sp(8)
                                anchors.rightMargin: ccView.host.sp(8)
                                spacing: ccView.host.sp(8)

                                Kirigami.Icon {
                                    source: String(outRow.modelData.iconName || "audio-speakers-symbolic")
                                    implicitWidth: ccView.host.sp(14)
                                    implicitHeight: ccView.host.sp(14)
                                    isMask: true
                                    color: outRow.isSelected ? ccView.dock.accentFocus : ccView.dock.themeTextSecondary
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: String(outRow.modelData.label || outRow.modelData.name || "")
                                    color: ccView.dock.themeTextPrimary
                                    font.pixelSize: ccView.host.sp(12)
                                    font.weight: outRow.isSelected ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                Kirigami.Icon {
                                    visible: outRow.isSelected
                                    source: "checkmark-symbolic"
                                    implicitWidth: ccView.host.sp(13)
                                    implicitHeight: ccView.host.sp(13)
                                    isMask: true
                                    color: ccView.dock.accentFocus
                                    Layout.alignment: Qt.AlignVCenter
                                }
                            }

                            MouseArea {
                                id: outRowMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ccView.backend.setDefaultAudioOutput(String(outRow.modelData.name || ""))
                            }
                        }
                    }
                }
            }
        }

        // ─────── CARTÃO DE BRILHO (Apenas se suportado pelo monitor/laptop) ───────
        Rectangle {
            visible: ccView.backend.hasBrightness
            Layout.fillWidth: true
            implicitHeight: ccView.host.sp(60)
            radius: ccView.host.sp(13)
            color: ccView.host.tileBgColor
            border.color: ccView.host.panelBorderColor
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: ccView.host.sp(10)
                spacing: ccView.host.sp(6)

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: ccView.backend.brightnessDisplayLabel.length > 0
                              ? qsTr("Brilho · %1").arg(ccView.backend.brightnessDisplayLabel)
                              : qsTr("Brilho da Tela")
                        color: ccView.dock.themeTextPrimary
                        font.pixelSize: ccView.host.sp(12)
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    Text {
                        text: ccView.backend.brightnessPercent + "%"
                        color: ccView.dock.themeTextSecondary
                        font.pixelSize: ccView.host.sp(12)
                        font.weight: Font.Medium
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: ccView.host.sp(8)

                    Kirigami.Icon {
                        source: "brightness-high-symbolic"
                        implicitWidth: ccView.host.sp(15)
                        implicitHeight: ccView.host.sp(15)
                        isMask: true
                        color: ccView.dock.accentFocus
                    }

                    GlassSlider {
                        Layout.fillWidth: true
                        value: ccView.backend.brightnessPercent
                        maxValue: 100
                        onSliderMoved: (val) => ccView.backend.setBrightnessPercent(Math.round(val))
                    }
                }
            }
        }

        // ─────── CARTÃO DE LUZ NOTURNA (NIGHT SHIFT / KWin NightLight) ───────
        Rectangle {
            visible: ccView.backend.nightLightAvailable
            Layout.fillWidth: true
            implicitHeight: Math.round(nightCol.implicitHeight + ccView.host.sp(18))
            radius: ccView.host.sp(13)
            color: ccView.host.tileBgColor
            border.color: ccView.backend.nightLightActive
                          ? Qt.rgba(0.96, 0.62, 0.04, 0.42)
                          : ccView.host.panelBorderColor
            border.width: 1

            ColumnLayout {
                id: nightCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: ccView.host.sp(9)
                spacing: ccView.host.sp(7)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: ccView.host.sp(9)

                    Rectangle {
                        implicitWidth: ccView.host.sp(28)
                        implicitHeight: ccView.host.sp(28)
                        radius: Math.round(implicitHeight / 2)
                        color: ccView.backend.nightLightActive ? "#F59E0B" : ccView.host.trackBgColor
                        Layout.alignment: Qt.AlignVCenter
                        Behavior on color { ColorAnimation { duration: 140 } }

                        Kirigami.Icon {
                            anchors.centerIn: parent
                            source: "redshift-status-on-symbolic"
                            implicitWidth: ccView.host.sp(14)
                            implicitHeight: ccView.host.sp(14)
                            isMask: true
                            color: ccView.backend.nightLightActive ? "#12141A" : ccView.dock.themeTextPrimary
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Layout.alignment: Qt.AlignVCenter

                        Text {
                            text: qsTr("Luz Noturna")
                            color: ccView.dock.themeTextPrimary
                            font.pixelSize: ccView.host.sp(12)
                            font.weight: Font.DemiBold
                        }

                        Text {
                            text: ccView.backend.nightLightActive
                                  ? qsTr("Ativa · %1 K").arg(ccView.backend.nightLightTemperature)
                                  : qsTr("Desativada")
                            color: ccView.dock.themeTextSecondary
                            font.pixelSize: ccView.host.sp(11)
                        }
                    }

                    Rectangle {
                        implicitWidth: ccView.host.sp(38)
                        implicitHeight: ccView.host.sp(22)
                        radius: Math.round(implicitHeight / 2)
                        color: ccView.backend.nightLightActive ? "#F59E0B" : ccView.host.trackBgColor
                        Layout.alignment: Qt.AlignVCenter
                        Behavior on color { ColorAnimation { duration: 140 } }

                        Rectangle {
                            width: ccView.host.sp(16)
                            height: ccView.host.sp(16)
                            radius: Math.round(width / 2)
                            anchors.verticalCenter: parent.verticalCenter
                            x: ccView.backend.nightLightActive ? (parent.width - width - 3) : 3
                            color: "#FFFFFF"
                            Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ccView.backend.toggleNightLight()
                        }
                    }
                }

                RowLayout {
                    visible: ccView.backend.nightLightActive
                    Layout.fillWidth: true
                    spacing: ccView.host.sp(8)

                    Text {
                        text: qsTr("Quente")
                        color: ccView.dock.themeTextSecondary
                        font.pixelSize: ccView.host.sp(10)
                        Layout.alignment: Qt.AlignVCenter
                    }

                    GlassSlider {
                        Layout.fillWidth: true
                        minValue: 2500
                        maxValue: 5500
                        value: ccView.backend.nightLightTemperature
                        fillColor: "#F59E0B"
                        onSliderMoved: (val) => ccView.backend.setNightLightTemperature(Math.round(val / 50) * 50)
                    }

                    Text {
                        text: qsTr("Suave")
                        color: ccView.dock.themeTextSecondary
                        font.pixelSize: ccView.host.sp(10)
                        Layout.alignment: Qt.AlignVCenter
                    }
                }
            }
        }

        // ─────── CARTÃO DE MÍDIA (MPRIS2) ───────
        Rectangle {
            visible: ccView.backend.mediaActive
            Layout.fillWidth: true
            implicitHeight: ccView.host.sp(68)
            radius: ccView.host.sp(13)
            color: ccView.host.tileBgColor
            border.color: ccView.host.panelBorderColor
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.margins: ccView.host.sp(10)
                spacing: ccView.host.sp(10)

                Rectangle {
                    implicitWidth: ccView.host.sp(46)
                    implicitHeight: ccView.host.sp(46)
                    radius: ccView.host.sp(9)
                    color: Qt.rgba(ccView.dock.accentFocus.r, ccView.dock.accentFocus.g, ccView.dock.accentFocus.b, 0.18)
                    clip: true

                    Image {
                        id: artImg
                        anchors.fill: parent
                        source: ccView.backend.mediaArtUrl
                        sourceSize: Qt.size(92, 92)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        visible: status === Image.Ready
                    }

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        visible: artImg.status !== Image.Ready
                        source: "media-playback-start-symbolic"
                        implicitWidth: ccView.host.sp(20)
                        implicitHeight: ccView.host.sp(20)
                        isMask: true
                        color: ccView.dock.accentFocus
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Layout.alignment: Qt.AlignVCenter

                    Text {
                        Layout.fillWidth: true
                        text: ccView.backend.mediaTitle || ccView.backend.mediaPlayerName || qsTr("Mídia")
                        color: ccView.dock.themeTextPrimary
                        font.pixelSize: ccView.host.sp(13)
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        text: ccView.backend.mediaArtist || ccView.backend.mediaPlayerName
                        color: ccView.dock.themeTextSecondary
                        font.pixelSize: ccView.host.sp(11)
                        elide: Text.ElideRight
                    }
                }

                Row {
                    spacing: 4
                    Layout.alignment: Qt.AlignVCenter

                    MediaBtn {
                        iconName: "media-skip-backward-symbolic"
                        onClicked: ccView.backend.mediaPrevious()
                    }
                    MediaBtn {
                        iconName: ccView.backend.mediaPlaying ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                        highlighted: true
                        onClicked: ccView.backend.mediaPlayPause()
                    }
                    MediaBtn {
                        iconName: "media-skip-forward-symbolic"
                        onClicked: ccView.backend.mediaNext()
                    }
                }
            }
        }

        // ─────── RODAPÉ: ATALHOS COMPACTOS + PREFERÊNCIAS ───────
        RowLayout {
            Layout.fillWidth: true
            spacing: ccView.host.sp(6)

            Rectangle {
                visible: ccView.backend.bluetoothAvailable
                implicitWidth: ccView.host.sp(32)
                implicitHeight: ccView.host.sp(32)
                radius: ccView.host.sp(9)
                color: themeQuickMa.containsMouse ? ccView.host.tileHoverColor : ccView.host.tileBgColor
                border.color: ccView.host.panelBorderColor
                border.width: 1

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: ccView.host.isLightTheme ? "weather-clear-symbolic" : "weather-clear-night-symbolic"
                    implicitWidth: ccView.host.sp(15)
                    implicitHeight: ccView.host.sp(15)
                    isMask: true
                    color: ccView.dock.accentFocus
                }

                MouseArea {
                    id: themeQuickMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        ccView.dock.liveFollowSystemTheme = false
                        ccView.dock.liveThemeMode = ccView.host.isLightTheme ? 0 : 1
                        ccView.dock.appSettings.followSystemTheme = false
                        ccView.dock.appSettings.themeMode = ccView.dock.liveThemeMode
                        if (typeof ccView.dock.appSettings.sync === "function") ccView.dock.appSettings.sync()
                    }
                }
            }

            Rectangle {
                implicitWidth: ccView.host.sp(32)
                implicitHeight: ccView.host.sp(32)
                radius: ccView.host.sp(9)
                color: shotQuickMa.containsMouse ? ccView.host.tileHoverColor : ccView.host.tileBgColor
                border.color: ccView.host.panelBorderColor
                border.width: 1

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: "camera-photo-symbolic"
                    implicitWidth: ccView.host.sp(15)
                    implicitHeight: ccView.host.sp(15)
                    isMask: true
                    color: ccView.dock.themeTextPrimary
                }

                MouseArea {
                    id: shotQuickMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        ccView.host.closeHost()
                        ccView.backend.takeScreenshot("region")
                    }
                }
            }

            Rectangle {
                implicitWidth: ccView.host.sp(32)
                implicitHeight: ccView.host.sp(32)
                radius: ccView.host.sp(9)
                color: styleQuickMa.containsMouse ? ccView.host.tileHoverColor : ccView.host.tileBgColor
                border.color: ccView.dock.liveTopBarStyle !== 0
                              ? Qt.rgba(ccView.dock.accentFocus.r, ccView.dock.accentFocus.g, ccView.dock.accentFocus.b, 0.45)
                              : ccView.host.panelBorderColor
                border.width: 1

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: "view-split-top-bottom-symbolic"
                    implicitWidth: ccView.host.sp(15)
                    implicitHeight: ccView.host.sp(15)
                    isMask: true
                    color: ccView.dock.liveTopBarStyle !== 0 ? ccView.dock.accentFocus : ccView.dock.themeTextPrimary
                }

                MouseArea {
                    id: styleQuickMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        ccView.dock.liveTopBarStyle = (ccView.dock.liveTopBarStyle + 1) % 4
                        ccView.dock.appSettings.topBarStyle = ccView.dock.liveTopBarStyle
                        if (typeof ccView.dock.appSettings.sync === "function") ccView.dock.appSettings.sync()
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: ccView.host.sp(32)
                radius: ccView.host.sp(9)
                color: prefsMa.containsMouse ? ccView.host.tileHoverColor : ccView.host.tileBgColor
                border.color: ccView.host.panelBorderColor
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: ccView.host.sp(10)
                    anchors.rightMargin: ccView.host.sp(10)
                    spacing: ccView.host.sp(8)

                    Kirigami.Icon {
                        source: "configure"
                        implicitWidth: ccView.host.sp(15)
                        implicitHeight: ccView.host.sp(15)
                        isMask: true
                        color: ccView.dock.accentIdle
                    }

                    Text {
                        Layout.fillWidth: true
                        text: qsTr("Preferências da AgildoDock…")
                        color: ccView.dock.themeTextPrimary
                        font.pixelSize: ccView.host.sp(12)
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }

                    Kirigami.Icon {
                        source: "go-next-context-symbolic"
                        implicitWidth: ccView.host.sp(12)
                        implicitHeight: ccView.host.sp(12)
                        isMask: true
                        color: ccView.dock.themeTextSecondary
                    }
                }

                MouseArea {
                    id: prefsMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        ccView.host.closeHost()
                        ccView.dock.openSettingsGlobal()
                    }
                }
            }
        }
        }
    }

    component QuickTile: Rectangle {
        id: tile
        required property string iconName
        required property string title
        property string subtitle: ""
        property bool active: false
        property bool expandable: false
        property bool expanded: false
        signal tileClicked()
        signal expandClicked()

        Layout.fillWidth: true
        implicitHeight: ccView.host.sp(54)
        radius: ccView.host.sp(13)
        color: tileMa.containsMouse ? ccView.host.tileHoverColor : ccView.host.tileBgColor
        border.color: (tile.active || tile.expanded)
                      ? Qt.rgba(ccView.dock.accentFocus.r, ccView.dock.accentFocus.g, ccView.dock.accentFocus.b, 0.36)
                      : ccView.host.panelBorderColor
        border.width: 1

        Behavior on color { ColorAnimation { duration: 100 } }

        MouseArea {
            id: tileMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: tile.tileClicked()
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: ccView.host.sp(10)
            anchors.rightMargin: tile.expandable ? ccView.host.sp(6) : ccView.host.sp(10)
            spacing: ccView.host.sp(8)

            Rectangle {
                implicitWidth: ccView.host.sp(30)
                implicitHeight: ccView.host.sp(30)
                radius: Math.round(implicitHeight / 2)
                color: tile.active ? ccView.dock.accentFocus : ccView.host.trackBgColor
                Layout.alignment: Qt.AlignVCenter

                Behavior on color { ColorAnimation { duration: 140 } }

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: tile.iconName
                    implicitWidth: ccView.host.sp(15)
                    implicitHeight: ccView.host.sp(15)
                    isMask: true
                    color: tile.active ? "#12141A" : ccView.dock.themeTextPrimary
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Layout.alignment: Qt.AlignVCenter

                Text {
                    Layout.fillWidth: true
                    text: tile.title
                    color: ccView.dock.themeTextPrimary
                    font.pixelSize: ccView.host.sp(12)
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    visible: tile.subtitle.length > 0
                    text: tile.subtitle
                    color: ccView.dock.themeTextSecondary
                    font.pixelSize: ccView.host.sp(11)
                    elide: Text.ElideRight
                }
            }

            Rectangle {
                visible: tile.expandable
                implicitWidth: ccView.host.sp(22)
                implicitHeight: ccView.host.sp(28)
                radius: ccView.host.sp(7)
                color: expMa.containsMouse ? ccView.host.tileHoverColor : "transparent"
                Layout.alignment: Qt.AlignVCenter

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: tile.expanded ? "go-up-symbolic" : "go-down-symbolic"
                    implicitWidth: ccView.host.sp(11)
                    implicitHeight: ccView.host.sp(11)
                    isMask: true
                    color: tile.expanded ? ccView.dock.accentFocus : ccView.dock.themeTextSecondary
                }

                MouseArea {
                    id: expMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: (mouse) => {
                        mouse.accepted = true
                        tile.expandClicked()
                    }
                }
            }
        }
    }

    component MediaBtn: Rectangle {
        id: mb
        required property string iconName
        property bool highlighted: false
        signal clicked()

        width: ccView.host.sp(26)
        height: ccView.host.sp(26)
        radius: Math.round(width / 2)
        color: mb.highlighted
               ? (mbMa.containsMouse ? ccView.dock.accentFocus : Qt.rgba(ccView.dock.accentFocus.r, ccView.dock.accentFocus.g, ccView.dock.accentFocus.b, 0.85))
               : (mbMa.containsMouse ? ccView.host.tileHoverColor : "transparent")

        Kirigami.Icon {
            anchors.centerIn: parent
            source: mb.iconName
            implicitWidth: ccView.host.sp(13)
            implicitHeight: ccView.host.sp(13)
            isMask: true
            color: mb.highlighted ? "#12141A" : ccView.dock.themeTextPrimary
        }

        MouseArea {
            id: mbMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: mb.clicked()
        }
    }

    component GlassSlider: Item {
        id: gs
        property real value: 50
        property real minValue: 0
        property real maxValue: 100
        property int throttleMs: 40
        property color fillColor: ccView.dock.accentFocus
        property bool dragging: false
        property real _dragValue: 50
        property bool _hasPending: false
        property real _pendingValue: 50
        readonly property real displayValue: gs.dragging ? gs._dragValue : gs.value
        readonly property real span: Math.max(1, gs.maxValue - gs.minValue)
        readonly property real normVal: Math.max(0, Math.min(1, (gs.displayValue - gs.minValue) / gs.span))
        signal sliderMoved(real newValue)

        implicitHeight: 20

        Timer {
            id: throttleTimer
            interval: Math.max(16, gs.throttleMs)
            repeat: false
            onTriggered: {
                if (gs._hasPending) {
                    gs._hasPending = false
                    gs.sliderMoved(gs._pendingValue)
                }
            }
        }

        Rectangle {
            id: track
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: 8
            radius: 4
            color: ccView.host.trackBgColor

            Rectangle {
                width: Math.max(height, Math.round(parent.width * gs.normVal))
                height: parent.height
                radius: parent.radius
                color: gs.fillColor
            }
        }

        Rectangle {
            x: Math.max(0, Math.min(gs.width - width, Math.round(gs.normVal * gs.width) - width / 2))
            anchors.verticalCenter: parent.verticalCenter
            width: 16
            height: 16
            radius: 8
            color: "#FFFFFF"
            border.color: Qt.rgba(0, 0, 0, 0.22)
            border.width: 1
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            function computeFromX(mx) {
                const ratio = Math.max(0, Math.min(1, mx / Math.max(1, width)))
                return gs.minValue + ratio * gs.span
            }
            onPressed: (mouse) => {
                const v = computeFromX(mouse.x)
                gs.dragging = true
                gs._dragValue = v
                gs._hasPending = false
                throttleTimer.stop()
                gs.sliderMoved(v)
                throttleTimer.start()
            }
            onPositionChanged: (mouse) => {
                if (!pressed) return
                const v = computeFromX(mouse.x)
                gs._dragValue = v
                if (!throttleTimer.running) {
                    gs._hasPending = false
                    gs.sliderMoved(v)
                    throttleTimer.start()
                } else {
                    gs._pendingValue = v
                    gs._hasPending = true
                }
            }
            onReleased: {
                if (gs._hasPending) {
                    gs._hasPending = false
                    throttleTimer.stop()
                    gs.sliderMoved(gs._pendingValue)
                }
                gs.dragging = false
            }
            onCanceled: {
                gs._hasPending = false
                throttleTimer.stop()
                gs.dragging = false
            }
        }
    }
}
