import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Window

// Amostra de cor clicável + campo hexadecimal com suporte a alfa (#AARRGGBB).
ColumnLayout {
    id: cf
    property var settingsWin: Window.window
    readonly property var _w: settingsWin || Window.window

    property string label: ""
    property string value: "#000000"
    signal edited(string novaCor)

    function isValidHex(str) {
        return /^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(str)
    }

    spacing: 4

    Label {
        text: cf.label
        color: _w ? _w.uiTextSecondary : "#9AA1AE"
        font.pixelSize: _w ? _w.fsHint : 12
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 6

        Rectangle {
            width: 30
            height: 30
            radius: 6
            color: "#22262E"
            border.width: 1
            border.color: _w ? _w.uiCardBorder : "#282C36"
            clip: true

            // Xadrez sutil por trás para tornar cores translúcidas (#AARRGGBB) visíveis.
            Canvas {
                anchors.fill: parent
                anchors.margins: 1
                onPaint: {
                    const ctx = getContext("2d")
                    const t = 6
                    ctx.clearRect(0, 0, width, height)
                    for (let y = 0; y < height; y += t) {
                        for (let x = 0; x < width; x += t) {
                            ctx.fillStyle = ((x / t + y / t) % 2 === 0) ? "#4B5563" : "#1F2937"
                            ctx.fillRect(x, y, t, t)
                        }
                    }
                }
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: 5
                color: cf.isValidHex(cf.value) ? cf.value : "#000000"
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    corDlg.selectedColor = cf.isValidHex(cf.value) ? cf.value : "#000000"
                    corDlg.open()
                }
            }
        }

        TextField {
            id: hexField
            Layout.fillWidth: true
            text: cf.value
            onTextEdited: {
                const t = text.trim()
                if (cf.isValidHex(t) && t.toUpperCase() !== cf.value.toUpperCase()) {
                    cf.edited(t.toUpperCase())
                }
            }
            onEditingFinished: {
                const t = text.trim()
                if (cf.isValidHex(t)) {
                    const norm = t.toUpperCase()
                    text = norm
                    if (norm !== cf.value.toUpperCase())
                        cf.edited(norm)
                } else {
                    text = cf.value
                }
            }
        }
    }

    ColorDialog {
        id: corDlg
        options: ColorDialog.ShowAlphaChannel
        selectedColor: cf.isValidHex(cf.value) ? cf.value : "#000000"
        // Em Qt 6, selectedColor.toString() já devolve #RRGGBB (opaco) ou #AARRGGBB (com alfa).
        onAccepted: cf.edited(selectedColor.toString().toUpperCase())
    }
}
