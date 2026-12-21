pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami

// OSD Liquid Glass flutuante (Volume, Mudo, Brilho, Modo Foco).
// Carregado sob demanda via Loader somente enquanto ativo — zero RAM/render thread em repouso.
Window {
    id: osdWin

    required property var dock
    required property var backend

    readonly property var stateData: (osdWin.backend && osdWin.backend.osdState) ? osdWin.backend.osdState : ({})
    readonly property bool isActive: osdWin.stateData.active === true
    readonly property bool isLightTheme: osdWin.dock.liveThemeMode === 1
    readonly property bool isLiquidGlassStyle: osdWin.dock.liveBg3dStyle !== 0
                                             && DockTheme.presetMaterial(osdWin.dock.livePresetName).glassLensEnabled === true

    readonly property color pillBgColor: {
        if (osdWin.isLiquidGlassStyle) {
            return osdWin.isLightTheme ? Qt.rgba(0.95, 0.96, 0.99, 0.78) : Qt.rgba(0.08, 0.09, 0.13, 0.72)
        }
        return osdWin.dock.themeMenuBg
    }
    readonly property color pillBorderColor: osdWin.isLightTheme ? Qt.rgba(0, 0, 0, 0.15) : Qt.rgba(1, 1, 1, 0.22)
    readonly property color trackColor: osdWin.isLightTheme ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.18)

    readonly property real popupScale: Math.max(1.18, Math.min(1.55, (Math.max(22, Math.min(52, osdWin.dock.liveTopBarHeight)) / 26.0) * 1.15))
    function sp(px) { return Math.round(px * popupScale) }

    readonly property real pad: 8
    readonly property int cardW: sp(236)
    readonly property int cardH: sp(52)

    width: osdWin.cardW + osdWin.pad * 2
    height: osdWin.cardH + osdWin.pad * 2
    minimumWidth: width
    minimumHeight: height
    visible: false
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.NoDropShadowWindowHint
    transientParent: null

    function applyOsdBlur() {
        if (!osdWin.visible || !osdWin.backend) {
            return
        }
        osdWin.backend.setTopBarBlur(
            osdWin,
            true,
            Math.round(osdCard.x),
            Math.round(osdCard.y),
            Math.round(osdCard.width),
            Math.round(osdCard.height),
            Math.round(osdCard.radius)
        )
    }

    Timer {
        id: osdBlurSettle
        interval: 40
        repeat: false
        onTriggered: osdWin.applyOsdBlur()
    }

    function syncVisibility() {
        if (!osdWin.backend) {
            return
        }
        if (!osdWin.isActive) {
            osdBlurSettle.stop()
            osdWin.backend.setTopBarBlur(osdWin, false)
            osdWin.visible = false
            return
        }
        const bottomGap = Math.max(96, Math.round((osdWin.dock.liveDockThickness + osdWin.dock.liveDockMargin + 26) * osdWin.dock.liveScaleFactor))
        osdWin.backend.positionOsdWindow(osdWin, osdWin.width, osdWin.height, bottomGap)
        if (!osdWin.visible) {
            osdWin.show()
        }
        osdWin.applyOsdBlur()
        Qt.callLater(osdWin.applyOsdBlur)
        osdBlurSettle.restart()
    }

    Component.onCompleted: {
        Qt.callLater(osdWin.syncVisibility)
    }

    onIsActiveChanged: osdWin.syncVisibility()

    Item {
        anchors.fill: parent

        Rectangle {
            id: osdCard
            x: osdWin.pad
            y: osdWin.pad
            width: osdWin.cardW
            height: osdWin.cardH
            radius: osdWin.sp(18)
            color: osdWin.pillBgColor
            border.color: osdWin.pillBorderColor
            border.width: 1
            clip: true

            opacity: osdWin.visible && osdWin.isActive ? 1.0 : 0.0
            transform: Translate {
                y: (osdWin.visible && osdWin.isActive) ? 0 : 12
                Behavior on y {
                    enabled: osdWin.dock.liveAnimationProfile !== 3
                    NumberAnimation { duration: 165; easing.type: Easing.OutCubic }
                }
            }
            Behavior on opacity {
                enabled: osdWin.dock.liveAnimationProfile !== 3
                NumberAnimation { duration: 135; easing.type: Easing.OutCubic }
            }

            // Reflexo vítreo superior sutil
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 16
                radius: parent.radius
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: osdWin.isLightTheme ? Qt.rgba(1, 1, 1, 0.28) : Qt.rgba(1, 1, 1, 0.10) }
                    GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: osdWin.sp(14)
                anchors.rightMargin: osdWin.sp(14)
                spacing: osdWin.sp(11)

                Kirigami.Icon {
                    source: String(osdWin.stateData.icon || "audio-volume-high-symbolic")
                    implicitWidth: osdWin.sp(22)
                    implicitHeight: osdWin.sp(22)
                    isMask: true
                    color: osdWin.stateData.muted === true ? osdWin.dock.themeTextSecondary : osdWin.dock.accentFocus
                    Layout.alignment: Qt.AlignVCenter
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: osdWin.sp(5)
                    Layout.alignment: Qt.AlignVCenter

                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            Layout.fillWidth: true
                            text: String(osdWin.stateData.label || "")
                            color: osdWin.dock.themeTextPrimary
                            font.pixelSize: osdWin.sp(12)
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }

                        Text {
                            text: String(osdWin.stateData.valueText || "")
                            color: osdWin.dock.themeTextSecondary
                            font.pixelSize: osdWin.sp(11)
                            font.weight: Font.Bold
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: osdWin.sp(6)
                        radius: Math.round(implicitHeight / 2)
                        color: osdWin.trackColor

                        Rectangle {
                            readonly property real ratio: Math.max(0, Math.min(1, Number(osdWin.stateData.value || 0) / 100.0))
                            width: ratio > 0 ? Math.max(6, Math.round(parent.width * ratio)) : 0
                            height: parent.height
                            radius: parent.radius
                            color: osdWin.stateData.muted === true ? osdWin.dock.themeTextSecondary : osdWin.dock.accentFocus
                            Behavior on width { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                        }
                    }
                }
            }
        }
    }
}
