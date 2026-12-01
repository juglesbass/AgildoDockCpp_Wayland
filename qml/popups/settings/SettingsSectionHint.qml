import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Window

// Linha de contexto sob o título de seção nas configurações.
Label {
    property var settingsWin: Window.window
    readonly property var _w: settingsWin || Window.window

    Layout.fillWidth: true
    wrapMode: Text.WordWrap
    font.pixelSize: _w ? _w.fsHint : 12
    color: _w ? _w.uiTextSecondary : "#9AA1AE"
    Layout.bottomMargin: 2
}
