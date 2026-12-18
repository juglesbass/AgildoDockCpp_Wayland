import QtQuick
import QtQuick.Shapes
import "."

// Fundo estilo Hyprland com cantos invertidos côncavos acoplados à borda da tela.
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

    // Pontos normalizados ao longo das 4 bordas (mapeados abaixo para edge 0..3):
    // Borda inferior (edge 0) é a geometria canônica; top espelha Y; left gira; right espelha X.
    readonly property var pts: {
        const W = w
        const H = h
        const F = f
        const R = r
        const K1 = k1
        const K2 = k2

        if (edge === 1) {
            // Topo (espelho vertical da base)
            return {
                p0x: 0,           p0y: 0,
                p1x: F,           p1y: F,
                f1c1x: K1 * F,    f1c1y: 0,          f1c2x: F,            f1c2y: K2 * F,
                p2x: F,           p2y: H - R,
                p3x: F + R,       p3y: H,
                r1c1x: F,         r1c1y: H - K2 * R, r1c2x: F + K2 * R,   r1c2y: H,
                p4x: W - F - R,   p4y: H,
                p5x: W - F,       p5y: H - R,
                r2c1x: W - F - K2 * R, r2c1y: H,     r2c2x: W - F,        r2c2y: H - K2 * R,
                p6x: W - F,       p6y: F,
                p7x: W,           p7y: 0,
                f2c1x: W - F,     f2c1y: K2 * F,     f2c2x: W - K1 * F,   f2c2y: 0
            }
        }
        if (edge === 2) {
            // Esquerda
            return {
                p0x: 0,           p0y: 0,
                p1x: F,           p1y: F,
                f1c1x: 0,         f1c1y: K1 * F,     f1c2x: K2 * F,       f1c2y: F,
                p2x: W - R,       p2y: F,
                p3x: W,           p3y: F + R,
                r1c1x: W - K2 * R, r1c1y: F,         r1c2x: W,            r1c2y: F + K2 * R,
                p4x: W,           p4y: H - F - R,
                p5x: W - R,       p5y: H - F,
                r2c1x: W,         r2c1y: H - F - K2 * R, r2c2x: W - K2 * R, r2c2y: H - F,
                p6x: F,           p6y: H - F,
                p7x: 0,           p7y: H,
                f2c1x: K2 * F,    f2c1y: H - F,      f2c2x: 0,            f2c2y: H - K1 * F
            }
        }
        if (edge === 3) {
            // Direita (espelho horizontal da esquerda)
            return {
                p0x: W,           p0y: 0,
                p1x: W - F,       p1y: F,
                f1c1x: W,         f1c1y: K1 * F,     f1c2x: W - K2 * F,   f1c2y: F,
                p2x: R,           p2y: F,
                p3x: 0,           p3y: F + R,
                r1c1x: K2 * R,    r1c1y: F,          r1c2x: 0,            r1c2y: F + K2 * R,
                p4x: 0,           p4y: H - F - R,
                p5x: R,           p5y: H - F,
                r2c1x: 0,         r2c1y: H - F - K2 * R, r2c2x: K2 * R,   r2c2y: H - F,
                p6x: W - F,       p6y: H - F,
                p7x: W,           p7y: H,
                f2c1x: W - K2 * F, f2c1y: H - F,     f2c2x: W,            f2c2y: H - K1 * F
            }
        }
        // Padrão: Borda inferior (edge 0)
        return {
            p0x: 0,           p0y: H,
            p1x: F,           p1y: H - F,
            f1c1x: K1 * F,    f1c1y: H,              f1c2x: F,            f1c2y: H - K2 * F,
            p2x: F,           p2y: R,
            p3x: F + R,       p3y: 0,
            r1c1x: F,         r1c1y: K2 * R,         r1c2x: F + K2 * R,   r1c2y: 0,
            p4x: W - F - R,   p4y: 0,
            p5x: W - F,       p5y: R,
            r2c1x: W - F - K2 * R, r2c1y: 0,         r2c2x: W - F,        r2c2y: K2 * R,
            p6x: W - F,       p6y: H - F,
            p7x: W,           p7y: H,
            f2c1x: W - F,     f2c1y: H - K2 * F,     f2c2x: W - K1 * F,   f2c2y: H
        }
    }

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
    readonly property bool animateColors: notchRoot.visible && (!dockRoot || dockRoot.liveAnimationProfile !== 3)

    property color rimBaseColor: targetRimBaseColor
    property color stopAColor: targetStopAColor
    property color stopBColor: targetStopBColor
    property color stopCColor: targetStopCColor

    Behavior on rimBaseColor { enabled: notchRoot.animateColors; ColorAnimation { duration: 240; easing.type: Easing.OutCubic } }
    Behavior on stopAColor { enabled: notchRoot.animateColors; ColorAnimation { duration: 240; easing.type: Easing.OutCubic } }
    Behavior on stopBColor { enabled: notchRoot.animateColors; ColorAnimation { duration: 240; easing.type: Easing.OutCubic } }
    Behavior on stopCColor { enabled: notchRoot.animateColors; ColorAnimation { duration: 240; easing.type: Easing.OutCubic } }

    readonly property real strokeOx: edge === 2 ? -0.5 : (edge === 3 ? 0.5 : 0.0)
    readonly property real strokeOy: edge === 0 ? 0.5 : (edge === 1 ? -0.5 : 0.0)

    Shape {
        id: notchShape
        anchors.fill: parent
        visible: notchRoot.w > 16 && notchRoot.h > 10
        preferredRendererType: Shape.CurveRenderer
        antialiasing: true
        smooth: true

        // 1. Preenchimento sólido/gradiente exatamente dentro da silhueta curva (alfa >= 0.04 para blur contínuo)
        ShapePath {
            strokeColor: "transparent"
            strokeWidth: 0
            fillGradient: LinearGradient {
                x1: notchRoot.edge === 2 ? 0 : (notchRoot.edge === 3 ? notchRoot.w : 0)
                y1: notchRoot.edge === 1 ? notchRoot.h : 0
                x2: notchRoot.edge === 2 ? notchRoot.w : 0
                y2: notchRoot.edge === 1 ? 0 : (notchRoot.isVertical ? 0 : notchRoot.h)
                GradientStop { position: 0.0; color: notchRoot.stopAColor }
                GradientStop { position: 0.5; color: notchRoot.stopBColor }
                GradientStop { position: 1.0; color: notchRoot.stopCColor }
            }

            startX: notchRoot.pts.p0x; startY: notchRoot.pts.p0y
            PathCubic {
                x: notchRoot.pts.p1x; y: notchRoot.pts.p1y
                control1X: notchRoot.pts.f1c1x; control1Y: notchRoot.pts.f1c1y
                control2X: notchRoot.pts.f1c2x; control2Y: notchRoot.pts.f1c2y
            }
            PathLine { x: notchRoot.pts.p2x; y: notchRoot.pts.p2y }
            PathCubic {
                x: notchRoot.pts.p3x; y: notchRoot.pts.p3y
                control1X: notchRoot.pts.r1c1x; control1Y: notchRoot.pts.r1c1y
                control2X: notchRoot.pts.r1c2x; control2Y: notchRoot.pts.r1c2y
            }
            PathLine { x: notchRoot.pts.p4x; y: notchRoot.pts.p4y }
            PathCubic {
                x: notchRoot.pts.p5x; y: notchRoot.pts.p5y
                control1X: notchRoot.pts.r2c1x; control1Y: notchRoot.pts.r2c1y
                control2X: notchRoot.pts.r2c2x; control2Y: notchRoot.pts.r2c2y
            }
            PathLine { x: notchRoot.pts.p6x; y: notchRoot.pts.p6y }
            PathCubic {
                x: notchRoot.pts.p7x; y: notchRoot.pts.p7y
                control1X: notchRoot.pts.f2c1x; control1Y: notchRoot.pts.f2c1y
                control2X: notchRoot.pts.f2c2x; control2Y: notchRoot.pts.f2c2y
            }
            PathLine { x: notchRoot.pts.p0x; y: notchRoot.pts.p0y }
        }

        // 2. Contorno fino 0.5 px para dentro da borda exposta (evita corte pelo clip do retângulo pai)
        ShapePath {
            fillColor: "transparent"
            strokeColor: notchRoot.rimAlpha > 0.005
                ? Qt.rgba(notchRoot.rimBaseColor.r, notchRoot.rimBaseColor.g, notchRoot.rimBaseColor.b, notchRoot.rimAlpha)
                : "transparent"
            strokeWidth: 1.0
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin

            startX: notchRoot.pts.p0x; startY: notchRoot.pts.p0y
            PathCubic {
                x: notchRoot.pts.p1x; y: notchRoot.pts.p1y
                control1X: notchRoot.pts.f1c1x; control1Y: notchRoot.pts.f1c1y
                control2X: notchRoot.pts.f1c2x; control2Y: notchRoot.pts.f1c2y
            }
            PathLine { x: notchRoot.pts.p2x + notchRoot.strokeOx; y: notchRoot.pts.p2y + notchRoot.strokeOy }
            PathCubic {
                x: notchRoot.pts.p3x + notchRoot.strokeOx; y: notchRoot.pts.p3y + notchRoot.strokeOy
                control1X: notchRoot.pts.r1c1x + notchRoot.strokeOx; control1Y: notchRoot.pts.r1c1y + notchRoot.strokeOy
                control2X: notchRoot.pts.r1c2x + notchRoot.strokeOx; control2Y: notchRoot.pts.r1c2y + notchRoot.strokeOy
            }
            PathLine { x: notchRoot.pts.p4x + notchRoot.strokeOx; y: notchRoot.pts.p4y + notchRoot.strokeOy }
            PathCubic {
                x: notchRoot.pts.p5x + notchRoot.strokeOx; y: notchRoot.pts.p5y + notchRoot.strokeOy
                control1X: notchRoot.pts.r2c1x + notchRoot.strokeOx; control1Y: notchRoot.pts.r2c1y + notchRoot.strokeOy
                control2X: notchRoot.pts.r2c2x + notchRoot.strokeOx; control2Y: notchRoot.pts.r2c2y + notchRoot.strokeOy
            }
            PathLine { x: notchRoot.pts.p6x; y: notchRoot.pts.p6y }
            PathCubic {
                x: notchRoot.pts.p7x; y: notchRoot.pts.p7y
                control1X: notchRoot.pts.f2c1x; control1Y: notchRoot.pts.f2c1y
                control2X: notchRoot.pts.f2c2x; control2Y: notchRoot.pts.f2c2y
            }
        }
    }
}
