import QtQuick

// Cápsula em Vidro Líquido reutilizável pela Barra Superior (Clássica, Flutuante e Ilhas Separadas).
Rectangle {
    id: capsule

    property color bgTop: Qt.rgba(0.07, 0.08, 0.11, 0.30)
    property color bgBottom: Qt.rgba(0.04, 0.05, 0.08, 0.35)
    property color borderColor: Qt.rgba(1, 1, 1, 0.16)
    property color accentColor: Qt.rgba(0.22, 0.74, 0.97, 1.0)
    property int cornerRadius: 0
    property bool fullWidthMode: false
    property bool isLightSurface: false
    property bool accentHighlight: false
    property color sheenColor: "#FFFFFF"
    property real sheenStrength: 1.0
    property bool ambientAccentWash: false

    readonly property int effectiveRadius: fullWidthMode ? 0 : Math.max(0, cornerRadius)
    readonly property real clampedSheenStrength: Math.min(1.5, Math.max(0.3, sheenStrength))

    radius: effectiveRadius
    border.width: fullWidthMode ? 0 : 1
    border.color: accentHighlight
                  ? Qt.rgba(accentColor.r, accentColor.g, accentColor.b, isLightSurface ? 0.36 : 0.44)
                  : borderColor
    clip: true

    gradient: Gradient {
        orientation: Gradient.Vertical
        GradientStop { position: 0.0; color: capsule.bgTop }
        GradientStop { position: 1.0; color: capsule.bgBottom }
    }

    // Brilho ambiente horizontal sutil quando em destaque ou quando o tema usa aura de acento
    Rectangle {
        visible: capsule.accentHighlight || capsule.ambientAccentWash
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: parent.height
        radius: capsule.effectiveRadius
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop {
                position: 0.0
                color: Qt.rgba(capsule.accentColor.r, capsule.accentColor.g, capsule.accentColor.b,
                               capsule.accentHighlight ? (capsule.isLightSurface ? 0.09 : 0.12)
                                                       : (capsule.isLightSurface ? 0.05 : 0.08))
            }
            GradientStop {
                position: 0.55
                color: Qt.rgba(capsule.accentColor.r, capsule.accentColor.g, capsule.accentColor.b,
                               capsule.accentHighlight ? 0.03 : 0.02)
            }
            GradientStop { position: 1.0; color: Qt.rgba(capsule.accentColor.r, capsule.accentColor.g, capsule.accentColor.b, 0.0) }
        }
    }

    // Reflexo especular superior (Liquid Glass sheen)
    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: Math.max(8, Math.round(parent.height * 0.46))
        radius: capsule.effectiveRadius
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop {
                position: 0.0
                color: Qt.rgba(capsule.sheenColor.r, capsule.sheenColor.g, capsule.sheenColor.b,
                               Math.min(0.55, (capsule.isLightSurface ? 0.36 : 0.13) * capsule.clampedSheenStrength))
            }
            GradientStop { position: 1.0; color: Qt.rgba(capsule.sheenColor.r, capsule.sheenColor.g, capsule.sheenColor.b, 0.0) }
        }
    }

    // Filete especular luminoso de 1px no topo
    Rectangle {
        id: topSpecularRim
        readonly property int rimMargin: capsule.fullWidthMode ? 0 : Math.min(Math.round(parent.width * 0.25), Math.round(capsule.effectiveRadius * 0.6))
        readonly property real rimAlpha: Math.min(0.65, (capsule.isLightSurface ? 0.42 : 0.30) * capsule.clampedSheenStrength)
        anchors.top: parent.top
        anchors.topMargin: capsule.fullWidthMode ? 0 : 1
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: rimMargin
        anchors.rightMargin: rimMargin
        height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(capsule.sheenColor.r, capsule.sheenColor.g, capsule.sheenColor.b, 0.0) }
            GradientStop { position: 0.25; color: Qt.rgba(capsule.sheenColor.r, capsule.sheenColor.g, capsule.sheenColor.b, topSpecularRim.rimAlpha) }
            GradientStop { position: 0.75; color: Qt.rgba(capsule.sheenColor.r, capsule.sheenColor.g, capsule.sheenColor.b, topSpecularRim.rimAlpha) }
            GradientStop { position: 1.0; color: Qt.rgba(capsule.sheenColor.r, capsule.sheenColor.g, capsule.sheenColor.b, 0.0) }
        }
    }

    // Anel interno refrativo de 1px nas bordas arredondadas
    Rectangle {
        visible: !capsule.fullWidthMode
        anchors.fill: parent
        anchors.margins: 1
        radius: Math.max(0, capsule.effectiveRadius - 1)
        color: "transparent"
        border.width: 1
        border.color: capsule.isLightSurface ? Qt.rgba(1, 1, 1, 0.42) : Qt.rgba(1, 1, 1, 0.08)
    }

    // Borda inferior de 1px no modo Clássica Full-Width
    Rectangle {
        visible: capsule.fullWidthMode
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: capsule.borderColor
    }
}
