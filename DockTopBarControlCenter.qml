import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami

// Centro de Controle estilo macOS Liquid Glass (carregado sob demanda via Loader + auto-unload).
Window {
    id: ccWin

    required property var dock
    required property var topBar

    readonly property bool isLightTheme: dock.liveThemeMode === 1
    readonly property bool isLiquidGlassStyle: dock.liveBg3dStyle !== 0 && dock.livePresetName === "Liquid Glass"

    readonly property color panelBgColor: {
        if (isLiquidGlassStyle) {
            return isLightTheme ? Qt.rgba(0.95, 0.96, 0.99, 0.72) : Qt.rgba(0.08, 0.09, 0.13, 0.64)
        }
        return dock.themeMenuBg
    }
    readonly property color tileBgColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.055) : Qt.rgba(1, 1, 1, 0.08)
    readonly property color tileHoverColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.095) : Qt.rgba(1, 1, 1, 0.13)
    readonly property color panelBorderColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.18)
    readonly property color panelInnerRimColor: isLightTheme ? Qt.rgba(1, 1, 1, 0.45) : Qt.rgba(1, 1, 1, 0.08)
    readonly property color trackBgColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.16)

    readonly property real shadowPad: 10
    readonly property real panelW: 326
    readonly property real panelH: Math.round(mainCol.implicitHeight + 24)

    width: Math.round(panelW + shadowPad * 2)
    height: Math.round(panelH + shadowPad * 2)
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
    color: "transparent"
    transientParent: null

    function applyCcBlur() {
        if (!visible || typeof topBarBackend === "undefined" || !topBarBackend) {
            return
        }
        if (ccPanel.width > 10 && ccPanel.height > 10) {
            topBarBackend.setTopBarBlur(
                ccWin, true,
                Math.round(ccPanel.x), Math.round(ccPanel.y),
                Math.round(ccPanel.width), Math.round(ccPanel.height),
                Math.round(ccPanel.radius)
            )
        }
    }

    Timer {
        id: ccBlurSettle
        interval: 45
        repeat: false
        onTriggered: ccWin.applyCcBlur()
    }

    Timer {
        id: ccGraceTimer
        interval: 180
        repeat: false
    }

    Timer {
        id: ccFocusDismiss
        interval: 80
        repeat: false
        onTriggered: {
            if (ccWin.visible && !ccWin.active) {
                ccWin.closePanel()
            }
        }
    }

    Component.onCompleted: {
        topBarBackend.initTopBarPopup(ccWin, "agildodock-topbar-cc")
    }

    onPanelHChanged: {
        if (visible) {
            applyCcBlur()
            ccBlurSettle.restart()
        }
    }

    onActiveChanged: {
        if (!active && visible && !ccGraceTimer.running) {
            ccFocusDismiss.restart()
        } else if (active) {
            ccFocusDismiss.stop()
        }
    }

    onVisibleChanged: {
        if (visible) {
            ccGraceTimer.restart()
            topBarBackend.refreshControlCenter()
            applyCcBlur()
            Qt.callLater(applyCcBlur)
            ccBlurSettle.restart()
        } else {
            ccBlurSettle.stop()
            ccFocusDismiss.stop()
            topBarBackend.setTopBarBlur(ccWin, false)
        }
    }

    Shortcut {
        sequences: [StandardKey.Cancel]
        onActivated: ccWin.closePanel()
    }

    function openPanel(marginTop, marginRight) {
        topBarBackend.positionTopBarPopup(
            ccWin,
            0,
            Math.max(0, Math.round(marginTop - shadowPad)),
            true,
            Math.max(0, Math.round(marginRight - shadowPad))
        )
        ccWin.show()
        ccWin.requestActivate()
    }

    function closePanel() {
        ccFocusDismiss.stop()
        ccBlurSettle.stop()
        ccWin.visible = false
    }

    Item {
        anchors.fill: parent

        Rectangle {
            id: ccPanel
            x: ccWin.shadowPad
            y: ccWin.shadowPad
            width: ccWin.panelW
            height: ccWin.panelH
            radius: 18
            color: ccWin.panelBgColor
            border.color: ccWin.panelBorderColor
            border.width: 1
            clip: true

            scale: ccWin.visible ? 1.0 : 0.95
            opacity: ccWin.visible ? 1.0 : 0.0
            transformOrigin: Item.TopRight

            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: Math.max(20, Math.round(parent.height * 0.18))
                radius: parent.radius
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: ccWin.isLightTheme ? Qt.rgba(1, 1, 1, 0.25) : Qt.rgba(1, 1, 1, 0.08) }
                    GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                }
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Math.max(0, parent.radius - 1)
                color: "transparent"
                border.color: ccWin.panelInnerRimColor
                border.width: 1
            }

            ColumnLayout {
                id: mainCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 10

                // ─────── GRELHA 2×2 DE ATALHOS RÁPIDOS ───────
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    rowSpacing: 8
                    columnSpacing: 8

                    QuickTile {
                        iconName: topBarBackend.networkIcon
                        title: topBarBackend.networkType === "wifi" ? qsTr("Wi-Fi") : qsTr("Rede")
                        subtitle: topBarBackend.networkConnected
                                  ? (topBarBackend.networkName || qsTr("Conectado"))
                                  : qsTr("Desconectado")
                        active: topBarBackend.networkConnected
                        onTileClicked: {
                            topBarBackend.openSystemSettings("kcm_networkmanagement")
                            ccWin.closePanel()
                        }
                    }

                    QuickTile {
                        visible: topBarBackend.bluetoothAvailable
                        iconName: "network-bluetooth-symbolic"
                        title: qsTr("Bluetooth")
                        subtitle: topBarBackend.bluetoothPowered ? qsTr("Ativado") : qsTr("Desativado")
                        active: topBarBackend.bluetoothPowered
                        onTileClicked: topBarBackend.toggleBluetooth()
                    }

                    QuickTile {
                        visible: !topBarBackend.bluetoothAvailable
                        iconName: "view-split-top-bottom-symbolic"
                        title: qsTr("Barra Superior")
                        subtitle: dock.liveTopBarStyle === 0 ? qsTr("Clássica") : qsTr("Flutuante")
                        active: dock.liveTopBarStyle === 1
                        onTileClicked: {
                            dock.liveTopBarStyle = dock.liveTopBarStyle === 0 ? 1 : 0
                            dock.appSettings.topBarStyle = dock.liveTopBarStyle
                            if (typeof dock.appSettings.sync === "function") dock.appSettings.sync()
                        }
                    }

                    QuickTile {
                        iconName: ccWin.isLightTheme ? "weather-clear-symbolic" : "weather-clear-night-symbolic"
                        title: qsTr("Aparência")
                        subtitle: ccWin.isLightTheme ? qsTr("Claro") : qsTr("Escuro")
                        active: !ccWin.isLightTheme
                        onTileClicked: {
                            dock.liveFollowSystemTheme = false
                            dock.liveThemeMode = ccWin.isLightTheme ? 0 : 1
                            dock.appSettings.followSystemTheme = false
                            dock.appSettings.themeMode = dock.liveThemeMode
                            if (typeof dock.appSettings.sync === "function") dock.appSettings.sync()
                        }
                    }

                    QuickTile {
                        iconName: "preferences-desktop-display-symbolic"
                        title: qsTr("Auto-ocultar Doca")
                        subtitle: dock.liveBehaviorAutoHide ? qsTr("Ativado") : qsTr("Desativado")
                        active: dock.liveBehaviorAutoHide
                        onTileClicked: {
                            dock.liveBehaviorAutoHide = !dock.liveBehaviorAutoHide
                            dock.appSettings.behaviorAutoHide = dock.liveBehaviorAutoHide
                            if (typeof dock.appSettings.sync === "function") dock.appSettings.sync()
                        }
                    }
                }

                // ─────── CARTÃO DE SOM (VOLUME) ───────
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 62
                    radius: 13
                    color: ccWin.tileBgColor
                    border.color: ccWin.panelBorderColor
                    border.width: 1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                text: qsTr("Som")
                                color: dock.themeTextPrimary
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                Layout.fillWidth: true
                            }

                            Text {
                                text: topBarBackend.volumeMuted ? qsTr("Mudo") : (topBarBackend.volumePercent + "%")
                                color: dock.themeTextSecondary
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }

                            Rectangle {
                                implicitWidth: 22
                                implicitHeight: 22
                                radius: 6
                                color: audioCfgMa.containsMouse ? ccWin.tileHoverColor : "transparent"
                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    source: "configure"
                                    implicitWidth: 13
                                    implicitHeight: 13
                                    isMask: true
                                    color: dock.themeTextSecondary
                                }
                                MouseArea {
                                    id: audioCfgMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        topBarBackend.openSystemSettings("kcm_pulseaudio")
                                        ccWin.closePanel()
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Rectangle {
                                implicitWidth: 24
                                implicitHeight: 24
                                radius: 12
                                color: muteMa.containsMouse ? ccWin.tileHoverColor : "transparent"
                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    source: (topBarBackend.volumeMuted || topBarBackend.volumePercent === 0)
                                            ? "audio-volume-muted-symbolic"
                                            : (topBarBackend.volumePercent < 40 ? "audio-volume-low-symbolic" : "audio-volume-high-symbolic")
                                    implicitWidth: 15
                                    implicitHeight: 15
                                    isMask: true
                                    color: topBarBackend.volumeMuted ? dock.themeTextSecondary : dock.accentFocus
                                }
                                MouseArea {
                                    id: muteMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: topBarBackend.toggleMute()
                                }
                            }

                            GlassSlider {
                                Layout.fillWidth: true
                                value: Math.min(100, topBarBackend.volumePercent)
                                maxValue: 100
                                onSliderMoved: (val) => topBarBackend.setVolumePercent(Math.round(val))
                            }
                        }
                    }
                }

                // ─────── CARTÃO DE BRILHO (Apenas se suportado pelo monitor/laptop) ───────
                Rectangle {
                    visible: topBarBackend.hasBrightness
                    Layout.fillWidth: true
                    implicitHeight: 60
                    radius: 13
                    color: ccWin.tileBgColor
                    border.color: ccWin.panelBorderColor
                    border.width: 1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: qsTr("Brilho da Tela")
                                color: dock.themeTextPrimary
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                Layout.fillWidth: true
                            }
                            Text {
                                text: topBarBackend.brightnessPercent + "%"
                                color: dock.themeTextSecondary
                                font.pixelSize: 12
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Kirigami.Icon {
                                source: "brightness-high-symbolic"
                                implicitWidth: 15
                                implicitHeight: 15
                                isMask: true
                                color: dock.accentFocus
                            }

                            GlassSlider {
                                Layout.fillWidth: true
                                value: topBarBackend.brightnessPercent
                                maxValue: 100
                                onSliderMoved: (val) => topBarBackend.setBrightnessPercent(Math.round(val))
                            }
                        }
                    }
                }

                // ─────── CARTÃO DE MÍDIA (MPRIS2) ───────
                Rectangle {
                    visible: topBarBackend.mediaActive
                    Layout.fillWidth: true
                    implicitHeight: 68
                    radius: 13
                    color: ccWin.tileBgColor
                    border.color: ccWin.panelBorderColor
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 10

                        Rectangle {
                            implicitWidth: 46
                            implicitHeight: 46
                            radius: 9
                            color: Qt.rgba(dock.accentFocus.r, dock.accentFocus.g, dock.accentFocus.b, 0.18)
                            clip: true

                            Image {
                                id: artImg
                                anchors.fill: parent
                                source: topBarBackend.mediaArtUrl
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
                                implicitWidth: 20
                                implicitHeight: 20
                                isMask: true
                                color: dock.accentFocus
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Layout.alignment: Qt.AlignVCenter

                            Text {
                                Layout.fillWidth: true
                                text: topBarBackend.mediaTitle || topBarBackend.mediaPlayerName || qsTr("Mídia")
                                color: dock.themeTextPrimary
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: topBarBackend.mediaArtist || topBarBackend.mediaPlayerName
                                color: dock.themeTextSecondary
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                        }

                        Row {
                            spacing: 4
                            Layout.alignment: Qt.AlignVCenter

                            MediaBtn {
                                iconName: "media-skip-backward-symbolic"
                                onClicked: topBarBackend.mediaPrevious()
                            }
                            MediaBtn {
                                iconName: topBarBackend.mediaPlaying ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                                highlighted: true
                                onClicked: topBarBackend.mediaPlayPause()
                            }
                            MediaBtn {
                                iconName: "media-skip-forward-symbolic"
                                onClicked: topBarBackend.mediaNext()
                            }
                        }
                    }
                }

                // ─────── RODAPÉ: PREFERÊNCIAS ───────
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 32
                    radius: 9
                    color: prefsMa.containsMouse ? ccWin.tileHoverColor : ccWin.tileBgColor

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        Kirigami.Icon {
                            source: "configure"
                            implicitWidth: 15
                            implicitHeight: 15
                            isMask: true
                            color: dock.accentIdle
                        }

                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Preferências da AgildoDock…")
                            color: dock.themeTextPrimary
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }

                        Kirigami.Icon {
                            source: "go-next-context-symbolic"
                            implicitWidth: 12
                            implicitHeight: 12
                            isMask: true
                            color: dock.themeTextSecondary
                        }
                    }

                    MouseArea {
                        id: prefsMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            ccWin.closePanel()
                            dock.openSettingsGlobal()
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
        signal tileClicked()

        Layout.fillWidth: true
        implicitHeight: 54
        radius: 13
        color: tileMa.containsMouse ? ccWin.tileHoverColor : ccWin.tileBgColor
        border.color: tile.active
                      ? Qt.rgba(dock.accentFocus.r, dock.accentFocus.g, dock.accentFocus.b, 0.36)
                      : ccWin.panelBorderColor
        border.width: 1

        Behavior on color { ColorAnimation { duration: 100 } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 9

            Rectangle {
                implicitWidth: 30
                implicitHeight: 30
                radius: 15
                color: tile.active ? dock.accentFocus : ccWin.trackBgColor
                Layout.alignment: Qt.AlignVCenter

                Behavior on color { ColorAnimation { duration: 140 } }

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: tile.iconName
                    implicitWidth: 15
                    implicitHeight: 15
                    isMask: true
                    color: tile.active ? "#12141A" : dock.themeTextPrimary
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Layout.alignment: Qt.AlignVCenter

                Text {
                    Layout.fillWidth: true
                    text: tile.title
                    color: dock.themeTextPrimary
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    visible: tile.subtitle.length > 0
                    text: tile.subtitle
                    color: dock.themeTextSecondary
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
            }
        }

        MouseArea {
            id: tileMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: tile.tileClicked()
        }
    }

    component MediaBtn: Rectangle {
        id: mb
        required property string iconName
        property bool highlighted: false
        signal clicked()

        width: 26
        height: 26
        radius: 13
        color: mb.highlighted
               ? (mbMa.containsMouse ? dock.accentFocus : Qt.rgba(dock.accentFocus.r, dock.accentFocus.g, dock.accentFocus.b, 0.85))
               : (mbMa.containsMouse ? ccWin.tileHoverColor : "transparent")

        Kirigami.Icon {
            anchors.centerIn: parent
            source: mb.iconName
            implicitWidth: 13
            implicitHeight: 13
            isMask: true
            color: mb.highlighted ? "#12141A" : dock.themeTextPrimary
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
        property real maxValue: 100
        signal sliderMoved(real newValue)

        implicitHeight: 20

        Rectangle {
            id: track
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: 8
            radius: 4
            color: ccWin.trackBgColor

            Rectangle {
                width: Math.max(height, Math.round(parent.width * Math.max(0, Math.min(1, gs.value / Math.max(1, gs.maxValue)))))
                height: parent.height
                radius: parent.radius
                color: dock.accentFocus
            }
        }

        Rectangle {
            x: Math.max(0, Math.min(gs.width - width, Math.round((gs.value / Math.max(1, gs.maxValue)) * gs.width) - width / 2))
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
            function updateFromX(mx) {
                var ratio = Math.max(0, Math.min(1, mx / Math.max(1, width)))
                gs.sliderMoved(ratio * gs.maxValue)
            }
            onPressed: (mouse) => updateFromX(mouse.x)
            onPositionChanged: (mouse) => { if (pressed) updateFromX(mouse.x) }
        }
    }
}
