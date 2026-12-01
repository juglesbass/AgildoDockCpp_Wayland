import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Window

// Título padronizado para seções da janela de configurações.
Label {
    property var settingsWin: Window.window
    readonly property var _w: settingsWin || Window.window

    Layout.fillWidth: true
    wrapMode: Text.WordWrap
    font.weight: Font.DemiBold
    font.pixelSize: _w ? _w.fsTitle : 15
    color: _w ? _w.uiTextPrimary : "#F3F4F6"
}
