import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami

// Central de Notificações Liquid Glass da Barra Superior (carregada sob demanda via Loader + auto-unload).
Window {
    id: notifWin

    required property var dock
    required property var topBar

    readonly property bool isLightTheme: dock.liveThemeMode === 1
    readonly property bool isLiquidGlassStyle: dock.liveBg3dStyle !== 0 && dock.livePresetName === "Liquid Glass"

    readonly property color panelBgColor: {
        if (isLiquidGlassStyle) {
            return isLightTheme ? Qt.rgba(0.95, 0.96, 0.99, 0.74) : Qt.rgba(0.08, 0.09, 0.13, 0.66)
        }
        return dock.themeMenuBg
    }
    readonly property color cardBgColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.05) : Qt.rgba(1, 1, 1, 0.08)
    readonly property color cardHoverColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.09) : Qt.rgba(1, 1, 1, 0.13)
    readonly property color panelBorderColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.18)
    readonly property color panelInnerRimColor: isLightTheme ? Qt.rgba(1, 1, 1, 0.45) : Qt.rgba(1, 1, 1, 0.08)

    readonly property real shadowPad: 10
    readonly property real panelW: 340
    readonly property real contentListH: topBarBackend.notifications.length === 0
        ? 124
        : Math.min(360, Math.max(96, notifListCol.implicitHeight + 4))
    readonly property real panelH: Math.round(headerRow.implicitHeight + contentListH + 34)

    width: Math.round(panelW + shadowPad * 2)
    height: Math.round(panelH + shadowPad * 2)
    minimumWidth: width
    minimumHeight: height
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
    color: "transparent"
    transientParent: null

    function applyNotifBlur() {
        if (!visible || typeof topBarBackend === "undefined" || !topBarBackend) {
            return
        }
        if (notifPanel.width > 10 && notifPanel.height > 10) {
            topBarBackend.setTopBarBlur(
                notifWin, true,
                Math.round(notifPanel.x), Math.round(notifPanel.y),
                Math.round(notifPanel.width), Math.round(notifPanel.height),
                Math.round(notifPanel.radius)
            )
        }
    }

    Timer {
        id: notifBlurSettle
        interval: 45
        repeat: false
        onTriggered: notifWin.applyNotifBlur()
    }

    Timer {
        id: notifGraceTimer
        interval: 180
        repeat: false
    }

    Timer {
        id: notifFocusDismiss
        interval: 80
        repeat: false
        onTriggered: {
            if (notifWin.visible && !notifWin.active) {
                notifWin.closePanel()
            }
        }
    }

    Component.onCompleted: {
        topBarBackend.initTopBarPopup(notifWin, "agildodock-topbar-notif")
    }

    onPanelHChanged: {
        if (visible) {
            applyNotifBlur()
            notifBlurSettle.restart()
        }
    }

    onActiveChanged: {
        if (!active && visible && !notifGraceTimer.running) {
            notifFocusDismiss.restart()
        } else if (active) {
            notifFocusDismiss.stop()
        }
    }

    onVisibleChanged: {
        if (visible) {
            notifGraceTimer.restart()
            topBarBackend.markNotificationsRead()
            topBarBackend.dismissActiveToast()
            applyNotifBlur()
            Qt.callLater(applyNotifBlur)
            notifBlurSettle.restart()
        } else {
            notifBlurSettle.stop()
            notifFocusDismiss.stop()
            topBarBackend.setTopBarBlur(notifWin, false)
        }
    }

    Shortcut {
        sequences: [StandardKey.Cancel]
        onActivated: notifWin.closePanel()
    }

    function openPanel(marginTop, marginRight) {
        topBarBackend.positionTopBarPopup(
            notifWin,
            0,
            Math.max(0, Math.round(marginTop - shadowPad)),
            true,
            Math.max(0, Math.round(marginRight - shadowPad))
        )
        notifWin.show()
        notifWin.requestActivate()
    }

    function closePanel() {
        notifFocusDismiss.stop()
        notifBlurSettle.stop()
        notifWin.visible = false
    }

    Item {
        anchors.fill: parent

        Rectangle {
            id: notifPanel
            x: notifWin.shadowPad
            y: notifWin.shadowPad
            width: notifWin.panelW
            height: notifWin.panelH
            radius: 18
            color: notifWin.panelBgColor
            border.color: notifWin.panelBorderColor
            border.width: 1
            clip: true

            scale: notifWin.visible ? 1.0 : 0.95
            opacity: notifWin.visible ? 1.0 : 0.0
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
                    GradientStop { position: 0.0; color: notifWin.isLightTheme ? Qt.rgba(1, 1, 1, 0.25) : Qt.rgba(1, 1, 1, 0.08) }
                    GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                }
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Math.max(0, parent.radius - 1)
                color: "transparent"
                border.color: notifWin.panelInnerRimColor
                border.width: 1
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                // ─────── CABEÇALHO ───────
                RowLayout {
                    id: headerRow
                    Layout.fillWidth: true
                    spacing: 6

                    Kirigami.Icon {
                        source: topBarBackend.doNotDisturb ? "notifications-disabled-symbolic" : "notifications-symbolic"
                        implicitWidth: 16
                        implicitHeight: 16
                        isMask: true
                        color: topBarBackend.doNotDisturb ? dock.themeTextSecondary : dock.accentFocus
                    }

                    Text {
                        text: qsTr("Notificações")
                        color: dock.themeTextPrimary
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        Layout.fillWidth: true
                    }

                    // Pill Não Perturbe
                    Rectangle {
                        implicitWidth: dndRow.implicitWidth + 14
                        implicitHeight: 24
                        radius: 12
                        color: topBarBackend.doNotDisturb
                               ? dock.accentFocus
                               : (dndMa.containsMouse ? notifWin.cardHoverColor : notifWin.cardBgColor)
                        border.color: topBarBackend.doNotDisturb ? dock.accentFocus : notifWin.panelBorderColor
                        border.width: 1

                        Row {
                            id: dndRow
                            anchors.centerIn: parent
                            spacing: 4

                            Kirigami.Icon {
                                source: topBarBackend.doNotDisturb ? "notifications-disabled-symbolic" : "notifications-symbolic"
                                implicitWidth: 12
                                implicitHeight: 12
                                isMask: true
                                color: topBarBackend.doNotDisturb ? "#12141A" : dock.themeTextSecondary
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Text {
                                text: qsTr("Não Perturbe")
                                color: topBarBackend.doNotDisturb ? "#12141A" : dock.themeTextPrimary
                                font.pixelSize: 11
                                font.weight: topBarBackend.doNotDisturb ? Font.DemiBold : Font.Medium
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        MouseArea {
                            id: dndMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                topBarBackend.toggleDoNotDisturb()
                                dock.liveTopBarDoNotDisturb = topBarBackend.doNotDisturb
                                dock.appSettings.topBarDoNotDisturb = dock.liveTopBarDoNotDisturb
                                if (typeof dock.appSettings.sync === "function") dock.appSettings.sync()
                            }
                        }
                    }

                    // Botão Limpar Tudo
                    Rectangle {
                        visible: topBarBackend.notifications.length > 0
                        implicitWidth: 24
                        implicitHeight: 24
                        radius: 12
                        color: clearMa.containsMouse ? notifWin.cardHoverColor : notifWin.cardBgColor
                        border.color: notifWin.panelBorderColor
                        border.width: 1

                        Kirigami.Icon {
                            anchors.centerIn: parent
                            source: "edit-clear-all-symbolic"
                            implicitWidth: 13
                            implicitHeight: 13
                            isMask: true
                            color: dock.themeTextPrimary
                        }

                        MouseArea {
                            id: clearMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: topBarBackend.clearAllNotifications()
                        }
                    }
                }

                // ─────── ESTADO VAZIO ───────
                Item {
                    visible: topBarBackend.notifications.length === 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    ColumnLayout {
                        anchors.centerIn: parent
                        width: parent.width - 16
                        spacing: 6

                        Kirigami.Icon {
                            Layout.alignment: Qt.AlignHCenter
                            source: topBarBackend.doNotDisturb ? "notifications-disabled-symbolic" : "notifications-symbolic"
                            implicitWidth: 28
                            implicitHeight: 28
                            isMask: true
                            color: dock.themeTextSecondary
                            opacity: 0.65
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: topBarBackend.doNotDisturb ? qsTr("Não Perturbe ativado") : qsTr("Sem notificações")
                            color: dock.themeTextPrimary
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }

                        Text {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: topBarBackend.doNotDisturb
                                  ? qsTr("Os alertas pop-up estão silenciados.")
                                  : qsTr("Novas notificações dos aplicativos aparecerão aqui.")
                            color: dock.themeTextSecondary
                            font.pixelSize: 11
                        }
                    }
                }

                // ─────── LISTA DE NOTIFICAÇÕES ───────
                Flickable {
                    visible: topBarBackend.notifications.length > 0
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
                            model: topBarBackend.notifications
                            delegate: Rectangle {
                                id: notifCard
                                required property var modelData

                                Layout.fillWidth: true
                                implicitHeight: cardInner.implicitHeight + 16
                                radius: 12
                                color: cardMa.containsMouse ? notifWin.cardHoverColor : notifWin.cardBgColor
                                border.color: Number(modelData.urgency || 1) >= 2
                                              ? Qt.rgba(1.0, 0.42, 0.42, 0.55)
                                              : notifWin.panelBorderColor
                                border.width: 1

                                MouseArea {
                                    id: cardMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        topBarBackend.invokeNotificationAction(Number(modelData.id || 0), "default")
                                        notifWin.closePanel()
                                    }
                                }

                                RowLayout {
                                    id: cardInner
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.margins: 8
                                    spacing: 8

                                    Kirigami.Icon {
                                        source: String(modelData.iconName || "notifications-symbolic")
                                        implicitWidth: 24
                                        implicitHeight: 24
                                        smooth: true
                                        Layout.alignment: Qt.AlignTop
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            Text {
                                                text: String(modelData.appName || "")
                                                color: dock.themeTextSecondary
                                                font.pixelSize: 11
                                                font.weight: Font.Medium
                                                elide: Text.ElideRight
                                                Layout.fillWidth: true
                                            }

                                            Text {
                                                text: String(modelData.timeText || "")
                                                color: dock.themeTextSecondary
                                                font.pixelSize: 10
                                            }

                                            Rectangle {
                                                implicitWidth: 18
                                                implicitHeight: 18
                                                radius: 9
                                                color: dismissMa.containsMouse ? notifWin.cardHoverColor : "transparent"

                                                Kirigami.Icon {
                                                    anchors.centerIn: parent
                                                    source: "window-close-symbolic"
                                                    implicitWidth: 11
                                                    implicitHeight: 11
                                                    isMask: true
                                                    color: dock.themeTextSecondary
                                                }

                                                MouseArea {
                                                    id: dismissMa
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: (mouse) => {
                                                        mouse.accepted = true
                                                        topBarBackend.dismissNotification(Number(modelData.id || 0))
                                                    }
                                                }
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: String(modelData.summary || "")
                                            color: dock.themeTextPrimary
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                            elide: Text.ElideRight
                                            maximumLineCount: 1
                                        }

                                        Text {
                                            visible: String(modelData.body || "").length > 0
                                            Layout.fillWidth: true
                                            text: String(modelData.body || "")
                                            color: dock.themeTextSecondary
                                            font.pixelSize: 11
                                            wrapMode: Text.WordWrap
                                            elide: Text.ElideRight
                                            maximumLineCount: 3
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
