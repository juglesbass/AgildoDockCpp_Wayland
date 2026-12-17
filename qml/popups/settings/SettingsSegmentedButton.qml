import QtQuick
import QtQuick.Layouts
import QtQuick.Window

// Botão segmentado acessível (funciona em RowLayout e em Flow).
Rectangle {
    id: segBtn
    property var settingsWin: Window.window
    readonly property var _w: settingsWin || Window.window

    property string labelText: ""
    property bool selected: false
    property bool showSwatch: false
    property color swatchColorA: "transparent"
    property color swatchColorB: "transparent"
    property color swatchColorC: "transparent"
    signal clicked()

    readonly property bool isDark: _w ? _w.settingsDark : true
    readonly property color accentCol: _w ? _w.uiAccent : "#3B82F6"

    implicitHeight: 32
    implicitWidth: Math.max(92, segLabel.implicitWidth + (showSwatch ? 44 : 28))
    Layout.fillWidth: true
    radius: _w ? _w.radiusMd : 8
    color: selected
           ? Qt.rgba(accentCol.r, accentCol.g, accentCol.b, isDark ? 0.22 : 0.18)
           : (isDark ? Qt.rgba(1, 1, 1, mouseArea.containsMouse ? 0.09 : 0.03)
                     : Qt.rgba(0, 0, 0, mouseArea.containsMouse ? 0.07 : 0.02))
    border.color: selected
                  ? Qt.rgba(accentCol.r, accentCol.g, accentCol.b, 0.78)
                  : (isDark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.12))
    border.width: 1

    activeFocusOnTab: true
    Keys.onSpacePressed: segBtn.clicked()
    Keys.onReturnPressed: segBtn.clicked()
    Keys.onEnterPressed: segBtn.clicked()
    Accessible.role: Accessible.Button
    Accessible.name: segBtn.labelText
    Accessible.checked: segBtn.selected
    Accessible.onPressAction: segBtn.clicked()

    Behavior on color { ColorAnimation { duration: 120 } }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: segBtn.showSwatch ? 10 : 12
        anchors.rightMargin: segBtn.showSwatch ? 8 : 12
        spacing: segBtn.showSwatch ? 7 : 4

        Rectangle {
            visible: segBtn.showSwatch
            implicitWidth: 14
            implicitHeight: 14
            radius: 7
            color: segBtn.isDark ? "#1B202A" : "#DCE2EC"
            border.width: 1
            border.color: segBtn.selected ? Qt.rgba(0, 0, 0, 0.22) : Qt.rgba(1, 1, 1, 0.28)
            clip: true

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: 6
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: segBtn.swatchColorA }
                    GradientStop { position: 0.5; color: segBtn.swatchColorB }
                    GradientStop { position: 1.0; color: segBtn.swatchColorC }
                }
            }
        }

        Text {
            id: segLabel
            Layout.fillWidth: true
            horizontalAlignment: segBtn.showSwatch ? Text.AlignLeft : Text.AlignHCenter
            elide: Text.ElideRight
            text: segBtn.labelText
            color: _w ? _w.uiTextPrimary : "#F4F6FA"
            font.pixelSize: _w ? _w.fsHint : 12
            font.weight: segBtn.selected ? Font.DemiBold : Font.Normal
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: segBtn.clicked()
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: -2
        radius: segBtn.radius + 2
        color: "transparent"
        border.width: 2
        border.color: accentCol
        visible: segBtn.activeFocus
        z: 1
    }
}
