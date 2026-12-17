import QtQuick
import QtQuick.Layouts
import QtQuick.Window

// Card reutilizável de seção com suporte a filtro de busca e modo avançado.
Rectangle {
    id: cardRoot
    property var settingsWin: Window.window
    readonly property var _w: settingsWin || Window.window

    default property alias contentData: cardBody.data
    property alias bodySpacing: cardBody.spacing
    property bool advanced: false
    property string searchTerms: ""

    Layout.fillWidth: true
    implicitHeight: cardBody.implicitHeight + 2 * (_w ? _w.cardPadding : 12)
    readonly property color cardAccent: _w ? _w.uiAccent : "#3B82F6"
    color: _w ? _w.uiCardBg : "#85141823"
    radius: _w ? _w.uiCardRadius : 14
    border.width: 1
    border.color: advanced ? Qt.rgba(cardAccent.r, cardAccent.g, cardAccent.b, 0.55) : (_w ? _w.uiCardBorder : "#1EFFFFFF")
    visible: (!_w || !advanced || _w.advancedMode) && (!_w || _w.cardMatch(searchTerms))

    ColumnLayout {
        id: cardBody
        anchors.fill: parent
        anchors.margins: _w ? _w.cardPadding : 12
        spacing: _w ? _w.cardSpacing : 10
    }
}
