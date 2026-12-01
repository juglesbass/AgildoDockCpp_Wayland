import QtQuick
import QtQuick.Layouts
import QtQuick.Window

// Separador horizontal interno para cards de configuração.
Rectangle {
    property var settingsWin: Window.window
    readonly property var _w: settingsWin || Window.window

    Layout.fillWidth: true
    height: 1
    color: _w ? _w.uiCardBorder : "#282C36"
    opacity: 0.6
}
