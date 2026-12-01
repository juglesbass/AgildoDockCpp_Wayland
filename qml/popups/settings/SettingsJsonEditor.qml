import QtQuick
import QtQuick.Window

// Editor JSON com validação ao vivo (só propaga JSON sintaticamente válido).
Rectangle {
    id: jsonEditor
    property var settingsWin: Window.window
    readonly property var _w: settingsWin || Window.window

    property string value: ""
    property string placeholderText: ""
    property bool jsonValid: true
    signal edited(string validJson)

    onValueChanged: {
        if (!editor.activeFocus && editor.text !== value) {
            editor.text = value
            jsonEditor.jsonValid = true
        }
    }
    Component.onCompleted: {
        editor.text = value
        jsonEditor.jsonValid = true
    }

    color: (_w ? _w.settingsDark : true) ? "#13151A" : "#FFFFFF"
    radius: _w ? _w.radiusSm : 6
    border.color: jsonEditor.jsonValid ? (_w ? _w.uiCardBorder : "#282C36") : (_w ? _w.uiDanger : "#EF4444")
    border.width: 1
    clip: true

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: 6
        contentWidth: width
        contentHeight: Math.max(height, editor.paintedHeight + 4)
        clip: true

        TextEdit {
            id: editor
            width: flick.width
            color: _w ? _w.uiTextPrimary : "#F3F4F6"
            wrapMode: TextEdit.WrapAnywhere
            font.pixelSize: _w ? _w.fsHint : 12
            selectByMouse: true
            onTextChanged: {
                if (!activeFocus) return
                const t = text.trim()
                if (t.length === 0) {
                    jsonEditor.jsonValid = false
                    return
                }
                try {
                    JSON.parse(t)
                    jsonEditor.jsonValid = true
                    if (t !== jsonEditor.value) {
                        jsonEditor.edited(t)
                    }
                } catch (e) {
                    jsonEditor.jsonValid = false
                }
            }
        }
    }

    Text {
        anchors.fill: parent
        anchors.margins: 10
        text: jsonEditor.placeholderText
        color: _w ? _w.uiTextSecondary : "#9AA1AE"
        wrapMode: Text.WrapAnywhere
        visible: editor.text.length === 0
        font.pixelSize: 11
    }
}
