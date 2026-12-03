import QtQuick
import QtQuick.Shapes

// Fundo 3D estilo Mac OS X ("Prateleira 3D" em vidro cristalino com perspectiva e blur do KWin).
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
    readonly property real outerLipY: isTopEdge ? 0.5 : (height - 0.5)

    readonly property color outerShadowColor: Qt.rgba(0, 0, 0, Math.min(0.45, 0.22 + rimGlow * 0.20))
    readonly property color outerRimColor: Qt.rgba(1, 1, 1, Math.min(0.75, 0.34 + rimGlow * 0.30))
    readonly property color specularCreaseColor: Qt.rgba(1, 1, 1, Math.min(0.88, 0.48 + rimGlow * 0.34))

    // Modo Horizontal (borda inferior ou superior): Prateleira 3D cristalina com chanfro frontal
    Shape {
        id: shelfShape
        anchors.fill: parent
        visible: !shelfRoot.isVertical && shelfRoot.width > 16 && shelfRoot.height > 10
        antialiasing: true
        smooth: true

        // 1. Sombra sutil externa em torno de todo o trapézio + chanfro frontal
        ShapePath {
            fillColor: "transparent"
            strokeColor: shelfRoot.outerShadowColor
            strokeWidth: 1.5
            joinStyle: ShapePath.BevelJoin

            startX: 0.5
            startY: shelfRoot.outerLipY
            PathLine { x: 0.5; y: shelfRoot.creaseY }
            PathLine { x: shelfRoot.s; y: shelfRoot.backY }
            PathLine { x: shelfShape.width - shelfRoot.s; y: shelfRoot.backY }
            PathLine { x: shelfShape.width - 0.5; y: shelfRoot.creaseY }
            PathLine { x: shelfShape.width - 0.5; y: shelfRoot.outerLipY }
            PathLine { x: 0.5; y: shelfRoot.outerLipY }
        }

        // 2. Superfície de vidro cristalino com reflexo dividido estilo OS X (mantém >= 0.03 para blur contínuo)
        ShapePath {
            strokeColor: "transparent"
            strokeWidth: 0
            fillGradient: LinearGradient {
                x1: 0; y1: shelfRoot.backY
                x2: 0; y2: shelfRoot.creaseY
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.03) }
                GradientStop { position: 0.48; color: Qt.rgba(1, 1, 1, 0.09) }
                GradientStop { position: 0.50; color: Qt.rgba(1, 1, 1, 0.03) }
                GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.11) }
            }

            startX: shelfRoot.s
            startY: shelfRoot.backY
            PathLine { x: shelfShape.width - shelfRoot.s; y: shelfRoot.backY }
            PathLine { x: shelfShape.width - 0.5; y: shelfRoot.creaseY }
            PathLine { x: 0.5; y: shelfRoot.creaseY }
            PathLine { x: shelfRoot.s; y: shelfRoot.backY }
        }

        // 3. Chanfro frontal 3D em vidro translúcido
        ShapePath {
            strokeColor: "transparent"
            strokeWidth: 0
            fillGradient: LinearGradient {
                x1: 0; y1: shelfRoot.creaseY
                x2: 0; y2: shelfRoot.outerLipY
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.07) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.14) }
            }

            startX: 0.5
            startY: shelfRoot.creaseY
            PathLine { x: shelfShape.width - 0.5; y: shelfRoot.creaseY }
            PathLine { x: shelfShape.width - 0.5; y: shelfRoot.outerLipY }
            PathLine { x: 0.5; y: shelfRoot.outerLipY }
            PathLine { x: 0.5; y: shelfRoot.creaseY }
        }

        // 4. Contorno luminoso externo em volta de todo o perímetro
        ShapePath {
            fillColor: "transparent"
            strokeColor: shelfRoot.outerRimColor
            strokeWidth: 1.0
            joinStyle: ShapePath.BevelJoin

            startX: 0.5
            startY: shelfRoot.outerLipY
            PathLine { x: 0.5; y: shelfRoot.creaseY }
            PathLine { x: shelfRoot.s; y: shelfRoot.backY }
            PathLine { x: shelfShape.width - shelfRoot.s; y: shelfRoot.backY }
            PathLine { x: shelfShape.width - 0.5; y: shelfRoot.creaseY }
            PathLine { x: shelfShape.width - 0.5; y: shelfRoot.outerLipY }
            PathLine { x: 0.5; y: shelfRoot.outerLipY }
        }

        // 5. Vincagem especular branca na quina frontal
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
