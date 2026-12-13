pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Conteúdo leve da Central de Notificações Liquid Glass (renderizado no DockTopBarPopupHost único).
Item {
    id: notifView

    required property var dock
    required property var host
    required property var backend

    readonly property real popupWidth: notifView.host.sp(340)
    readonly property real contentListH: notifView.backend.notifications.length === 0
        ? notifView.host.sp(124)
        : Math.min(notifView.host.sp(360), Math.max(notifView.host.sp(96), notifListCol.implicitHeight + 4))
    readonly property real popupHeight: Math.round(headerRow.implicitHeight + notifView.contentListH + notifView.host.sp(34))
    property double nowEpochSec: Math.floor(Date.now() / 1000)

    function relativeTimeLabel(tsSec, fallbackText) {
        const ts = Number(tsSec || 0)
        if (ts <= 0) return String(fallbackText || "")
        const diff = Math.max(0, Math.floor(notifView.nowEpochSec - ts))
        if (diff < 60) return qsTr("agora")
        if (diff < 3600) return qsTr("há %1 min").arg(Math.floor(diff / 60))
        if (diff < 86400) return qsTr("há %1 h").arg(Math.floor(diff / 3600))
        return String(fallbackText || "")
    }

    function onReopened() {
        notifView.nowEpochSec = Math.floor(Date.now() / 1000)
        if (notifView.backend) {
            notifView.backend.markNotificationsRead()
            notifView.backend.dismissActiveToast()
        }
    }

    Timer {
        interval: 30000
        repeat: true
        running: notifView.host.visible && notifView.backend.notifications.length > 0
        onTriggered: notifView.nowEpochSec = Math.floor(Date.now() / 1000)
    }

    Component.onCompleted: notifView.onReopened()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: notifView.host.sp(12)
        spacing: notifView.host.sp(10)

        // ─────── CABEÇALHO ───────
        RowLayout {
            id: headerRow
            Layout.fillWidth: true
            spacing: notifView.host.sp(6)

            Kirigami.Icon {
                source: notifView.backend.doNotDisturb ? "notifications-disabled-symbolic" : "notifications-symbolic"
                implicitWidth: notifView.host.sp(16)
                implicitHeight: notifView.host.sp(16)
                isMask: true
                color: notifView.backend.doNotDisturb ? notifView.dock.themeTextSecondary : notifView.dock.accentFocus
            }

            Text {
                text: qsTr("Notificações")
                color: notifView.dock.themeTextPrimary
                font.pixelSize: notifView.host.sp(13)
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            }

            // Pill Não Perturbe
            Rectangle {
                implicitWidth: dndRow.implicitWidth + notifView.host.sp(14)
                implicitHeight: notifView.host.sp(24)
                radius: Math.round(implicitHeight / 2)
                color: notifView.backend.doNotDisturb
                       ? notifView.dock.accentFocus
                       : (dndMa.containsMouse ? notifView.host.tileHoverColor : notifView.host.tileBgColor)
                border.color: notifView.backend.doNotDisturb ? notifView.dock.accentFocus : notifView.host.panelBorderColor
                border.width: 1

                Row {
                    id: dndRow
                    anchors.centerIn: parent
                    spacing: notifView.host.sp(4)

                    Kirigami.Icon {
                        source: notifView.backend.doNotDisturb ? "notifications-disabled-symbolic" : "notifications-symbolic"
                        implicitWidth: notifView.host.sp(12)
                        implicitHeight: notifView.host.sp(12)
                        isMask: true
                        color: notifView.backend.doNotDisturb ? "#12141A" : notifView.dock.themeTextSecondary
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: qsTr("Não Perturbe")
                        color: notifView.backend.doNotDisturb ? "#12141A" : notifView.dock.themeTextPrimary
                        font.pixelSize: notifView.host.sp(11)
                        font.weight: notifView.backend.doNotDisturb ? Font.DemiBold : Font.Medium
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                MouseArea {
                    id: dndMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        notifView.backend.toggleDoNotDisturb()
                        notifView.dock.liveTopBarDoNotDisturb = notifView.backend.doNotDisturb
                        notifView.dock.appSettings.topBarDoNotDisturb = notifView.dock.liveTopBarDoNotDisturb
                        if (typeof notifView.dock.appSettings.sync === "function") notifView.dock.appSettings.sync()
                    }
                }
            }

            // Botão Limpar Tudo
            Rectangle {
                visible: notifView.backend.notifications.length > 0
                implicitWidth: notifView.host.sp(24)
                implicitHeight: notifView.host.sp(24)
                radius: Math.round(implicitHeight / 2)
                color: clearMa.containsMouse ? notifView.host.tileHoverColor : notifView.host.tileBgColor
                border.color: notifView.host.panelBorderColor
                border.width: 1

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: "edit-clear-all-symbolic"
                    implicitWidth: notifView.host.sp(13)
                    implicitHeight: notifView.host.sp(13)
                    isMask: true
                    color: notifView.dock.themeTextPrimary
                }

                MouseArea {
                    id: clearMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: notifView.backend.clearAllNotifications()
                }
            }
        }

        // ─────── ESTADO VAZIO ───────
        Item {
            visible: notifView.backend.notifications.length === 0
            Layout.fillWidth: true
            Layout.fillHeight: true

            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width - 16
                spacing: 6

                Kirigami.Icon {
                    Layout.alignment: Qt.AlignHCenter
                    source: notifView.backend.doNotDisturb ? "notifications-disabled-symbolic" : "notifications-symbolic"
                    implicitWidth: notifView.host.sp(28)
                    implicitHeight: notifView.host.sp(28)
                    isMask: true
                    color: notifView.dock.themeTextSecondary
                    opacity: 0.65
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: notifView.backend.doNotDisturb ? qsTr("Não Perturbe ativado") : qsTr("Sem notificações")
                    color: notifView.dock.themeTextPrimary
                    font.pixelSize: notifView.host.sp(13)
                    font.weight: Font.Medium
                }

                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: notifView.backend.doNotDisturb
                          ? qsTr("Os alertas pop-up estão silenciados.")
                          : qsTr("Novas notificações dos aplicativos aparecerão aqui.")
                    color: notifView.dock.themeTextSecondary
                    font.pixelSize: notifView.host.sp(11)
                }
            }
        }

        // ─────── LISTA DE NOTIFICAÇÕES ───────
        Flickable {
            visible: notifView.backend.notifications.length > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: notifListCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: notifListCol
                width: parent.width
                spacing: 7

                Repeater {
                    model: notifView.backend.notifications
                    delegate: Rectangle {
                        id: notifCard
                        required property var modelData

                        Layout.fillWidth: true
                        implicitHeight: cardInner.implicitHeight + notifView.host.sp(16)
                        radius: notifView.host.sp(12)
                        color: cardMa.containsMouse ? notifView.host.tileHoverColor : notifView.host.tileBgColor
                        border.color: Number(notifCard.modelData.urgency || 1) >= 2
                                      ? Qt.rgba(1.0, 0.42, 0.42, 0.55)
                                      : notifView.host.panelBorderColor
                        border.width: 1

                        MouseArea {
                            id: cardMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                notifView.backend.invokeNotificationAction(Number(notifCard.modelData.id || 0), "default")
                                notifView.host.closeHost()
                            }
                        }

                        RowLayout {
                            id: cardInner
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: notifView.host.sp(8)
                            spacing: notifView.host.sp(8)

                            Kirigami.Icon {
                                source: String(notifCard.modelData.iconName || "notifications-symbolic")
                                implicitWidth: notifView.host.sp(24)
                                implicitHeight: notifView.host.sp(24)
                                smooth: true
                                Layout.alignment: Qt.AlignTop
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: notifView.host.sp(6)

                                    Text {
                                        text: String(notifCard.modelData.appName || "")
                                        color: notifView.dock.themeTextSecondary
                                        font.pixelSize: notifView.host.sp(11)
                                        font.weight: Font.Medium
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Text {
                                        text: notifView.relativeTimeLabel(notifCard.modelData.timestampSec, notifCard.modelData.timeText)
                                        color: notifView.dock.themeTextSecondary
                                        font.pixelSize: notifView.host.sp(10)
                                    }

                                    Rectangle {
                                        implicitWidth: notifView.host.sp(18)
                                        implicitHeight: notifView.host.sp(18)
                                        radius: Math.round(implicitHeight / 2)
                                        color: dismissMa.containsMouse ? notifView.host.tileHoverColor : "transparent"

                                        Kirigami.Icon {
                                            anchors.centerIn: parent
                                            source: "window-close-symbolic"
                                            implicitWidth: notifView.host.sp(11)
                                            implicitHeight: notifView.host.sp(11)
                                            isMask: true
                                            color: notifView.dock.themeTextSecondary
                                        }

                                        MouseArea {
                                            id: dismissMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: (mouse) => {
                                                mouse.accepted = true
                                                notifView.backend.dismissNotification(Number(notifCard.modelData.id || 0))
                                            }
                                        }
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: String(notifCard.modelData.summary || "")
                                    color: notifView.dock.themeTextPrimary
                                    font.pixelSize: notifView.host.sp(12)
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }

                                Text {
                                    visible: String(notifCard.modelData.body || "").length > 0
                                    Layout.fillWidth: true
                                    text: String(notifCard.modelData.body || "")
                                    color: notifView.dock.themeTextSecondary
                                    font.pixelSize: notifView.host.sp(11)
                                    wrapMode: Text.WordWrap
                                    elide: Text.ElideRight
                                    maximumLineCount: 3
                                }

                                Rectangle {
                                    id: otpBtn
                                    readonly property string otp: String(notifCard.modelData.otpCode || "")
                                    visible: otp.length > 0
                                    Layout.topMargin: notifView.host.sp(4)
                                    implicitWidth: otpRow.implicitWidth + notifView.host.sp(14)
                                    implicitHeight: notifView.host.sp(22)
                                    radius: Math.round(implicitHeight / 2)
                                    color: otpMa.containsMouse
                                           ? notifView.dock.accentFocus
                                           : Qt.rgba(notifView.dock.accentFocus.r, notifView.dock.accentFocus.g, notifView.dock.accentFocus.b, 0.20)
                                    border.color: Qt.rgba(notifView.dock.accentFocus.r, notifView.dock.accentFocus.g, notifView.dock.accentFocus.b, 0.50)
                                    border.width: 1

                                    Row {
                                        id: otpRow
                                        anchors.centerIn: parent
                                        spacing: notifView.host.sp(5)
                                        Kirigami.Icon {
                                            source: "edit-copy-symbolic"
                                            implicitWidth: notifView.host.sp(11)
                                            implicitHeight: notifView.host.sp(11)
                                            isMask: true
                                            color: otpMa.containsMouse ? "#12141A" : notifView.dock.accentFocus
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                        Text {
                                            text: qsTr("Copiar %1").arg(otpBtn.otp)
                                            color: otpMa.containsMouse ? "#12141A" : notifView.dock.accentFocus
                                            font.pixelSize: notifView.host.sp(11)
                                            font.weight: Font.Bold
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }

                                    MouseArea {
                                        id: otpMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: (mouse) => {
                                            mouse.accepted = true
                                            notifView.backend.copyToClipboard(otpBtn.otp, qsTr("Código copiado"))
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
}
