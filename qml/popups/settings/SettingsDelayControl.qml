import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Window

// Seletor numérico compacto em milissegundos.
RowLayout {
    id: delayCtrl
    property var settingsWin: Window.window
    readonly property var _w: settingsWin || Window.window

    property string labelText: ""
    property int delayValue: 0
    property int step: 50
    property int minValue: 0
    property int maxValue: 3000
    signal valueUpdated(int newValue)

    readonly property bool isDark: _w ? _w.settingsDark : true
    readonly property color textPrimary: _w ? _w.uiTextPrimary : "#F3F4F6"
    readonly property int hintPx: _w ? _w.fsHint : 12

    spacing: 8

    Label {
        text: delayCtrl.labelText
        color: _w ? _w.uiTextSecondary : "#9AA1AE"
        font.pixelSize: delayCtrl.hintPx
    }

    Rectangle {
        height: 30
        width: 120
        color: delayCtrl.isDark ? "#13151A" : "#E4E7EC"
        radius: 6
        border.color: _w ? _w.uiCardBorder : "#282C36"
        border.width: 1

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 4
            spacing: 4

            Text {
                text: delayCtrl.delayValue + " ms"
                color: delayCtrl.textPrimary
                font.pixelSize: delayCtrl.hintPx
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            }

            Rectangle {
                width: 20
                height: 20
                radius: 4
                color: minusMouse.containsMouse ? (delayCtrl.isDark ? "#323B4A" : "#D1D5DB") : "transparent"
                Text { text: "-"; anchors.centerIn: parent; color: delayCtrl.textPrimary; font.weight: Font.DemiBold }
                activeFocusOnTab: true
                Keys.onSpacePressed: delayCtrl.valueUpdated(Math.max(delayCtrl.minValue, delayCtrl.delayValue - delayCtrl.step))
                Keys.onReturnPressed: delayCtrl.valueUpdated(Math.max(delayCtrl.minValue, delayCtrl.delayValue - delayCtrl.step))
                Accessible.role: Accessible.Button
                Accessible.name: delayCtrl.labelText + ": " + qsTr("Diminuir")
                MouseArea {
                    id: minusMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: delayCtrl.valueUpdated(Math.max(delayCtrl.minValue, delayCtrl.delayValue - delayCtrl.step))
                }
            }

            Rectangle {
                width: 20
                height: 20
                radius: 4
                color: plusMouse.containsMouse ? (delayCtrl.isDark ? "#323B4A" : "#D1D5DB") : "transparent"
                Text { text: "+"; anchors.centerIn: parent; color: delayCtrl.textPrimary; font.weight: Font.DemiBold }
                activeFocusOnTab: true
                Keys.onSpacePressed: delayCtrl.valueUpdated(Math.min(delayCtrl.maxValue, delayCtrl.delayValue + delayCtrl.step))
                Keys.onReturnPressed: delayCtrl.valueUpdated(Math.min(delayCtrl.maxValue, delayCtrl.delayValue + delayCtrl.step))
                Accessible.role: Accessible.Button
                Accessible.name: delayCtrl.labelText + ": " + qsTr("Aumentar")
                MouseArea {
                    id: plusMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: delayCtrl.valueUpdated(Math.min(delayCtrl.maxValue, delayCtrl.delayValue + delayCtrl.step))
                }
            }
        }
    }
}
