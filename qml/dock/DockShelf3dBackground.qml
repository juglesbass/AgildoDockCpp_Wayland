import QtQuick
import QtQuick.Shapes

/**
 * Fundo em perspectiva 3D estilo prateleira de vidro fosco / alumínio escovado
 * do OS X Lion / Mountain Lion (para Dock horizontal) e painel chanfrado sutil
 * (para Dock vertical).
 *
 * Não declara propriedade com id externo para evitar sombreamento em Loader.
 */
Item {
    id: shelfRoot

    required property var dockRoot
    property real slantPx: 18

    readonly property bool isVertical: Boolean(dockRoot && dockRoot.dockLayoutVertical)
    readonly property bool isTopEdge: Boolean(dockRoot && dockRoot.liveDockEdge === 1)

    readonly property color colA: dockRoot ? Qt.color(dockRoot.liveGradientColorA) : "#E6F1FC"
    readonly property color colB: dockRoot ? Qt.color(dockRoot.liveGradientColorB) : "#D8E8F8"
    readonly property color colC: dockRoot ? Qt.color(dockRoot.liveGradientColorC) : "#F2F8FF"

    // Detecta temas claros/prateados pela luminância real do gradiente (mesmo com followSystemTheme ativo)
    readonly property real colBLuminance: 0.299 * colB.r + 0.587 * colB.g + 0.114 * colB.b
    readonly property bool isBrightGlass: colBLuminance > 0.52

    readonly property real baseAlpha: dockRoot
        ? Math.max(0.28, Math.min(0.96, dockRoot.liveBgOpacity))
        : 0.72
    readonly property real rimGlow: dockRoot
        ? Math.max(0.15, Math.min(0.95, dockRoot.liveBorderGlow))
        : 0.60

    readonly property real lipH: Math.max(6, Math.min(11, Math.round(height * 0.24)))
    readonly property real s: isVertical ? 0 : Math.max(0, Math.min(slantPx, (width * 0.5) - 6))
    readonly property real deckH: Math.max(4, height - lipH)

    // Cores do plano superior/interno em perspectiva
    readonly property color deckTopTint: isBrightGlass
        ? Qt.tint(colA, Qt.rgba(1, 1, 1, 0.42))
        : Qt.tint(colA, Qt.rgba(0.85, 0.92, 1, 0.16))
    readonly property color deckMidTint: isBrightGlass
        ? Qt.tint(colB, Qt.rgba(1, 1, 1, 0.30))
        : Qt.tint(colB, Qt.rgba(0.80, 0.88, 1, 0.10))
    readonly property color deckFrontTint: isBrightGlass
        ? Qt.tint(colC, Qt.rgba(1, 1, 1, 0.55))
        : Qt.tint(colC, Qt.rgba(0.90, 0.95, 1, 0.22))

    readonly property color deckTopColor: Qt.rgba(
        deckTopTint.r, deckTopTint.g, deckTopTint.b,
        Math.min(0.96, baseAlpha * (isBrightGlass ? 0.80 : 0.78))
    )
    readonly property color deckMidColor: Qt.rgba(
        deckMidTint.r, deckMidTint.g, deckMidTint.b,
        Math.min(0.96, baseAlpha * (isBrightGlass ? 0.90 : 0.86))
    )
    readonly property color deckFrontColor: Qt.rgba(
        deckFrontTint.r, deckFrontTint.g, deckFrontTint.b,
        Math.min(0.98, baseAlpha * (isBrightGlass ? 1.08 : 0.96))
    )

    // Borda frontal 3D chanfrada (alumínio escovado claro / titânio escuro)
    readonly property color lipTopColor: isBrightGlass
        ? Qt.rgba(0.78, 0.83, 0.88, Math.min(0.98, 0.78 + baseAlpha * 0.20))
        : Qt.rgba(0.24, 0.28, 0.34, Math.min(0.98, 0.76 + baseAlpha * 0.20))
    readonly property color lipBottomColor: isBrightGlass
        ? Qt.rgba(0.51, 0.56, 0.63, Math.min(0.98, 0.82 + baseAlpha * 0.16))
        : Qt.rgba(0.08, 0.10, 0.13, Math.min(0.98, 0.84 + baseAlpha * 0.14))

    readonly property color specularCreaseColor: isBrightGlass
        ? Qt.rgba(1, 1, 1, Math.min(0.98, 0.78 + rimGlow * 0.22))
        : Qt.rgba(0.88, 0.94, 1, Math.min(0.85, 0.42 + rimGlow * 0.42))

    readonly property color outerRimColor: isBrightGlass
        ? Qt.rgba(1, 1, 1, Math.min(0.90, 0.48 + rimGlow * 0.36))
        : Qt.rgba(0.78, 0.88, 1, Math.min(0.68, 0.26 + rimGlow * 0.38))

    readonly property color outerShadowColor: Qt.rgba(
        0, 0, 0,
        isBrightGlass ? Math.min(0.55, 0.28 + rimGlow * 0.22) : Math.min(0.70, 0.38 + rimGlow * 0.24)
    )

    // Prateleira trapezoidal 3D para Dock horizontal (borda inferior ou superior)
    Shape {
        anchors.fill: parent
        visible: !shelfRoot.isVertical && width > 24 && height > 12
        antialiasing: true
        layer.enabled: true
        layer.samples: 4

        // 1. Plano principal da prateleira em perspectiva
        ShapePath {
            strokeWidth: 0
            strokeColor: "transparent"
            fillGradient: LinearGradient {
                x1: 0; y1: shelfRoot.isTopEdge ? shelfRoot.lipH : 0
                x2: 0; y2: shelfRoot.isTopEdge ? shelfRoot.height : shelfRoot.deckH
                GradientStop { position: 0.0; color: shelfRoot.isTopEdge ? shelfRoot.deckFrontColor : shelfRoot.deckTopColor }
                GradientStop { position: 0.48; color: shelfRoot.deckMidColor }
                GradientStop { position: 1.0; color: shelfRoot.isTopEdge ? shelfRoot.deckTopColor : shelfRoot.deckFrontColor }
            }

            // Borda inferior: trapézio mais largo embaixo (y = deckH) e inclinado para dentro no topo (y = 0)
            startX: shelfRoot.isTopEdge ? 0 : shelfRoot.s
            startY: shelfRoot.isTopEdge ? shelfRoot.lipH : 0
            PathLine {
                x: shelfRoot.isTopEdge ? shelfRoot.width : (shelfRoot.width - shelfRoot.s)
                y: shelfRoot.isTopEdge ? shelfRoot.lipH : 0
            }
            PathLine {
                x: shelfRoot.isTopEdge ? (shelfRoot.width - shelfRoot.s) : shelfRoot.width
                y: shelfRoot.isTopEdge ? shelfRoot.height : shelfRoot.deckH
            }
            PathLine {
                x: shelfRoot.isTopEdge ? shelfRoot.s : 0
                y: shelfRoot.isTopEdge ? shelfRoot.height : shelfRoot.deckH
            }
            PathLine {
                x: shelfRoot.isTopEdge ? 0 : shelfRoot.s
                y: shelfRoot.isTopEdge ? shelfRoot.lipH : 0
            }
        }

        // 2. Chanfro frontal 3D sólido (lábio de alumínio escovado / metal escuro)
        ShapePath {
            strokeWidth: 0
            strokeColor: "transparent"
            fillGradient: LinearGradient {
                x1: 0; y1: shelfRoot.isTopEdge ? 0 : shelfRoot.deckH
                x2: 0; y2: shelfRoot.isTopEdge ? shelfRoot.lipH : shelfRoot.height
                GradientStop { position: 0.0; color: shelfRoot.isTopEdge ? shelfRoot.lipBottomColor : shelfRoot.lipTopColor }
                GradientStop { position: 1.0; color: shelfRoot.isTopEdge ? shelfRoot.lipTopColor : shelfRoot.lipBottomColor }
            }

            startX: 0
            startY: shelfRoot.isTopEdge ? 0 : shelfRoot.deckH
            PathLine { x: shelfRoot.width; y: shelfRoot.isTopEdge ? 0 : shelfRoot.deckH }
            PathLine { x: shelfRoot.width; y: shelfRoot.isTopEdge ? shelfRoot.lipH : shelfRoot.height }
            PathLine { x: 0; y: shelfRoot.isTopEdge ? shelfRoot.lipH : shelfRoot.height }
            PathLine { x: 0; y: shelfRoot.isTopEdge ? 0 : shelfRoot.deckH }
        }

        // 3. Vinco especular brilhante separando o plano em perspectiva do lábio frontal
        ShapePath {
            strokeWidth: 1.5
            strokeColor: shelfRoot.specularCreaseColor
            fillColor: "transparent"

            startX: 1
            startY: shelfRoot.isTopEdge ? shelfRoot.lipH : shelfRoot.deckH
            PathLine {
                x: shelfRoot.width - 1
                y: shelfRoot.isTopEdge ? shelfRoot.lipH : shelfRoot.deckH
            }
        }

        // 4. Contorno externo nítido em volta do trapézio + chanfro
        ShapePath {
            strokeWidth: 1.0
            strokeColor: shelfRoot.outerRimColor
            fillColor: "transparent"

            startX: shelfRoot.isTopEdge ? 0.5 : (shelfRoot.s + 0.5)
            startY: 0.5
            PathLine {
                x: shelfRoot.isTopEdge ? (shelfRoot.width - 0.5) : (shelfRoot.width - shelfRoot.s - 0.5)
                y: 0.5
            }
            PathLine {
                x: shelfRoot.isTopEdge ? (shelfRoot.width - shelfRoot.s - 0.5) : (shelfRoot.width - 0.5)
                y: shelfRoot.isTopEdge ? (shelfRoot.height - 0.5) : shelfRoot.deckH
            }
            PathLine {
                x: shelfRoot.isTopEdge ? (shelfRoot.width - shelfRoot.s - 0.5) : (shelfRoot.width - 0.5)
                y: shelfRoot.isTopEdge ? (shelfRoot.height - 0.5) : (shelfRoot.height - 0.5)
            }
            PathLine {
                x: shelfRoot.isTopEdge ? (shelfRoot.s + 0.5) : 0.5
                y: shelfRoot.height - 0.5
            }
            PathLine {
                x: shelfRoot.isTopEdge ? 0.5 : 0.5
                y: shelfRoot.isTopEdge ? 0.5 : shelfRoot.deckH
            }
            PathLine {
                x: shelfRoot.isTopEdge ? 0.5 : (shelfRoot.s + 0.5)
                y: 0.5
            }
        }

        // 5. Linha de base escura para ancorar o volume 3D sobre o papel de parede
        ShapePath {
            strokeWidth: 1.0
            strokeColor: shelfRoot.outerShadowColor
            fillColor: "transparent"

            startX: shelfRoot.isTopEdge ? shelfRoot.s : 0
            startY: shelfRoot.isTopEdge ? (shelfRoot.height - 0.5) : (shelfRoot.height - 0.5)
            PathLine {
                x: shelfRoot.isTopEdge ? (shelfRoot.width - shelfRoot.s) : shelfRoot.width
                y: shelfRoot.height - 0.5
            }
        }
    }

    // Fallback elegante para Dock vertical (esquerda/direita) no mesmo estilo metálico/fosco
    Rectangle {
        anchors.fill: parent
        visible: shelfRoot.isVertical
        radius: 10
        border.width: 1
        border.color: shelfRoot.outerRimColor
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: shelfRoot.deckTopColor }
            GradientStop { position: 0.55; color: shelfRoot.deckMidColor }
            GradientStop { position: 1.0; color: shelfRoot.lipBottomColor }
        }
    }
}
