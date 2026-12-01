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
    lineHeight: 1.25
    color: _w ? _w.uiTextSecondary : "#9AA1AE"
    opacity: 0.85
    Layout.topMargin: 4
    Layout.bottomMargin: 4
}
