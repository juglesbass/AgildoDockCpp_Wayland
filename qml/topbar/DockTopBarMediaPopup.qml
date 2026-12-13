pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Conteúdo leve "Tocando Agora" (Now Playing / Dynamic Island) renderizado no DockTopBarPopupHost único.
Item {
    id: mediaView

    required property var dock
    required property var host
    required property var backend

    readonly property real popupWidth: mediaView.host.sp(344)
    readonly property real popupHeight: Math.max(mediaView.host.sp(156), Math.round(mediaCol.implicitHeight + mediaView.host.sp(28)))

    function onReopened() {
        if (mediaView.backend) {
            mediaView.backend.refreshMediaPosition()
        }
    }

    function formatMicros(us) {
        const totalSec = Math.max(0, Math.floor(Number(us || 0) / 1000000))
        const h = Math.floor(totalSec / 3600)
        const m = Math.floor((totalSec % 3600) / 60)
        const s = totalSec % 60
        const sStr = (s < 10 ? "0" : "") + s
        if (h > 0) {
            const mStr = (m < 10 ? "0" : "") + m
            return h + ":" + mStr + ":" + sStr
        }
        return m + ":" + sStr
    }

    Component.onCompleted: mediaView.onReopened()

    Timer {
        interval: 1000
        repeat: true
        running: mediaView.host.visible && mediaView.backend.mediaActive && mediaView.backend.mediaPlaying
        onTriggered: mediaView.backend.refreshMediaPosition()
    }

    // Brilho ambiente Apple Music puxado da capa do álbum (textura minúscula 24x24 upscalada na GPU = <2KB VRAM)
    Item {
        anchors.fill: parent
        visible: mediaView.backend.mediaArtUrl.length > 0 && ambientArt.status === Image.Ready
        clip: true
        z: -1

        Image {
            id: ambientArt
            anchors.fill: parent
            source: mediaView.backend.mediaArtUrl
            sourceSize: Qt.size(24, 24)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            smooth: true
            opacity: mediaView.host.isLightTheme ? 0.16 : 0.25
        }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.72; color: mediaView.host.isLightTheme ? Qt.rgba(1, 1, 1, 0.55) : Qt.rgba(0.05, 0.06, 0.09, 0.55) }
                GradientStop { position: 1.0; color: mediaView.host.isLightTheme ? Qt.rgba(1, 1, 1, 0.85) : Qt.rgba(0.05, 0.06, 0.09, 0.82) }
            }
        }
    }

    ColumnLayout {
        id: mediaCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: mediaView.host.sp(14)
        spacing: mediaView.host.sp(12)

        // Cabeçalho: Capa grande + Título / Artista / Player
        RowLayout {
            Layout.fillWidth: true
            spacing: mediaView.host.sp(12)

            Rectangle {
                implicitWidth: mediaView.host.sp(64)
                implicitHeight: mediaView.host.sp(64)
                radius: mediaView.host.sp(12)
                color: Qt.rgba(mediaView.dock.accentFocus.r, mediaView.dock.accentFocus.g, mediaView.dock.accentFocus.b, 0.18)
                border.color: mediaView.host.panelBorderColor
                border.width: 1
                clip: true
                Layout.alignment: Qt.AlignVCenter

                Image {
                    id: bigArt
                    anchors.fill: parent
                    source: mediaView.backend.mediaArtUrl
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
                    implicitWidth: mediaView.host.sp(26)
                    implicitHeight: mediaView.host.sp(26)
                    isMask: true
                    color: mediaView.dock.accentFocus
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: mediaView.host.sp(3)
                Layout.alignment: Qt.AlignVCenter

                Rectangle {
                    visible: mediaView.backend.mediaPlayerName.length > 0
                    implicitWidth: playerBadgeTxt.implicitWidth + mediaView.host.sp(12)
                    implicitHeight: mediaView.host.sp(18)
                    radius: Math.round(implicitHeight / 2)
                    color: Qt.rgba(mediaView.dock.accentFocus.r, mediaView.dock.accentFocus.g, mediaView.dock.accentFocus.b, 0.16)

                    Text {
                        id: playerBadgeTxt
                        anchors.centerIn: parent
                        text: mediaView.backend.mediaPlayerName
                        color: mediaView.dock.accentFocus
                        font.pixelSize: mediaView.host.sp(10)
                        font.weight: Font.DemiBold
                    }
                }

                Text {
                    Layout.fillWidth: true
                    text: mediaView.backend.mediaTitle || mediaView.backend.mediaPlayerName || qsTr("Tocando Agora")
                    color: mediaView.dock.themeTextPrimary
                    font.pixelSize: mediaView.host.sp(14)
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    visible: mediaView.backend.mediaArtist.length > 0
                    text: mediaView.backend.mediaArtist
                    color: mediaView.dock.themeTextSecondary
                    font.pixelSize: mediaView.host.sp(12)
                    elide: Text.ElideRight
                }
            }
        }

        // Barra de progresso clicável (seek) quando a mídia informa duração
        ColumnLayout {
            id: seekCol
            visible: mediaView.backend.mediaLengthUs > 0
            Layout.fillWidth: true
            spacing: 4

            readonly property real progressRatio: mediaView.backend.mediaLengthUs > 0
                ? Math.max(0.0, Math.min(1.0, Number(mediaView.backend.mediaPositionUs) / Number(mediaView.backend.mediaLengthUs)))
                : 0.0

            Item {
                Layout.fillWidth: true
                implicitHeight: 16

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: 6
                    radius: 3
                    color: mediaView.host.trackBgColor

                    Rectangle {
                        width: Math.max(height, Math.round(parent.width * seekCol.progressRatio))
                        height: parent.height
                        radius: parent.radius
                        color: mediaView.dock.accentFocus
                    }
                }

                Rectangle {
                    visible: mediaView.backend.mediaCanSeek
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
                    enabled: mediaView.backend.mediaCanSeek
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    function seekAt(mx) {
                        const r = Math.max(0.0, Math.min(1.0, mx / Math.max(1, width)))
                        mediaView.backend.seekMediaToRatio(r)
                    }
                    onPressed: (mouse) => seekAt(mouse.x)
                    onPositionChanged: (mouse) => { if (pressed) seekAt(mouse.x) }
                }
            }

            RowLayout {
                Layout.fillWidth: true

                Text {
                    text: mediaView.formatMicros(mediaView.backend.mediaPositionUs)
                    color: mediaView.dock.themeTextSecondary
                    font.pixelSize: mediaView.host.sp(10)
                    font.weight: Font.Medium
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: mediaView.formatMicros(mediaView.backend.mediaLengthUs)
                    color: mediaView.dock.themeTextSecondary
                    font.pixelSize: mediaView.host.sp(10)
                    font.weight: Font.Medium
                }
            }
        }

        // Controles centrais (Anterior / Play-Pause / Próxima)
        Row {
            Layout.alignment: Qt.AlignHCenter
            spacing: mediaView.host.sp(14)

            Rectangle {
                width: mediaView.host.sp(34)
                height: mediaView.host.sp(34)
                radius: Math.round(width / 2)
                anchors.verticalCenter: parent.verticalCenter
                color: prevMa.containsMouse ? mediaView.host.tileHoverColor : mediaView.host.tileBgColor

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: "media-skip-backward-symbolic"
                    implicitWidth: mediaView.host.sp(16)
                    implicitHeight: mediaView.host.sp(16)
                    isMask: true
                    color: mediaView.dock.themeTextPrimary
                }
                MouseArea {
                    id: prevMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mediaView.backend.mediaPrevious()
                }
            }

            Rectangle {
                width: mediaView.host.sp(42)
                height: mediaView.host.sp(42)
                radius: Math.round(width / 2)
                anchors.verticalCenter: parent.verticalCenter
                color: playMa.containsMouse
                       ? mediaView.dock.accentFocus
                       : Qt.rgba(mediaView.dock.accentFocus.r, mediaView.dock.accentFocus.g, mediaView.dock.accentFocus.b, 0.88)

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: mediaView.backend.mediaPlaying ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                    implicitWidth: mediaView.host.sp(18)
                    implicitHeight: mediaView.host.sp(18)
                    isMask: true
                    color: "#12141A"
                }
                MouseArea {
                    id: playMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mediaView.backend.mediaPlayPause()
                }
            }

            Rectangle {
                width: mediaView.host.sp(34)
                height: mediaView.host.sp(34)
                radius: Math.round(width / 2)
                anchors.verticalCenter: parent.verticalCenter
                color: nextMa.containsMouse ? mediaView.host.tileHoverColor : mediaView.host.tileBgColor

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: "media-skip-forward-symbolic"
                    implicitWidth: mediaView.host.sp(16)
                    implicitHeight: mediaView.host.sp(16)
                    isMask: true
                    color: mediaView.dock.themeTextPrimary
                }
                MouseArea {
                    id: nextMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mediaView.backend.mediaNext()
                }
            }
        }

        // Seletor multi-player (quando 2+ players MPRIS2 estão ativos simultaneamente)
        ColumnLayout {
            visible: Boolean(mediaView.backend.mediaPlayers && mediaView.backend.mediaPlayers.length > 1)
            Layout.fillWidth: true
            spacing: 6

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: mediaView.host.panelBorderColor
                opacity: 0.7
            }

            Flow {
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: mediaView.backend.mediaPlayers
                    delegate: Rectangle {
                        id: playerPill
                        required property var modelData
                        readonly property bool isSel: playerPill.modelData.active === true
                        width: Math.min(mediaView.host.sp(148), pLbl.implicitWidth + mediaView.host.sp(18))
                        height: mediaView.host.sp(24)
                        radius: Math.round(height / 2)
                        color: playerPill.isSel
                               ? mediaView.dock.accentFocus
                               : (pMa.containsMouse ? mediaView.host.tileHoverColor : mediaView.host.tileBgColor)

                        Text {
                            id: pLbl
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, parent.width - mediaView.host.sp(14))
                            text: String(playerPill.modelData.label || "")
                            color: playerPill.isSel ? "#12141A" : mediaView.dock.themeTextPrimary
                            font.pixelSize: mediaView.host.sp(11)
                            font.weight: playerPill.isSel ? Font.DemiBold : Font.Normal
                            elide: Text.ElideRight
                        }

                        MouseArea {
                            id: pMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mediaView.backend.selectMediaPlayer(String(playerPill.modelData.service || ""))
                        }
                    }
                }
            }
        }
    }
}
