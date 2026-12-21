import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami

// Toast flutuante Liquid Glass (carregado sob demanda apenas quando chega uma notificação).
Window {
    id: toastWin

    required property var dock
    required property var topBar

    readonly property var toastData: (typeof topBarBackend !== "undefined" && topBarBackend && topBarBackend.activeToast)
                                     ? topBarBackend.activeToast : ({})
    readonly property bool hasToast: Number(toastData.id || 0) > 0
    readonly property bool isLightTheme: dock.liveThemeMode === 1
    readonly property bool isLiquidGlassStyle: dock.liveBg3dStyle !== 0
                                             && DockTheme.presetMaterial(dock.livePresetName).glassLensEnabled === true

    readonly property color toastBgColor: {
        if (isLiquidGlassStyle) {
            return isLightTheme ? Qt.rgba(0.95, 0.96, 0.99, 0.78) : Qt.rgba(0.08, 0.09, 0.13, 0.72)
        }
        return dock.themeMenuBg
    }
    readonly property color toastBorderColor: Number(toastData.urgency || 1) >= 2
        ? Qt.rgba(1.0, 0.42, 0.42, 0.65)
        : (isLightTheme ? Qt.rgba(0, 0, 0, 0.16) : Qt.rgba(1, 1, 1, 0.22))

    readonly property real popupScale: {
        var barS = (topBar && topBar.barScale) ? topBar.barScale : (Math.max(22, Math.min(52, dock.liveTopBarHeight)) / 26.0)
        return Math.max(1.18, Math.min(1.55, barS * 1.15))
    }
    function sp(px) { return Math.round(px * popupScale) }

    readonly property real shadowPad: 8
    readonly property real toastW: sp(324)
    readonly property real toastH: Math.max(sp(66), Math.round(toastContent.implicitHeight + sp(20)))

    width: Math.round(toastW + shadowPad * 2)
    height: Math.max(sp(82), Math.round(toastH + shadowPad * 2))
    minimumWidth: width
    minimumHeight: Math.max(sp(82), height)
    visible: false
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.NoDropShadowWindowHint
    color: "transparent"
    transientParent: null

    function applyToastBlur() {
        if (!visible || typeof topBarBackend === "undefined" || !topBarBackend) {
            return
        }
        if (toastCard.width > 10 && toastCard.height > 10) {
            topBarBackend.setTopBarBlur(
                toastWin, true,
                Math.round(toastCard.x), Math.round(toastCard.y),
                Math.round(toastCard.width), Math.round(toastCard.height),
                Math.round(toastCard.radius)
            )
        }
    }

    Timer {
        id: toastBlurSettle
        interval: 45
        repeat: false
        onTriggered: toastWin.applyToastBlur()
    }

    function syncPositionAndVisibility() {
        if (typeof topBarBackend === "undefined" || !topBarBackend) {
            return
        }
        if (!hasToast) {
            toastBlurSettle.stop()
            topBarBackend.setTopBarBlur(toastWin, false)
            toastWin.visible = false
            return
        }
        var anchorBottom = (!topBar && dock && dock.isTaskbarMode && dock.liveDockEdge === 0)
        var edgeOff = anchorBottom
            ? (dock.effectiveBarThickness + Math.round(dock.liveDockMargin * dock.liveScaleFactor) + 8)
            : (topBar ? topBar.popupTopOffset() : 30)
        var rightOff = (topBar && topBar.isFloating) ? topBar.floatingSideMargin : 10
        if (toastWin.width < 100) toastWin.width = Math.round(toastWin.toastW + toastWin.shadowPad * 2)
        if (toastWin.height < 60) toastWin.height = toastWin.sp(82)
        topBarBackend.positionTopBarPopup(
            toastWin,
            0,
            Math.max(4, Math.round(edgeOff - shadowPad + 4)),
            true,
            Math.max(4, Math.round(rightOff - shadowPad)),
            toastWin.width,
            toastWin.height,
            anchorBottom
        )
        if (!toastWin.visible) {
            toastWin.show()
        }
        applyToastBlur()
        Qt.callLater(applyToastBlur)
        toastBlurSettle.restart()
    }

    Component.onCompleted: {
        topBarBackend.initTopBarPopup(toastWin, "agildodock-topbar-toast", true)
        // Aguarda avaliação completa da geometria QML antes de mapear a superfície LayerShell!
        Qt.callLater(syncPositionAndVisibility)
    }

    onHasToastChanged: syncPositionAndVisibility()
    onToastHChanged: if (visible) toastBlurSettle.restart()

    HoverHandler {
        onHoveredChanged: topBarBackend.setToastHoverPaused(hovered)
    }

    Item {
        anchors.fill: parent

        Rectangle {
            id: toastCard
            x: toastWin.shadowPad
            y: toastWin.shadowPad
            width: toastWin.toastW
            height: toastWin.toastH
            radius: toastWin.sp(15)
            color: toastWin.toastBgColor
            border.color: toastWin.toastBorderColor
            border.width: 1
            clip: true

            opacity: toastWin.visible && toastWin.hasToast ? 1.0 : 0.0
            transform: Translate {
                y: (toastWin.visible && toastWin.hasToast) ? 0 : -10
                Behavior on y {
                    enabled: dock.liveAnimationProfile !== 3
                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                }
            }
            Behavior on opacity {
                enabled: dock.liveAnimationProfile !== 3
                NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: (mouse) => {
                    if (mouse.button === Qt.RightButton) {
                        topBarBackend.dismissActiveToast()
                    } else {
                        topBarBackend.invokeNotificationAction(Number(toastWin.toastData.id || 0), "default")
                    }
                }
            }

            RowLayout {
                id: toastContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: toastWin.sp(10)
                spacing: toastWin.sp(10)

                Kirigami.Icon {
                    source: String(toastWin.toastData.iconName || "notifications-symbolic")
                    implicitWidth: toastWin.sp(28)
                    implicitHeight: toastWin.sp(28)
                    smooth: true
                    Layout.alignment: Qt.AlignTop
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: toastWin.sp(6)

                        Text {
                            text: String(toastWin.toastData.appName || "")
                            color: dock.themeTextSecondary
                            font.pixelSize: toastWin.sp(11)
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            implicitWidth: toastWin.sp(18)
                            implicitHeight: toastWin.sp(18)
                            radius: Math.round(implicitHeight / 2)
                            color: closeToastMa.containsMouse
                                   ? (toastWin.isLightTheme ? Qt.rgba(0, 0, 0, 0.1) : Qt.rgba(1, 1, 1, 0.14))
                                   : "transparent"

                            Kirigami.Icon {
                                anchors.centerIn: parent
                                source: "window-close-symbolic"
                                implicitWidth: toastWin.sp(11)
                                implicitHeight: toastWin.sp(11)
                                isMask: true
                                color: dock.themeTextSecondary
                            }

                            MouseArea {
                                id: closeToastMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: (mouse) => {
                                    mouse.accepted = true
                                    topBarBackend.dismissActiveToast()
                                }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: String(toastWin.toastData.summary || "")
                        color: dock.themeTextPrimary
                        font.pixelSize: toastWin.sp(12)
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }

                    Text {
                        visible: String(toastWin.toastData.body || "").length > 0
                        Layout.fillWidth: true
                        text: String(toastWin.toastData.body || "")
                        color: dock.themeTextSecondary
                        font.pixelSize: toastWin.sp(11)
                        wrapMode: Text.WordWrap
                        elide: Text.ElideRight
                        maximumLineCount: 2
                    }

                    // Botão inteligente 1-clique para códigos 2FA/OTP detectados
                    Rectangle {
                        readonly property string otp: String(toastWin.toastData.otpCode || "")
                        visible: otp.length > 0
                        Layout.topMargin: toastWin.sp(4)
                        implicitWidth: toastOtpRow.implicitWidth + toastWin.sp(14)
                        implicitHeight: toastWin.sp(22)
                        radius: Math.round(implicitHeight / 2)
                        color: toastOtpMa.containsMouse
                               ? dock.accentFocus
                               : Qt.rgba(dock.accentFocus.r, dock.accentFocus.g, dock.accentFocus.b, 0.22)
                        border.color: Qt.rgba(dock.accentFocus.r, dock.accentFocus.g, dock.accentFocus.b, 0.55)
                        border.width: 1

                        Row {
                            id: toastOtpRow
                            anchors.centerIn: parent
                            spacing: toastWin.sp(5)
                            Kirigami.Icon {
                                source: "edit-copy-symbolic"
                                implicitWidth: toastWin.sp(11)
                                implicitHeight: toastWin.sp(11)
                                isMask: true
                                color: toastOtpMa.containsMouse ? "#12141A" : dock.accentFocus
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                text: qsTr("Copiar %1").arg(parent.parent.otp)
                                color: toastOtpMa.containsMouse ? "#12141A" : dock.accentFocus
                                font.pixelSize: toastWin.sp(11)
                                font.weight: Font.Bold
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        MouseArea {
                            id: toastOtpMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => {
                                mouse.accepted = true
                                topBarBackend.copyToClipboard(parent.otp, qsTr("Código copiado"))
                                topBarBackend.dismissActiveToast()
                            }
                        }
                    }
                }
            }
        }
    }
}
