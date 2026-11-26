import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami

// Popup dedicado "Tocando Agora" (Now Playing / Dynamic Island) para MPRIS2.
// Carregado sob demanda via Loader com auto-unload após 6s fechado (zero custo em repouso).
Window {
    id: mediaWin

    required property var dock
    required property var topBar

    readonly property bool isLightTheme: dock.liveThemeMode === 1
    readonly property bool isLiquidGlassStyle: dock.liveBg3dStyle !== 0 && dock.livePresetName === "Liquid Glass"

    readonly property color panelBgColor: {
        if (isLiquidGlassStyle) {
            return isLightTheme ? Qt.rgba(0.95, 0.96, 0.99, 0.74) : Qt.rgba(0.08, 0.09, 0.13, 0.68)
        }
        return dock.themeMenuBg
    }
    readonly property color tileBgColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.055) : Qt.rgba(1, 1, 1, 0.08)
    readonly property color tileHoverColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.14)
    readonly property color panelBorderColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.18)
    readonly property color panelInnerRimColor: isLightTheme ? Qt.rgba(1, 1, 1, 0.45) : Qt.rgba(1, 1, 1, 0.08)
    readonly property color trackBgColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.17)

    readonly property real shadowPad: 10
    readonly property real panelW: 344
    readonly property real panelH: Math.max(156, Math.round(mediaCol.implicitHeight + 24))

    width: Math.round(panelW + shadowPad * 2)
    height: Math.round(panelH + shadowPad * 2)
    minimumWidth: width
    minimumHeight: height
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
    color: "transparent"
    transientParent: null

    function formatMicros(us) {
        var totalSec = Math.max(0, Math.floor(Number(us || 0) / 1000000))
        var h = Math.floor(totalSec / 3600)
        var m = Math.floor((totalSec % 3600) / 60)
        var s = totalSec % 60
        var sStr = (s < 10 ? "0" : "") + s
        if (h > 0) {
            var mStr = (m < 10 ? "0" : "") + m
            return h + ":" + mStr + ":" + sStr
        }
        return m + ":" + sStr
    }

    function applyMediaBlur() {
        if (!visible || typeof topBarBackend === "undefined" || !topBarBackend) {
            return
        }
        if (mediaPanel.width > 10 && mediaPanel.height > 10) {
            topBarBackend.setTopBarBlur(
                mediaWin, true,
                Math.round(mediaPanel.x), Math.round(mediaPanel.y),
                Math.round(mediaPanel.width), Math.round(mediaPanel.height),
                Math.round(mediaPanel.radius)
            )
        }
    }

    Timer {
        id: mediaBlurSettle
        interval: 45
        repeat: false
        onTriggered: mediaWin.applyMediaBlur()
    }

    Timer {
        id: mediaGraceTimer
        interval: 180
        repeat: false
    }

    Timer {
        id: mediaFocusDismiss
        interval: 80
        repeat: false
        onTriggered: {
            if (mediaWin.visible && !mediaWin.active) {
                mediaWin.closePanel()
            }
        }
    }

    Timer {
        id: mediaPosTimer
        interval: 1000
        repeat: true
        running: mediaWin.visible && topBarBackend.mediaActive && topBarBackend.mediaPlaying
        onTriggered: topBarBackend.refreshMediaPosition()
    }

    Component.onCompleted: {
        topBarBackend.initTopBarPopup(mediaWin, "agildodock-topbar-media")
    }

    onPanelHChanged: {
        if (visible) {
            applyMediaBlur()
            mediaBlurSettle.restart()
        }
    }

    onActiveChanged: {
        if (!active && visible && !mediaGraceTimer.running) {
            mediaFocusDismiss.restart()
        } else if (active) {
            mediaFocusDismiss.stop()
        }
    }

    onVisibleChanged: {
        if (visible) {
            mediaGraceTimer.restart()
            topBarBackend.refreshMediaPosition()
            applyMediaBlur()
            Qt.callLater(applyMediaBlur)
            mediaBlurSettle.restart()
        } else {
            mediaBlurSettle.stop()
            mediaFocusDismiss.stop()
            topBarBackend.setTopBarBlur(mediaWin, false)
        }
    }

    Shortcut {
        sequences: [StandardKey.Cancel]
        onActivated: mediaWin.closePanel()
    }

    function openAt(marginLeft, marginTop) {
        topBarBackend.positionTopBarPopup(
            mediaWin,
            Math.max(0, Math.round(marginLeft - shadowPad)),
            Math.max(0, Math.round(marginTop - shadowPad)),
            false,
            0
        )
        mediaWin.show()
        mediaWin.requestActivate()
    }

    function closePanel() {
        mediaFocusDismiss.stop()
        mediaBlurSettle.stop()
        mediaWin.visible = false
    }

    Item {
        anchors.fill: parent

        Rectangle {
            id: mediaPanel
            x: mediaWin.shadowPad
            y: mediaWin.shadowPad
            width: mediaWin.panelW
            height: mediaWin.panelH
            radius: 18
            color: mediaWin.panelBgColor
            border.color: mediaWin.panelBorderColor
            border.width: 1
            clip: true

            scale: mediaWin.visible ? 1.0 : 0.95
            opacity: mediaWin.visible ? 1.0 : 0.0
            transformOrigin: Item.Top

            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

            // Reflexo vítreo superior
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: Math.max(20, Math.round(parent.height * 0.24))
                radius: parent.radius
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: mediaWin.isLightTheme ? Qt.rgba(1, 1, 1, 0.26) : Qt.rgba(1, 1, 1, 0.085) }
                    GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                }
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Math.max(0, parent.radius - 1)
                color: "transparent"
                border.color: mediaWin.panelInnerRimColor
                border.width: 1
            }

            ColumnLayout {
                id: mediaCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                spacing: 12

                // Cabeçalho: Capa grande + Título / Artista / Player
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Rectangle {
                        implicitWidth: 64
                        implicitHeight: 64
                        radius: 12
                        color: Qt.rgba(dock.accentFocus.r, dock.accentFocus.g, dock.accentFocus.b, 0.18)
                        border.color: mediaWin.panelBorderColor
                        border.width: 1
                        clip: true
                        Layout.alignment: Qt.AlignVCenter

                        Image {
                            id: bigArt
                            anchors.fill: parent
                            source: topBarBackend.mediaArtUrl
                            sourceSize: Qt.size(128, 128)
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                            visible: status === Image.Ready
                        }

                        Kirigami.Icon {
                            anchors.centerIn: parent
                            visible: bigArt.status !== Image.Ready
                            source: "media-playback-start-symbolic"
                            implicitWidth: 26
                            implicitHeight: 26
                            isMask: true
                            color: dock.accentFocus
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3
                        Layout.alignment: Qt.AlignVCenter

                        Rectangle {
                            visible: topBarBackend.mediaPlayerName.length > 0
                            implicitWidth: playerBadgeTxt.implicitWidth + 12
                            implicitHeight: 18
                            radius: 9
                            color: Qt.rgba(dock.accentFocus.r, dock.accentFocus.g, dock.accentFocus.b, 0.16)

                            Text {
                                id: playerBadgeTxt
                                anchors.centerIn: parent
                                text: topBarBackend.mediaPlayerName
                                color: dock.accentFocus
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: topBarBackend.mediaTitle || topBarBackend.mediaPlayerName || qsTr("Tocando Agora")
                            color: dock.themeTextPrimary
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            visible: topBarBackend.mediaArtist.length > 0
                            text: topBarBackend.mediaArtist
                            color: dock.themeTextSecondary
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }
                    }
                }

                // Barra de progresso clicável (seek) quando a mídia informa duração
                ColumnLayout {
                    id: seekCol
                    visible: topBarBackend.mediaLengthUs > 0
                    Layout.fillWidth: true
                    spacing: 4

                    readonly property real progressRatio: topBarBackend.mediaLengthUs > 0
                        ? Math.max(0.0, Math.min(1.0, Number(topBarBackend.mediaPositionUs) / Number(topBarBackend.mediaLengthUs)))
                        : 0.0

                    Item {
                        Layout.fillWidth: true
                        implicitHeight: 16

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: 6
                            radius: 3
                            color: mediaWin.trackBgColor

                            Rectangle {
                                width: Math.max(height, Math.round(parent.width * seekCol.progressRatio))
                                height: parent.height
                                radius: parent.radius
                                color: dock.accentFocus
                            }
                        }

                        Rectangle {
                            visible: topBarBackend.mediaCanSeek
                            x: Math.max(0, Math.min(parent.width - width, Math.round(seekCol.progressRatio * parent.width) - width / 2))
                            anchors.verticalCenter: parent.verticalCenter
                            width: 12
                            height: 12
                            radius: 6
                            color: "#FFFFFF"
                            border.color: Qt.rgba(0, 0, 0, 0.22)
                            border.width: 1
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: topBarBackend.mediaCanSeek
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            function seekAt(mx) {
                                var r = Math.max(0.0, Math.min(1.0, mx / Math.max(1, width)))
                                topBarBackend.seekMediaToRatio(r)
                            }
                            onPressed: (mouse) => seekAt(mouse.x)
                            onPositionChanged: (mouse) => { if (pressed) seekAt(mouse.x) }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            text: mediaWin.formatMicros(topBarBackend.mediaPositionUs)
                            color: dock.themeTextSecondary
                            font.pixelSize: 10
                            font.weight: Font.Medium
                        }

                        Item { Layout.fillWidth: true }

                        Text {
                            text: mediaWin.formatMicros(topBarBackend.mediaLengthUs)
                            color: dock.themeTextSecondary
                            font.pixelSize: 10
                            font.weight: Font.Medium
                        }
                    }
                }

                // Controles centrais (Anterior / Play-Pause / Próxima)
                Row {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 14

                    Rectangle {
                        width: 34
                        height: 34
                        radius: 17
                        anchors.verticalCenter: parent.verticalCenter
                        color: prevMa.containsMouse ? mediaWin.tileHoverColor : mediaWin.tileBgColor

                        Kirigami.Icon {
                            anchors.centerIn: parent
                            source: "media-skip-backward-symbolic"
                            implicitWidth: 16
                            implicitHeight: 16
                            isMask: true
                            color: dock.themeTextPrimary
                        }
                        MouseArea {
                            id: prevMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: topBarBackend.mediaPrevious()
                        }
                    }

                    Rectangle {
                        width: 42
                        height: 42
                        radius: 21
                        anchors.verticalCenter: parent.verticalCenter
                        color: playMa.containsMouse
                               ? dock.accentFocus
                               : Qt.rgba(dock.accentFocus.r, dock.accentFocus.g, dock.accentFocus.b, 0.88)

                        Kirigami.Icon {
                            anchors.centerIn: parent
                            source: topBarBackend.mediaPlaying ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                            implicitWidth: 18
                            implicitHeight: 18
                            isMask: true
                            color: "#12141A"
                        }
                        MouseArea {
                            id: playMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: topBarBackend.mediaPlayPause()
                        }
                    }

                    Rectangle {
                        width: 34
                        height: 34
                        radius: 17
                        anchors.verticalCenter: parent.verticalCenter
                        color: nextMa.containsMouse ? mediaWin.tileHoverColor : mediaWin.tileBgColor

                        Kirigami.Icon {
                            anchors.centerIn: parent
                            source: "media-skip-forward-symbolic"
                            implicitWidth: 16
                            implicitHeight: 16
                            isMask: true
                            color: dock.themeTextPrimary
                        }
                        MouseArea {
                            id: nextMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: topBarBackend.mediaNext()
                        }
                    }
                }

                // Seletor multi-player (quando 2+ players MPRIS2 estão ativos simultaneamente)
                ColumnLayout {
                    visible: topBarBackend.mediaPlayers && topBarBackend.mediaPlayers.length > 1
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        color: mediaWin.panelBorderColor
                        opacity: 0.7
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: topBarBackend.mediaPlayers
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool isSel: modelData.active === true
                                width: Math.min(148, pLbl.implicitWidth + 18)
                                height: 24
                                radius: 12
                                color: isSel
                                       ? dock.accentFocus
                                       : (pMa.containsMouse ? mediaWin.tileHoverColor : mediaWin.tileBgColor)

                                Text {
                                    id: pLbl
                                    anchors.centerIn: parent
                                    width: Math.min(implicitWidth, parent.width - 14)
                                    text: String(modelData.label || "")
                                    color: isSel ? "#12141A" : dock.themeTextPrimary
                                    font.pixelSize: 11
                                    font.weight: isSel ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                }

                                MouseArea {
                                    id: pMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: topBarBackend.selectMediaPlayer(String(modelData.service || ""))
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
