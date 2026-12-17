import QtQuick
import QtQuick.Window

// Botão de ação reutilizável com suporte a teclado e leitor de tela.
Rectangle {
    id: btnRoot
    property var settingsWin: Window.window
    readonly property var _w: settingsWin || Window.window

    property string text: ""
    property bool highlighted: false
    signal clicked()

    readonly property color accentCol: _w ? _w.uiAccent : "#3B82F6"

    implicitWidth: Math.max(92, btnText.implicitWidth + 24)
    implicitHeight: 34
    radius: _w ? _w.radiusMd : 8
    color: highlighted ? (btnMouse.pressed ? Qt.darker(accentCol, 1.2) : accentCol)
                       : (btnMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.06))
    border.color: highlighted ? accentCol : (btnMouse.containsMouse ? accentCol : (_w ? _w.uiCardBorder : "#1EFFFFFF"))
    border.width: 1

    activeFocusOnTab: true
    Keys.onSpacePressed: btnRoot.clicked()
    Keys.onReturnPressed: btnRoot.clicked()
    Keys.onEnterPressed: btnRoot.clicked()
    Accessible.role: Accessible.Button
    Accessible.name: btnRoot.text
    Accessible.onPressAction: btnRoot.clicked()

    Behavior on color { ColorAnimation { duration: 100 } }

    Text {
        id: btnText
        anchors.centerIn: parent
        text: btnRoot.text
        color: highlighted ? (_w ? _w.uiAccentActiveText : "#14161B")
                           : (btnMouse.containsMouse ? accentCol : (_w ? _w.uiTextPrimary : "#F3F4F6"))
        font.pixelSize: _w ? _w.fsHint : 12
        font.weight: highlighted || btnMouse.containsMouse ? Font.DemiBold : Font.Normal
    }

    MouseArea {
        id: btnMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        z: 10
        onClicked: btnRoot.clicked()
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: -2
        radius: btnRoot.radius + 2
        color: "transparent"
        border.width: 2
        border.color: accentCol
        visible: btnRoot.activeFocus
        z: 11
    }
}
