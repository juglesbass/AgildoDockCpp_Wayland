import QtQuick
import QtQuick.Window

// Selo "Avançado" adaptado ao contraste da cor de destaque.
Rectangle {
    property var settingsWin: Window.window
    readonly property var _w: settingsWin || Window.window

    radius: 4
    color: _w ? _w.uiAccent : "#3B82F6"
    implicitWidth: badgeLabel.implicitWidth + 2 * (_w ? _w.spaceSm : 8)
    implicitHeight: 18

    Text {
        id: badgeLabel
        anchors.centerIn: parent
        text: qsTr("Avançado")
        font.pixelSize: 10
        font.weight: Font.DemiBold
        color: _w ? _w.uiAccentActiveText : "#14161B"
    }
}
