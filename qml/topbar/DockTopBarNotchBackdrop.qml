import QtQuick
import QtQuick.Shapes

// Fundo esculpido estilo Hyprland (Notch): filete superior contínuo unindo
// aba esquerda, notch central e aba direita com curvas côncavas/convexas G1-contínuas.
Item {
    id: notchBar

    property real leftContentWidth: 200
    property real rightContentWidth: 240
    property real centerContentWidth: 0
    property bool hasCenterContent: false
    property color bgTop: "#0B0D12"
    property color bgBottom: "#040507"
    property real surfaceOpacity: 0.92
    property color rimColor: Qt.rgba(1, 1, 1, 0.11)
    property bool isLightSurface: false
    property bool animateWidths: true

    readonly property real w: width
    readonly property real h: height
    readonly property real topRailH: Math.max(2, Math.min(4, Math.round(h * 0.11)))
    readonly property real availH: Math.max(8, h - topRailH)
    readonly property real r: Math.max(6, Math.min(13, Math.floor(availH * 0.48)))

    // Fator exato de Bézier cúbica para 1/4 de círculo (G1-contínuo nas tangentes).
    readonly property real k1: 0.55228475
    readonly property real k2: 0.44771525

    readonly property real rawLeftEnd: Math.min(w * 0.46, Math.max(r * 2 + 12, Math.round(leftContentWidth)))
    readonly property real rawRightStart: Math.max(w * 0.54, Math.min(w - (r * 2 + 12), Math.round(w - rightContentWidth)))
    readonly property real rawCenterHalf: hasCenterContent
        ? Math.min(w * 0.30, Math.max(r + 16, Math.round(centerContentWidth * 0.5)))
        : 0

    property real leftEnd: rawLeftEnd
    property real rightStart: rawRightStart
    property real centerHalf: rawCenterHalf

    Behavior on leftEnd {
        enabled: notchBar.animateWidths && notchBar.visible
        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
    }
    Behavior on rightStart {
        enabled: notchBar.animateWidths && notchBar.visible
        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
    }
    Behavior on centerHalf {
        enabled: notchBar.animateWidths && notchBar.visible
        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
    }

    readonly property real centerStart: (w * 0.5) - centerHalf
    readonly property real centerEnd: (w * 0.5) + centerHalf

    readonly property bool showCenterNotch: hasCenterContent
        && centerContentWidth > 8
        && (centerStart - r >= leftEnd + r + 8)
        && (rightStart - r >= centerEnd + r + 8)
    readonly property bool showTwoWings: !showCenterNotch && (rightStart - r >= leftEnd + r + 8)

    readonly property real fillAlpha: Math.max(0.04, Math.min(0.98, surfaceOpacity))
    readonly property color targetFillTopCol: Qt.rgba(bgTop.r, bgTop.g, bgTop.b, fillAlpha)
    readonly property color targetFillBotCol: Qt.rgba(bgBottom.r, bgBottom.g, bgBottom.b, Math.min(0.98, fillAlpha + 0.03))
    property color fillTopCol: targetFillTopCol
    property color fillBotCol: targetFillBotCol

    Behavior on fillTopCol {
        enabled: notchBar.animateWidths && notchBar.visible
        ColorAnimation { duration: 240; easing.type: Easing.OutCubic }
    }
    Behavior on fillBotCol {
        enabled: notchBar.animateWidths && notchBar.visible
        ColorAnimation { duration: 240; easing.type: Easing.OutCubic }
    }
    Behavior on rimColor {
        enabled: notchBar.animateWidths && notchBar.visible
        ColorAnimation { duration: 240; easing.type: Easing.OutCubic }
    }

    // Modo completo: Aba Esquerda + Notch Central + Aba Direita conectados pelo filete superior
    Shape {
        id: threeNotchShape
        anchors.fill: parent
        visible: notchBar.showCenterNotch && notchBar.w > 40 && notchBar.h > 12
        preferredRendererType: Shape.CurveRenderer
        antialiasing: true
        smooth: true

        // 1. Preenchimento interno da silhueta esculpida
        ShapePath {
            strokeColor: "transparent"
            strokeWidth: 0
            fillGradient: LinearGradient {
                x1: 0; y1: 0
                x2: 0; y2: notchBar.h
                GradientStop { position: 0.0; color: notchBar.fillTopCol }
                GradientStop { position: 1.0; color: notchBar.fillBotCol }
            }

            startX: 0; startY: 0
            PathLine { x: 0; y: notchBar.h }
            // Aba esquerda -> canto convexo inferior direito -> flare côncavo para o filete
            PathLine { x: notchBar.leftEnd - notchBar.r; y: notchBar.h }
            PathCubic {
                x: notchBar.leftEnd; y: notchBar.h - notchBar.r
                control1X: notchBar.leftEnd - (notchBar.k2 * notchBar.r); control1Y: notchBar.h
                control2X: notchBar.leftEnd; control2Y: notchBar.h - (notchBar.k2 * notchBar.r)
            }
            PathLine { x: notchBar.leftEnd; y: notchBar.topRailH + notchBar.r }
            PathCubic {
                x: notchBar.leftEnd + notchBar.r; y: notchBar.topRailH
                control1X: notchBar.leftEnd; control1Y: notchBar.topRailH + (notchBar.k2 * notchBar.r)
                control2X: notchBar.leftEnd + (notchBar.k2 * notchBar.r); control2Y: notchBar.topRailH
            }
            // Filete esquerdo -> notch central (côncavo -> convexo -> base -> convexo -> côncavo)
            PathLine { x: notchBar.centerStart - notchBar.r; y: notchBar.topRailH }
            PathCubic {
                x: notchBar.centerStart; y: notchBar.topRailH + notchBar.r
                control1X: notchBar.centerStart - (notchBar.k2 * notchBar.r); control1Y: notchBar.topRailH
                control2X: notchBar.centerStart; control2Y: notchBar.topRailH + (notchBar.k2 * notchBar.r)
            }
            PathLine { x: notchBar.centerStart; y: notchBar.h - notchBar.r }
            PathCubic {
                x: notchBar.centerStart + notchBar.r; y: notchBar.h
                control1X: notchBar.centerStart; control1Y: notchBar.h - (notchBar.k2 * notchBar.r)
                control2X: notchBar.centerStart + (notchBar.k2 * notchBar.r); control2Y: notchBar.h
            }
            PathLine { x: notchBar.centerEnd - notchBar.r; y: notchBar.h }
            PathCubic {
                x: notchBar.centerEnd; y: notchBar.h - notchBar.r
                control1X: notchBar.centerEnd - (notchBar.k2 * notchBar.r); control1Y: notchBar.h
                control2X: notchBar.centerEnd; control2Y: notchBar.h - (notchBar.k2 * notchBar.r)
            }
            PathLine { x: notchBar.centerEnd; y: notchBar.topRailH + notchBar.r }
            PathCubic {
                x: notchBar.centerEnd + notchBar.r; y: notchBar.topRailH
                control1X: notchBar.centerEnd; control1Y: notchBar.topRailH + (notchBar.k2 * notchBar.r)
                control2X: notchBar.centerEnd + (notchBar.k2 * notchBar.r); control2Y: notchBar.topRailH
            }
            // Filete direito -> aba direita (côncavo -> convexo -> borda direita)
            PathLine { x: notchBar.rightStart - notchBar.r; y: notchBar.topRailH }
            PathCubic {
                x: notchBar.rightStart; y: notchBar.topRailH + notchBar.r
                control1X: notchBar.rightStart - (notchBar.k2 * notchBar.r); control1Y: notchBar.topRailH
                control2X: notchBar.rightStart; control2Y: notchBar.topRailH + (notchBar.k2 * notchBar.r)
            }
            PathLine { x: notchBar.rightStart; y: notchBar.h - notchBar.r }
            PathCubic {
                x: notchBar.rightStart + notchBar.r; y: notchBar.h
                control1X: notchBar.rightStart; control1Y: notchBar.h - (notchBar.k2 * notchBar.r)
                control2X: notchBar.rightStart + (notchBar.k2 * notchBar.r); control2Y: notchBar.h
            }
            PathLine { x: notchBar.w; y: notchBar.h }
            PathLine { x: notchBar.w; y: 0 }
            PathLine { x: 0; y: 0 }
        }

        // 2. Contorno fino apenas na aresta inferior esculpida (aberto no topo e laterais)
        ShapePath {
            fillColor: "transparent"
            strokeColor: notchBar.rimColor
            strokeWidth: 1.0
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin

            startX: 0; startY: notchBar.h - 0.5
            PathLine { x: notchBar.leftEnd - notchBar.r; y: notchBar.h - 0.5 }
            PathCubic {
                x: notchBar.leftEnd - 0.5; y: notchBar.h - notchBar.r
                control1X: notchBar.leftEnd - (notchBar.k2 * notchBar.r); control1Y: notchBar.h - 0.5
                control2X: notchBar.leftEnd - 0.5; control2Y: notchBar.h - (notchBar.k2 * notchBar.r)
            }
            PathLine { x: notchBar.leftEnd - 0.5; y: notchBar.topRailH - 0.5 + notchBar.r }
            PathCubic {
                x: notchBar.leftEnd + notchBar.r; y: notchBar.topRailH - 0.5
                control1X: notchBar.leftEnd - 0.5; control1Y: notchBar.topRailH - 0.5 + (notchBar.k2 * notchBar.r)
                control2X: notchBar.leftEnd + (notchBar.k2 * notchBar.r); control2Y: notchBar.topRailH - 0.5
            }
            PathLine { x: notchBar.centerStart - notchBar.r; y: notchBar.topRailH - 0.5 }
            PathCubic {
                x: notchBar.centerStart + 0.5; y: notchBar.topRailH - 0.5 + notchBar.r
                control1X: notchBar.centerStart - (notchBar.k2 * notchBar.r); control1Y: notchBar.topRailH - 0.5
                control2X: notchBar.centerStart + 0.5; control2Y: notchBar.topRailH - 0.5 + (notchBar.k2 * notchBar.r)
            }
            PathLine { x: notchBar.centerStart + 0.5; y: notchBar.h - notchBar.r }
            PathCubic {
                x: notchBar.centerStart + notchBar.r; y: notchBar.h - 0.5
                control1X: notchBar.centerStart + 0.5; control1Y: notchBar.h - (notchBar.k2 * notchBar.r)
                control2X: notchBar.centerStart + (notchBar.k2 * notchBar.r); control2Y: notchBar.h - 0.5
            }
            PathLine { x: notchBar.centerEnd - notchBar.r; y: notchBar.h - 0.5 }
            PathCubic {
                x: notchBar.centerEnd - 0.5; y: notchBar.h - notchBar.r
                control1X: notchBar.centerEnd - (notchBar.k2 * notchBar.r); control1Y: notchBar.h - 0.5
                control2X: notchBar.centerEnd - 0.5; control2Y: notchBar.h - (notchBar.k2 * notchBar.r)
            }
            PathLine { x: notchBar.centerEnd - 0.5; y: notchBar.topRailH - 0.5 + notchBar.r }
            PathCubic {
                x: notchBar.centerEnd + notchBar.r; y: notchBar.topRailH - 0.5
                control1X: notchBar.centerEnd - 0.5; control1Y: notchBar.topRailH - 0.5 + (notchBar.k2 * notchBar.r)
                control2X: notchBar.centerEnd + (notchBar.k2 * notchBar.r); control2Y: notchBar.topRailH - 0.5
            }
            PathLine { x: notchBar.rightStart - notchBar.r; y: notchBar.topRailH - 0.5 }
            PathCubic {
                x: notchBar.rightStart + 0.5; y: notchBar.topRailH - 0.5 + notchBar.r
                control1X: notchBar.rightStart - (notchBar.k2 * notchBar.r); control1Y: notchBar.topRailH - 0.5
                control2X: notchBar.rightStart + 0.5; control2Y: notchBar.topRailH - 0.5 + (notchBar.k2 * notchBar.r)
            }
            PathLine { x: notchBar.rightStart + 0.5; y: notchBar.h - notchBar.r }
            PathCubic {
                x: notchBar.rightStart + notchBar.r; y: notchBar.h - 0.5
                control1X: notchBar.rightStart + 0.5; control1Y: notchBar.h - (notchBar.k2 * notchBar.r)
                control2X: notchBar.rightStart + (notchBar.k2 * notchBar.r); control2Y: notchBar.h - 0.5
            }
            PathLine { x: notchBar.w; y: notchBar.h - 0.5 }
        }
    }

    // Modo duas abas (quando não há conteúdo central ou espaço para o notch central)
    Shape {
        id: twoWingShape
        anchors.fill: parent
        visible: notchBar.showTwoWings && notchBar.w > 40 && notchBar.h > 12
        preferredRendererType: Shape.CurveRenderer
        antialiasing: true
        smooth: true

        ShapePath {
            strokeColor: "transparent"
            strokeWidth: 0
            fillGradient: LinearGradient {
                x1: 0; y1: 0
                x2: 0; y2: notchBar.h
                GradientStop { position: 0.0; color: notchBar.fillTopCol }
                GradientStop { position: 1.0; color: notchBar.fillBotCol }
            }

            startX: 0; startY: 0
            PathLine { x: 0; y: notchBar.h }
            PathLine { x: notchBar.leftEnd - notchBar.r; y: notchBar.h }
            PathCubic {
                x: notchBar.leftEnd; y: notchBar.h - notchBar.r
                control1X: notchBar.leftEnd - (notchBar.k2 * notchBar.r); control1Y: notchBar.h
                control2X: notchBar.leftEnd; control2Y: notchBar.h - (notchBar.k2 * notchBar.r)
            }
            PathLine { x: notchBar.leftEnd; y: notchBar.topRailH + notchBar.r }
            PathCubic {
                x: notchBar.leftEnd + notchBar.r; y: notchBar.topRailH
                control1X: notchBar.leftEnd; control1Y: notchBar.topRailH + (notchBar.k2 * notchBar.r)
                control2X: notchBar.leftEnd + (notchBar.k2 * notchBar.r); control2Y: notchBar.topRailH
            }
            PathLine { x: notchBar.rightStart - notchBar.r; y: notchBar.topRailH }
            PathCubic {
                x: notchBar.rightStart; y: notchBar.topRailH + notchBar.r
                control1X: notchBar.rightStart - (notchBar.k2 * notchBar.r); control1Y: notchBar.topRailH
                control2X: notchBar.rightStart; control2Y: notchBar.topRailH + (notchBar.k2 * notchBar.r)
            }
            PathLine { x: notchBar.rightStart; y: notchBar.h - notchBar.r }
            PathCubic {
                x: notchBar.rightStart + notchBar.r; y: notchBar.h
                control1X: notchBar.rightStart; control1Y: notchBar.h - (notchBar.k2 * notchBar.r)
                control2X: notchBar.rightStart + (notchBar.k2 * notchBar.r); control2Y: notchBar.h
            }
            PathLine { x: notchBar.w; y: notchBar.h }
            PathLine { x: notchBar.w; y: 0 }
            PathLine { x: 0; y: 0 }
        }

        ShapePath {
            fillColor: "transparent"
            strokeColor: notchBar.rimColor
            strokeWidth: 1.0
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin

            startX: 0; startY: notchBar.h - 0.5
            PathLine { x: notchBar.leftEnd - notchBar.r; y: notchBar.h - 0.5 }
            PathCubic {
                x: notchBar.leftEnd - 0.5; y: notchBar.h - notchBar.r
                control1X: notchBar.leftEnd - (notchBar.k2 * notchBar.r); control1Y: notchBar.h - 0.5
                control2X: notchBar.leftEnd - 0.5; control2Y: notchBar.h - (notchBar.k2 * notchBar.r)
            }
            PathLine { x: notchBar.leftEnd - 0.5; y: notchBar.topRailH - 0.5 + notchBar.r }
            PathCubic {
                x: notchBar.leftEnd + notchBar.r; y: notchBar.topRailH - 0.5
                control1X: notchBar.leftEnd - 0.5; control1Y: notchBar.topRailH - 0.5 + (notchBar.k2 * notchBar.r)
                control2X: notchBar.leftEnd + (notchBar.k2 * notchBar.r); control2Y: notchBar.topRailH - 0.5
            }
            PathLine { x: notchBar.rightStart - notchBar.r; y: notchBar.topRailH - 0.5 }
            PathCubic {
                x: notchBar.rightStart + 0.5; y: notchBar.topRailH - 0.5 + notchBar.r
                control1X: notchBar.rightStart - (notchBar.k2 * notchBar.r); control1Y: notchBar.topRailH - 0.5
                control2X: notchBar.rightStart + 0.5; control2Y: notchBar.topRailH - 0.5 + (notchBar.k2 * notchBar.r)
            }
            PathLine { x: notchBar.rightStart + 0.5; y: notchBar.h - notchBar.r }
            PathCubic {
                x: notchBar.rightStart + notchBar.r; y: notchBar.h - 0.5
                control1X: notchBar.rightStart + 0.5; control1Y: notchBar.h - (notchBar.k2 * notchBar.r)
                control2X: notchBar.rightStart + (notchBar.k2 * notchBar.r); control2Y: notchBar.h - 0.5
            }
            PathLine { x: notchBar.w; y: notchBar.h - 0.5 }
        }
    }

    // Fallback seguro quando a largura da tela é estreita demais para recortes
    Rectangle {
        anchors.fill: parent
        visible: !notchBar.showCenterNotch && !notchBar.showTwoWings && notchBar.w > 10 && notchBar.h > 6
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: notchBar.fillTopCol }
            GradientStop { position: 1.0; color: notchBar.fillBotCol }
        }
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: notchBar.rimColor
        }
    }
}
