import QtQuick
import QtQuick.Shapes
import "."

// Fundo estilo Hyprland com cantos invertidos côncavos acoplados à borda da tela.
// Arquitetura em 3 peças (2 abas curvas de tamanho fixo + retângulo central esticável na GPU):
// as abas Shape.CurveRenderer são tesseladas 1 única vez e nunca retrianguladas durante a onda
// (0,00 ms de CPU por quadro enquanto a largura da doca varia a 60 fps).
Item {
    id: notchRoot

    required property var dockRoot
    property real flarePx: 16
    property real cornerRadius: 18

    readonly property int edge: dockRoot ? dockRoot.liveDockEdge : 0
    readonly property bool isVertical: edge === 2 || edge === 3
    readonly property real w: width
    readonly property real h: height

    // Fator exato de Bézier cúbica para 1/4 de círculo (G1-contínuo nas tangentes).
    readonly property real k1: 0.55228475
    readonly property real k2: 0.44771525

    readonly property real f: isVertical
        ? Math.max(4, Math.min(flarePx, w * 0.45, h * 0.22))
        : Math.max(4, Math.min(flarePx, h * 0.45, w * 0.22))
    readonly property real r: isVertical
        ? Math.max(4, Math.min(cornerRadius, Math.max(4, w - f), Math.max(4, (h - (2 * f)) * 0.45)))
        : Math.max(4, Math.min(cornerRadius, Math.max(4, h - f), Math.max(4, (w - (2 * f)) * 0.45)))

    // Largura/altura inteira fixa de cada aba curva (constante durante toda a animação da onda).
    readonly property int wingSpan: Math.max(8, Math.ceil(f + r))
    readonly property real centerSpan: Math.max(0, (isVertical ? h : w) - (2 * wingSpan))

    readonly property var mat: dockRoot ? DockTheme.presetMaterial(dockRoot.livePresetName) : ({})
    readonly property var wallPal: (dockRoot && dockRoot.hyprWallpaperColors) ? dockRoot.hyprWallpaperColors : null
    readonly property bool useWallpaperTint: Boolean(dockRoot && dockRoot.liveHyprWallpaperTint && wallPal)
    readonly property color targetRimBaseColor: useWallpaperTint
        ? wallPal.dockRim
        : ((mat && mat.borderTint && String(mat.borderTint).length > 0)
            ? Qt.color(mat.borderTint)
            : Qt.rgba(1, 1, 1, 1))
    readonly property real rimAlpha: dockRoot
        ? (useWallpaperTint
            ? Math.max(0.28, Math.min(0.46, dockRoot.liveBorderGlow * 2.1))
            : Math.max(0.0, Math.min(0.32, dockRoot.liveBorderGlow)))
        : 0.14
    readonly property real fillAlpha: dockRoot ? Math.max(0.04, dockRoot.liveBgOpacity) : 0.88
    readonly property color targetStopAColor: {
        const c = (useWallpaperTint && wallPal) ? wallPal.dockA : (dockRoot ? Qt.color(dockRoot.liveGradientColorA) : Qt.color("#12141A"))
        return Qt.rgba(c.r, c.g, c.b, fillAlpha)
    }
    readonly property color targetStopBColor: {
        const c = (useWallpaperTint && wallPal) ? wallPal.dockB : (dockRoot ? Qt.color(dockRoot.liveGradientColorB) : Qt.color("#0B0C10"))
        return Qt.rgba(c.r, c.g, c.b, fillAlpha)
    }
    readonly property color targetStopCColor: {
        const c = (useWallpaperTint && wallPal) ? wallPal.dockC : (dockRoot ? Qt.color(dockRoot.liveGradientColorC) : Qt.color("#060709"))
        return Qt.rgba(c.r, c.g, c.b, fillAlpha)
    }
    readonly property bool animateColors: notchRoot.visible
        && (!dockRoot || (dockRoot.liveAnimationProfile !== 3 && !dockRoot.dockSlideAnimating))

    property color rimBaseColor: targetRimBaseColor
    property color stopAColor: targetStopAColor
    property color stopBColor: targetStopBColor
    property color stopCColor: targetStopCColor

    readonly property color rimStrokeColor: rimAlpha > 0.005
        ? Qt.rgba(rimBaseColor.r, rimBaseColor.g, rimBaseColor.b, rimAlpha)
        : "transparent"

    Behavior on rimBaseColor { enabled: notchRoot.animateColors; ColorAnimation { duration: 240; easing.type: Easing.OutCubic } }
    Behavior on stopAColor { enabled: notchRoot.animateColors; ColorAnimation { duration: 240; easing.type: Easing.OutCubic } }
    Behavior on stopBColor { enabled: notchRoot.animateColors; ColorAnimation { duration: 240; easing.type: Easing.OutCubic } }
    Behavior on stopCColor { enabled: notchRoot.animateColors; ColorAnimation { duration: 240; easing.type: Easing.OutCubic } }

    // ── Modo Horizontal (borda inferior = 0, superior = 1) ──────────────────
    Loader {
        anchors.fill: parent
        active: !notchRoot.isVertical && notchRoot.w > 16 && notchRoot.h > 10

        sourceComponent: Item {
            id: hNotch
            readonly property bool isTop: notchRoot.edge === 1
            readonly property real barH: notchRoot.h
            readonly property real flare: notchRoot.f
            readonly property real rad: notchRoot.r
            readonly property real wingW: notchRoot.wingSpan
            readonly property real c1: notchRoot.k1
            readonly property real c2: notchRoot.k2
            readonly property real rimOy: isTop ? -0.5 : 0.5

            // Corpo central esticável 100% na GPU (sem antialiasing na junção interna para evitar fresta)
            Rectangle {
                x: hNotch.wingW
                y: 0
                width: notchRoot.centerSpan
                height: hNotch.barH
                visible: width > 0
                antialiasing: false
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: hNotch.isTop ? notchRoot.stopCColor : notchRoot.stopAColor }
                    GradientStop { position: 0.5; color: notchRoot.stopBColor }
                    GradientStop { position: 1.0; color: hNotch.isTop ? notchRoot.stopAColor : notchRoot.stopCColor }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    y: hNotch.isTop ? (parent.height - 1) : 0
                    height: 1
                    color: notchRoot.rimStrokeColor
                    visible: notchRoot.rimAlpha > 0.005
                }
            }

            // Aba curva esquerda (geometria 100% constante durante a onda)
            Shape {
                x: 0
                y: 0
                width: hNotch.wingW
                height: hNotch.barH
                preferredRendererType: Shape.CurveRenderer
                antialiasing: true
                smooth: true

                ShapePath {
                    strokeColor: "transparent"
                    strokeWidth: 0
                    fillGradient: LinearGradient {
                        x1: 0; y1: hNotch.isTop ? hNotch.barH : 0
                        x2: 0; y2: hNotch.isTop ? 0 : hNotch.barH
                        GradientStop { position: 0.0; color: notchRoot.stopAColor }
                        GradientStop { position: 0.5; color: notchRoot.stopBColor }
                        GradientStop { position: 1.0; color: notchRoot.stopCColor }
                    }

                    startX: 0; startY: hNotch.isTop ? 0 : hNotch.barH
                    PathCubic {
                        x: hNotch.flare; y: hNotch.isTop ? hNotch.flare : (hNotch.barH - hNotch.flare)
                        control1X: hNotch.c1 * hNotch.flare; control1Y: hNotch.isTop ? 0 : hNotch.barH
                        control2X: hNotch.flare;             control2Y: hNotch.isTop ? (hNotch.c2 * hNotch.flare) : (hNotch.barH - hNotch.c2 * hNotch.flare)
                    }
                    PathLine { x: hNotch.flare; y: hNotch.isTop ? (hNotch.barH - hNotch.rad) : hNotch.rad }
                    PathCubic {
                        x: hNotch.flare + hNotch.rad; y: hNotch.isTop ? hNotch.barH : 0
                        control1X: hNotch.flare;                        control1Y: hNotch.isTop ? (hNotch.barH - hNotch.c2 * hNotch.rad) : (hNotch.c2 * hNotch.rad)
                        control2X: hNotch.flare + hNotch.c2 * hNotch.rad; control2Y: hNotch.isTop ? hNotch.barH : 0
                    }
                    PathLine { x: hNotch.wingW; y: hNotch.isTop ? hNotch.barH : 0 }
                    PathLine { x: hNotch.wingW; y: hNotch.isTop ? 0 : hNotch.barH }
                    PathLine { x: 0;            y: hNotch.isTop ? 0 : hNotch.barH }
                }

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: notchRoot.rimStrokeColor
                    strokeWidth: 1.0
                    capStyle: ShapePath.FlatCap
                    joinStyle: ShapePath.RoundJoin

                    startX: 0; startY: hNotch.isTop ? 0 : hNotch.barH
                    PathCubic {
                        x: hNotch.flare; y: hNotch.isTop ? hNotch.flare : (hNotch.barH - hNotch.flare)
                        control1X: hNotch.c1 * hNotch.flare; control1Y: hNotch.isTop ? 0 : hNotch.barH
                        control2X: hNotch.flare;             control2Y: hNotch.isTop ? (hNotch.c2 * hNotch.flare) : (hNotch.barH - hNotch.c2 * hNotch.flare)
                    }
                    PathLine { x: hNotch.flare; y: (hNotch.isTop ? (hNotch.barH - hNotch.rad) : hNotch.rad) + hNotch.rimOy }
                    PathCubic {
                        x: hNotch.flare + hNotch.rad; y: (hNotch.isTop ? hNotch.barH : 0) + hNotch.rimOy
                        control1X: hNotch.flare;                          control1Y: (hNotch.isTop ? (hNotch.barH - hNotch.c2 * hNotch.rad) : (hNotch.c2 * hNotch.rad)) + hNotch.rimOy
                        control2X: hNotch.flare + hNotch.c2 * hNotch.rad; control2Y: (hNotch.isTop ? hNotch.barH : 0) + hNotch.rimOy
                    }
                    PathLine { x: hNotch.wingW; y: (hNotch.isTop ? hNotch.barH : 0) + hNotch.rimOy }
                }
            }

            // Aba curva direita (geometria 100% constante; apenas translada X na GPU durante a onda)
            Shape {
                x: notchRoot.w - hNotch.wingW
                y: 0
                width: hNotch.wingW
                height: hNotch.barH
                preferredRendererType: Shape.CurveRenderer
                antialiasing: true
                smooth: true

                ShapePath {
                    strokeColor: "transparent"
                    strokeWidth: 0
                    fillGradient: LinearGradient {
                        x1: 0; y1: hNotch.isTop ? hNotch.barH : 0
                        x2: 0; y2: hNotch.isTop ? 0 : hNotch.barH
                        GradientStop { position: 0.0; color: notchRoot.stopAColor }
                        GradientStop { position: 0.5; color: notchRoot.stopBColor }
                        GradientStop { position: 1.0; color: notchRoot.stopCColor }
                    }

                    startX: 0; startY: hNotch.isTop ? hNotch.barH : 0
                    PathLine { x: hNotch.wingW - hNotch.flare - hNotch.rad; y: hNotch.isTop ? hNotch.barH : 0 }
                    PathCubic {
                        x: hNotch.wingW - hNotch.flare; y: hNotch.isTop ? (hNotch.barH - hNotch.rad) : hNotch.rad
                        control1X: hNotch.wingW - hNotch.flare - hNotch.c2 * hNotch.rad; control1Y: hNotch.isTop ? hNotch.barH : 0
                        control2X: hNotch.wingW - hNotch.flare;                          control2Y: hNotch.isTop ? (hNotch.barH - hNotch.c2 * hNotch.rad) : (hNotch.c2 * hNotch.rad)
                    }
                    PathLine { x: hNotch.wingW - hNotch.flare; y: hNotch.isTop ? hNotch.flare : (hNotch.barH - hNotch.flare) }
                    PathCubic {
                        x: hNotch.wingW; y: hNotch.isTop ? 0 : hNotch.barH
                        control1X: hNotch.wingW - hNotch.flare;              control1Y: hNotch.isTop ? (hNotch.c2 * hNotch.flare) : (hNotch.barH - hNotch.c2 * hNotch.flare)
                        control2X: hNotch.wingW - hNotch.c1 * hNotch.flare;  control2Y: hNotch.isTop ? 0 : hNotch.barH
                    }
                    PathLine { x: 0; y: hNotch.isTop ? 0 : hNotch.barH }
                    PathLine { x: 0; y: hNotch.isTop ? hNotch.barH : 0 }
                }

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: notchRoot.rimStrokeColor
                    strokeWidth: 1.0
                    capStyle: ShapePath.FlatCap
                    joinStyle: ShapePath.RoundJoin

                    startX: 0; startY: (hNotch.isTop ? hNotch.barH : 0) + hNotch.rimOy
                    PathLine { x: hNotch.wingW - hNotch.flare - hNotch.rad; y: (hNotch.isTop ? hNotch.barH : 0) + hNotch.rimOy }
                    PathCubic {
                        x: hNotch.wingW - hNotch.flare; y: (hNotch.isTop ? (hNotch.barH - hNotch.rad) : hNotch.rad) + hNotch.rimOy
                        control1X: hNotch.wingW - hNotch.flare - hNotch.c2 * hNotch.rad; control1Y: (hNotch.isTop ? hNotch.barH : 0) + hNotch.rimOy
                        control2X: hNotch.wingW - hNotch.flare;                          control2Y: (hNotch.isTop ? (hNotch.barH - hNotch.c2 * hNotch.rad) : (hNotch.c2 * hNotch.rad)) + hNotch.rimOy
                    }
                    PathLine { x: hNotch.wingW - hNotch.flare; y: hNotch.isTop ? hNotch.flare : (hNotch.barH - hNotch.flare) }
                    PathCubic {
                        x: hNotch.wingW; y: hNotch.isTop ? 0 : hNotch.barH
                        control1X: hNotch.wingW - hNotch.flare;             control1Y: hNotch.isTop ? (hNotch.c2 * hNotch.flare) : (hNotch.barH - hNotch.c2 * hNotch.flare)
                        control2X: hNotch.wingW - hNotch.c1 * hNotch.flare; control2Y: hNotch.isTop ? 0 : hNotch.barH
                    }
                }
            }
        }
    }

    // ── Modo Vertical (borda esquerda = 2, direita = 3) ─────────────────────
    Loader {
        anchors.fill: parent
        active: notchRoot.isVertical && notchRoot.w > 10 && notchRoot.h > 16

        sourceComponent: Item {
            id: vNotch
            readonly property bool isRight: notchRoot.edge === 3
            readonly property real barW: notchRoot.w
            readonly property real flare: notchRoot.f
            readonly property real rad: notchRoot.r
            readonly property real wingH: notchRoot.wingSpan
            readonly property real c1: notchRoot.k1
            readonly property real c2: notchRoot.k2
            readonly property real rimOx: isRight ? 0.5 : -0.5

            Rectangle {
                x: 0
                y: vNotch.wingH
                width: vNotch.barW
                height: notchRoot.centerSpan
                visible: height > 0
                antialiasing: false
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: vNotch.isRight ? notchRoot.stopCColor : notchRoot.stopAColor }
                    GradientStop { position: 0.5; color: notchRoot.stopBColor }
                    GradientStop { position: 1.0; color: vNotch.isRight ? notchRoot.stopAColor : notchRoot.stopCColor }
                }

                Rectangle {
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    x: vNotch.isRight ? 0 : (parent.width - 1)
                    width: 1
                    color: notchRoot.rimStrokeColor
                    visible: notchRoot.rimAlpha > 0.005
                }
            }

            // Aba curva superior (geometria 100% constante durante a onda)
            Shape {
                x: 0
                y: 0
                width: vNotch.barW
                height: vNotch.wingH
                preferredRendererType: Shape.CurveRenderer
                antialiasing: true
                smooth: true

                ShapePath {
                    strokeColor: "transparent"
                    strokeWidth: 0
                    fillGradient: LinearGradient {
                        x1: vNotch.isRight ? vNotch.barW : 0; y1: 0
                        x2: vNotch.isRight ? 0 : vNotch.barW; y2: 0
                        GradientStop { position: 0.0; color: notchRoot.stopAColor }
                        GradientStop { position: 0.5; color: notchRoot.stopBColor }
                        GradientStop { position: 1.0; color: notchRoot.stopCColor }
                    }

                    startX: vNotch.isRight ? vNotch.barW : 0; startY: 0
                    PathCubic {
                        x: vNotch.isRight ? (vNotch.barW - vNotch.flare) : vNotch.flare; y: vNotch.flare
                        control1X: vNotch.isRight ? vNotch.barW : 0;                                    control1Y: vNotch.c1 * vNotch.flare
                        control2X: vNotch.isRight ? (vNotch.barW - vNotch.c2 * vNotch.flare) : (vNotch.c2 * vNotch.flare); control2Y: vNotch.flare
                    }
                    PathLine { x: vNotch.isRight ? vNotch.rad : (vNotch.barW - vNotch.rad); y: vNotch.flare }
                    PathCubic {
                        x: vNotch.isRight ? 0 : vNotch.barW; y: vNotch.flare + vNotch.rad
                        control1X: vNotch.isRight ? (vNotch.c2 * vNotch.rad) : (vNotch.barW - vNotch.c2 * vNotch.rad); control1Y: vNotch.flare
                        control2X: vNotch.isRight ? 0 : vNotch.barW;                                                    control2Y: vNotch.flare + vNotch.c2 * vNotch.rad
                    }
                    PathLine { x: vNotch.isRight ? 0 : vNotch.barW; y: vNotch.wingH }
                    PathLine { x: vNotch.isRight ? vNotch.barW : 0; y: vNotch.wingH }
                    PathLine { x: vNotch.isRight ? vNotch.barW : 0; y: 0 }
                }

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: notchRoot.rimStrokeColor
                    strokeWidth: 1.0
                    capStyle: ShapePath.FlatCap
                    joinStyle: ShapePath.RoundJoin

                    startX: vNotch.isRight ? vNotch.barW : 0; startY: 0
                    PathCubic {
                        x: vNotch.isRight ? (vNotch.barW - vNotch.flare) : vNotch.flare; y: vNotch.flare
                        control1X: vNotch.isRight ? vNotch.barW : 0;                                                        control1Y: vNotch.c1 * vNotch.flare
                        control2X: vNotch.isRight ? (vNotch.barW - vNotch.c2 * vNotch.flare) : (vNotch.c2 * vNotch.flare); control2Y: vNotch.flare
                    }
                    PathLine { x: (vNotch.isRight ? vNotch.rad : (vNotch.barW - vNotch.rad)) + vNotch.rimOx; y: vNotch.flare }
                    PathCubic {
                        x: (vNotch.isRight ? 0 : vNotch.barW) + vNotch.rimOx; y: vNotch.flare + vNotch.rad
                        control1X: (vNotch.isRight ? (vNotch.c2 * vNotch.rad) : (vNotch.barW - vNotch.c2 * vNotch.rad)) + vNotch.rimOx; control1Y: vNotch.flare
                        control2X: (vNotch.isRight ? 0 : vNotch.barW) + vNotch.rimOx;                                                    control2Y: vNotch.flare + vNotch.c2 * vNotch.rad
                    }
                    PathLine { x: (vNotch.isRight ? 0 : vNotch.barW) + vNotch.rimOx; y: vNotch.wingH }
                }
            }

            // Aba curva inferior (geometria 100% constante; apenas translada Y na GPU durante a onda)
            Shape {
                x: 0
                y: notchRoot.h - vNotch.wingH
                width: vNotch.barW
                height: vNotch.wingH
                preferredRendererType: Shape.CurveRenderer
                antialiasing: true
                smooth: true

                ShapePath {
                    strokeColor: "transparent"
                    strokeWidth: 0
                    fillGradient: LinearGradient {
                        x1: vNotch.isRight ? vNotch.barW : 0; y1: 0
                        x2: vNotch.isRight ? 0 : vNotch.barW; y2: 0
                        GradientStop { position: 0.0; color: notchRoot.stopAColor }
                        GradientStop { position: 0.5; color: notchRoot.stopBColor }
                        GradientStop { position: 1.0; color: notchRoot.stopCColor }
                    }

                    startX: vNotch.isRight ? 0 : vNotch.barW; startY: 0
                    PathLine { x: vNotch.isRight ? 0 : vNotch.barW; y: vNotch.wingH - vNotch.flare - vNotch.rad }
                    PathCubic {
                        x: vNotch.isRight ? vNotch.rad : (vNotch.barW - vNotch.rad); y: vNotch.wingH - vNotch.flare
                        control1X: vNotch.isRight ? 0 : vNotch.barW;                                                    control1Y: vNotch.wingH - vNotch.flare - vNotch.c2 * vNotch.rad
                        control2X: vNotch.isRight ? (vNotch.c2 * vNotch.rad) : (vNotch.barW - vNotch.c2 * vNotch.rad); control2Y: vNotch.wingH - vNotch.flare
                    }
                    PathLine { x: vNotch.isRight ? (vNotch.barW - vNotch.flare) : vNotch.flare; y: vNotch.wingH - vNotch.flare }
                    PathCubic {
                        x: vNotch.isRight ? vNotch.barW : 0; y: vNotch.wingH
                        control1X: vNotch.isRight ? (vNotch.barW - vNotch.c2 * vNotch.flare) : (vNotch.c2 * vNotch.flare); control1Y: vNotch.wingH - vNotch.flare
                        control2X: vNotch.isRight ? vNotch.barW : 0;                                                        control2Y: vNotch.wingH - vNotch.c1 * vNotch.flare
                    }
                    PathLine { x: vNotch.isRight ? vNotch.barW : 0; y: 0 }
                    PathLine { x: vNotch.isRight ? 0 : vNotch.barW; y: 0 }
                }

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: notchRoot.rimStrokeColor
                    strokeWidth: 1.0
                    capStyle: ShapePath.FlatCap
                    joinStyle: ShapePath.RoundJoin

                    startX: (vNotch.isRight ? 0 : vNotch.barW) + vNotch.rimOx; startY: 0
                    PathLine { x: (vNotch.isRight ? 0 : vNotch.barW) + vNotch.rimOx; y: vNotch.wingH - vNotch.flare - vNotch.rad }
                    PathCubic {
                        x: (vNotch.isRight ? vNotch.rad : (vNotch.barW - vNotch.rad)) + vNotch.rimOx; y: vNotch.wingH - vNotch.flare
                        control1X: (vNotch.isRight ? 0 : vNotch.barW) + vNotch.rimOx;                                                    control1Y: vNotch.wingH - vNotch.flare - vNotch.c2 * vNotch.rad
                        control2X: (vNotch.isRight ? (vNotch.c2 * vNotch.rad) : (vNotch.barW - vNotch.c2 * vNotch.rad)) + vNotch.rimOx; control2Y: vNotch.wingH - vNotch.flare
                    }
                    PathLine { x: vNotch.isRight ? (vNotch.barW - vNotch.flare) : vNotch.flare; y: vNotch.wingH - vNotch.flare }
                    PathCubic {
                        x: vNotch.isRight ? vNotch.barW : 0; y: vNotch.wingH
                        control1X: vNotch.isRight ? (vNotch.barW - vNotch.c2 * vNotch.flare) : (vNotch.c2 * vNotch.flare); control1Y: vNotch.wingH - vNotch.flare
                        control2X: vNotch.isRight ? vNotch.barW : 0;                                                        control2Y: vNotch.wingH - vNotch.c1 * vNotch.flare
                    }
                }
            }
        }
    }
}
