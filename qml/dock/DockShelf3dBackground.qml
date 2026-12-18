import QtQuick
import QtQuick.Shapes

// Fundo 3D estilo Mac OS X ("Prateleira 3D" em trapézio de vidro cristalino com blur do KWin).
Item {
    id: shelfRoot

    required property var dockRoot
    property real slantPx: 18

    readonly property bool isVertical: Boolean(dockRoot && dockRoot.dockLayoutVertical)
    readonly property bool isTopEdge: Boolean(dockRoot && dockRoot.liveDockEdge === 1)

    readonly property real rimGlow: dockRoot
        ? Math.max(0.15, Math.min(0.95, dockRoot.liveBorderGlow))
        : 0.50

    readonly property real lipH: Math.max(5, Math.min(10, Math.round(height * 0.22)))
    readonly property real s: isVertical ? 0 : Math.max(0, Math.min(slantPx, (width * 0.5) - 6))

    readonly property real creaseY: isTopEdge ? lipH : (height - lipH)
    readonly property real backY: isTopEdge ? (height - 0.5) : 0.5

    readonly property color outerRimColor: Qt.rgba(1, 1, 1, Math.min(0.55, 0.18 + rimGlow * 0.28))
    readonly property color specularCreaseColor: Qt.rgba(1, 1, 1, Math.min(0.68, 0.26 + rimGlow * 0.34))

    // Modo Horizontal (borda inferior ou superior): trapézio limpo de 4 lados em vidro cristalino
    Shape {
        id: shelfShape
        anchors.fill: parent
        visible: !shelfRoot.isVertical && shelfRoot.width > 16 && shelfRoot.height > 10
        preferredRendererType: Shape.CurveRenderer
        antialiasing: true
        smooth: true

        // 1. Interior em vidro cristalino com reflexo dividido (mantém >= 0.045 para blur contínuo)
        ShapePath {
            strokeColor: "transparent"
            strokeWidth: 0
            fillGradient: LinearGradient {
                x1: 0; y1: shelfRoot.backY
                x2: 0; y2: shelfRoot.creaseY
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.045) }
                GradientStop { position: 0.48; color: Qt.rgba(1, 1, 1, 0.09) }
                GradientStop { position: 0.50; color: Qt.rgba(1, 1, 1, 0.045) }
                GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.10) }
            }

            startX: shelfRoot.s + 1
            startY: shelfRoot.backY
            PathLine { x: shelfShape.width - shelfRoot.s - 1; y: shelfRoot.backY }
            PathLine { x: shelfShape.width - 1.5; y: shelfRoot.creaseY }
            PathLine { x: 1.5; y: shelfRoot.creaseY }
            PathLine { x: shelfRoot.s + 1; y: shelfRoot.backY }
        }

        // 2. Borda traseira superior e laterais inclinadas do trapézio
        ShapePath {
            fillColor: "transparent"
            strokeColor: shelfRoot.outerRimColor
            strokeWidth: 1.0
            joinStyle: ShapePath.BevelJoin

            startX: 1.0
            startY: shelfRoot.creaseY
            PathLine { x: shelfRoot.s; y: shelfRoot.backY }
            PathLine { x: shelfShape.width - shelfRoot.s; y: shelfRoot.backY }
            PathLine { x: shelfShape.width - 1.0; y: shelfRoot.creaseY }
        }

        // 3. Linha frontal nítida fechando os 4 lados do trapézio
        ShapePath {
            fillColor: "transparent"
            strokeColor: shelfRoot.specularCreaseColor
            strokeWidth: 1.25

            startX: 1.0
            startY: shelfRoot.creaseY
            PathLine { x: shelfShape.width - 1.0; y: shelfRoot.creaseY }
        }
    }

    // Modo Vertical (esquerda/direita): vidro cristalino fino e translúcido
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        visible: shelfRoot.isVertical
        radius: dockRoot ? Math.max(6, Math.round(dockRoot.liveDockRadius * dockRoot.liveScaleFactor)) : 12
        border.width: 1
        border.color: shelfRoot.outerRimColor
        antialiasing: true
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.05) }
            GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.11) }
        }
    }
}
