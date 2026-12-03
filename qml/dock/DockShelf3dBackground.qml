import QtQuick
import QtQuick.Shapes

// Fundo 3D estilo Mac OS X Leopard / Mountain Lion ("Prateleira 3D" em vidro fosco com perspectiva).
Item {
    id: shelfRoot

    required property var dockRoot
    required property var dockBg
    property real slantPx: 18

    readonly property bool isVertical: dockRoot.dockLayoutVertical
    readonly property bool isTopEdge: dockRoot.liveDockEdge === 1
    readonly property bool isLightTheme: dockRoot.liveThemeMode === 1

    readonly property color colA: Qt.color(dockRoot.liveGradientColorA)
    readonly property color colB: Qt.color(dockRoot.liveGradientColorB)
    readonly property color colC: Qt.color(dockRoot.liveGradientColorC)

    readonly property real baseAlpha: Math.max(0.22, Math.min(0.95, dockRoot.liveBgOpacity))
    readonly property real rimGlow: Math.max(0.15, Math.min(0.95, dockRoot.liveBorderGlow))
    readonly property real lipH: Math.max(5, Math.min(10, Math.round(height * 0.22)))
    readonly property real s: isVertical ? 0 : Math.max(0, Math.min(slantPx, (width * 0.5) - 6))

    readonly property real creaseY: isTopEdge ? lipH : (height - lipH)
    readonly property real backY: isTopEdge ? (height - 0.5) : 0.5
    readonly property real outerLipY: isTopEdge ? 0.5 : (height - 0.5)

    readonly property color deckTopTint: isLightTheme
        ? Qt.tint(colA, Qt.rgba(1, 1, 1, 0.34))
        : Qt.tint(colA, Qt.rgba(1, 1, 1, 0.16))
    readonly property color deckMidTint: isLightTheme
        ? Qt.tint(colB, Qt.rgba(1, 1, 1, 0.22))
        : Qt.tint(colB, Qt.rgba(1, 1, 1, 0.08))
    readonly property color deckFrontTint: isLightTheme
        ? Qt.tint(colC, Qt.rgba(1, 1, 1, 0.42))
        : Qt.tint(colC, Qt.rgba(1, 1, 1, 0.18))

    readonly property color lipTopColor: isLightTheme
        ? Qt.rgba(colC.r * 0.80, colC.g * 0.83, colC.b * 0.88, Math.min(0.98, baseAlpha + 0.16))
        : Qt.rgba(colC.r * 0.65, colC.g * 0.68, colC.b * 0.74, Math.min(0.98, baseAlpha + 0.20))
    readonly property color lipBottomColor: isLightTheme
        ? Qt.rgba(colC.r * 0.58, colC.g * 0.62, colC.b * 0.68, Math.min(0.99, baseAlpha + 0.22))
        : Qt.rgba(colC.r * 0.40, colC.g * 0.43, colC.b * 0.48, Math.min(0.99, baseAlpha + 0.26))

    readonly property color specularCreaseColor: Qt.rgba(
        1, 1, 1, Math.min(0.94, (isLightTheme ? 0.56 : 0.28) + rimGlow * 0.58)
    )
    readonly property color outerRimColor: Qt.rgba(
        1, 1, 1, Math.min(0.84, (isLightTheme ? 0.44 : 0.18) + rimGlow * 0.44)
    )
    readonly property color outerShadowColor: isLightTheme
        ? Qt.rgba(0.10, 0.14, 0.20, Math.min(0.38, 0.16 + rimGlow * 0.22))
        : Qt.rgba(0.0, 0.0, 0.0, Math.min(0.55, 0.28 + rimGlow * 0.30))

    // Modo Horizontal (borda inferior ou superior): Prateleira 3D em perspectiva com chanfro frontal
    Shape {
        id: shelfShape
        anchors.fill: parent
        visible: !shelfRoot.isVertical && shelfRoot.width > 16 && shelfRoot.height > 10
        antialiasing: true
        smooth: true

        // 1. Sombra/contorno sutil de definição por fora da borda do trapézio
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

        // 2. Superfície inclinada da prateleira de vidro fosco (trapézio)
        ShapePath {
            strokeColor: "transparent"
            strokeWidth: 0
            fillGradient: LinearGradient {
                x1: 0; y1: shelfRoot.isTopEdge ? shelfShape.height : 0
                x2: 0; y2: shelfRoot.isTopEdge ? 0 : shelfRoot.creaseY
                GradientStop {
                    position: 0.0
                    color: Qt.rgba(shelfRoot.deckTopTint.r, shelfRoot.deckTopTint.g, shelfRoot.deckTopTint.b,
                                   Math.min(0.95, shelfRoot.baseAlpha * 0.78))
                }
                GradientStop {
                    position: 0.55
                    color: Qt.rgba(shelfRoot.deckMidTint.r, shelfRoot.deckMidTint.g, shelfRoot.deckMidTint.b,
                                   Math.min(0.96, shelfRoot.baseAlpha * 0.90))
                }
                GradientStop {
                    position: 1.0
                    color: Qt.rgba(shelfRoot.deckFrontTint.r, shelfRoot.deckFrontTint.g, shelfRoot.deckFrontTint.b,
                                   Math.min(0.98, shelfRoot.baseAlpha * 0.96))
                }
            }

            startX: shelfRoot.s
            startY: shelfRoot.backY
            PathLine { x: shelfShape.width - shelfRoot.s; y: shelfRoot.backY }
            PathLine { x: shelfShape.width - 0.5; y: shelfRoot.creaseY }
            PathLine { x: 0.5; y: shelfRoot.creaseY }
            PathLine { x: shelfRoot.s; y: shelfRoot.backY }
        }

        // 3. Reflexo vítreo suave atravessando a metade frontal do deck
        ShapePath {
            strokeColor: "transparent"
            strokeWidth: 0
            fillGradient: LinearGradient {
                x1: 0; y1: shelfRoot.isTopEdge ? shelfShape.height : 0
                x2: 0; y2: shelfRoot.isTopEdge ? 0 : shelfRoot.creaseY
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.02) }
                GradientStop { position: 0.48; color: Qt.rgba(1, 1, 1, shelfRoot.isLightTheme ? 0.16 : 0.08) }
                GradientStop { position: 0.50; color: Qt.rgba(1, 1, 1, shelfRoot.isLightTheme ? 0.04 : 0.01) }
                GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, shelfRoot.isLightTheme ? 0.18 : 0.09) }
            }

            startX: shelfRoot.s + 1
            startY: shelfRoot.backY
            PathLine { x: shelfShape.width - shelfRoot.s - 1; y: shelfRoot.backY }
            PathLine { x: shelfShape.width - 1.5; y: shelfRoot.creaseY }
            PathLine { x: 1.5; y: shelfRoot.creaseY }
            PathLine { x: shelfRoot.s + 1; y: shelfRoot.backY }
        }

        // 4. Espessura frontal 3D da prateleira (face vertical chanfrada)
        ShapePath {
            strokeColor: "transparent"
            strokeWidth: 0
            fillGradient: LinearGradient {
                x1: 0; y1: shelfRoot.isTopEdge ? 0 : shelfRoot.creaseY
                x2: 0; y2: shelfRoot.isTopEdge ? shelfRoot.lipH : shelfShape.height
                GradientStop { position: 0.0; color: shelfRoot.lipTopColor }
                GradientStop { position: 1.0; color: shelfRoot.lipBottomColor }
            }

            startX: 0.5
            startY: shelfRoot.creaseY
            PathLine { x: shelfShape.width - 0.5; y: shelfRoot.creaseY }
            PathLine { x: shelfShape.width - 0.5; y: shelfRoot.outerLipY }
            PathLine { x: 0.5; y: shelfRoot.outerLipY }
            PathLine { x: 0.5; y: shelfRoot.creaseY }
        }

        // 5. Borda luminosa traseira e laterais inclinadas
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

        // 6. Vincagem especular branca na quina frontal (assinatura OS X Leopard/Mountain Lion)
        ShapePath {
            fillColor: "transparent"
            strokeColor: shelfRoot.specularCreaseColor
            strokeWidth: 1.25

            startX: 1.0
            startY: shelfRoot.creaseY
            PathLine { x: shelfShape.width - 1.0; y: shelfRoot.creaseY }
        }
    }

    // Modo Vertical (esquerda/direita): placa clássica OS X em vidro fosco 2D
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        visible: shelfRoot.isVertical
        radius: Math.max(6, Math.round(dockRoot.liveDockRadius * dockRoot.liveScaleFactor))
        border.width: 1
        border.color: shelfRoot.outerRimColor
        antialiasing: true
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop {
                position: 0.0
                color: Qt.rgba(shelfRoot.deckTopTint.r, shelfRoot.deckTopTint.g, shelfRoot.deckTopTint.b,
                               Math.min(0.96, shelfRoot.baseAlpha))
            }
            GradientStop {
                position: 1.0
                color: Qt.rgba(shelfRoot.deckFrontTint.r, shelfRoot.deckFrontTint.g, shelfRoot.deckFrontTint.b,
                               Math.min(0.96, shelfRoot.baseAlpha))
            }
        }
    }
}
