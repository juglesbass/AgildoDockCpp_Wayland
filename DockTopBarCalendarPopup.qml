import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami

// Popup de Calendário Liquid Glass ao clicar no relógio da Barra Superior (carregado sob demanda via Loader).
Window {
    id: calWin

    required property var dock
    required property var topBar

    property int displayYear: (new Date()).getFullYear()
    property int displayMonth: (new Date()).getMonth() // 0..11
    property string liveTimeText: ""
    property string liveDateText: ""
    property string lastBuiltDayKey: ""
    property var calendarCells: []

    readonly property bool isLightTheme: dock.liveThemeMode === 1
    readonly property bool isLiquidGlassStyle: dock.liveBg3dStyle !== 0 && dock.livePresetName === "Liquid Glass"

    readonly property color panelBgColor: {
        if (isLiquidGlassStyle) {
            return isLightTheme ? Qt.rgba(0.95, 0.96, 0.99, 0.72) : Qt.rgba(0.08, 0.09, 0.13, 0.64)
        }
        return dock.themeMenuBg
    }
    readonly property color tileBgColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.055) : Qt.rgba(1, 1, 1, 0.08)
    readonly property color tileHoverColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(1, 1, 1, 0.14)
    readonly property color panelBorderColor: isLightTheme ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.18)
    readonly property color panelInnerRimColor: isLightTheme ? Qt.rgba(1, 1, 1, 0.45) : Qt.rgba(1, 1, 1, 0.08)

    readonly property real shadowPad: 10
    readonly property real panelW: 296
    readonly property real panelH: Math.round(calCol.implicitHeight + 24)

    width: Math.round(panelW + shadowPad * 2)
    height: Math.round(panelH + shadowPad * 2)
    minimumWidth: width
    minimumHeight: height
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
    color: "transparent"
    transientParent: null

    function updateLiveClock() {
        var now = new Date()
        var loc = Qt.locale()
        liveTimeText = now.toLocaleTimeString(loc, dock.liveTopBarShowSeconds ? "HH:mm:ss" : "HH:mm")
        var fullDate = now.toLocaleDateString(loc, "dddd, d 'de' MMMM")
        liveDateText = fullDate.length > 0 ? (fullDate.charAt(0).toUpperCase() + fullDate.slice(1)) : ""
        var dayKey = now.getFullYear() + "-" + now.getMonth() + "-" + now.getDate()
        if (dayKey !== lastBuiltDayKey) {
            rebuildCalendar()
        }
    }

    function rebuildCalendar() {
        var now = new Date()
        var loc = Qt.locale()
        liveTimeText = now.toLocaleTimeString(loc, dock.liveTopBarShowSeconds ? "HH:mm:ss" : "HH:mm")
        var fullDate = now.toLocaleDateString(loc, "dddd, d 'de' MMMM")
        liveDateText = fullDate.length > 0 ? (fullDate.charAt(0).toUpperCase() + fullDate.slice(1)) : ""
        lastBuiltDayKey = now.getFullYear() + "-" + now.getMonth() + "-" + now.getDate()

        var firstDay = new Date(displayYear, displayMonth, 1)
        var startWeekday = firstDay.getDay() // 0 = Sunday
        var daysInMonth = new Date(displayYear, displayMonth + 1, 0).getDate()
        var prevMonthDays = new Date(displayYear, displayMonth, 0).getDate()

        var cells = []
        for (var p = startWeekday - 1; p >= 0; --p) {
            cells.push({ day: prevMonthDays - p, inMonth: false, isToday: false })
        }
        var isCurMonth = (displayYear === now.getFullYear() && displayMonth === now.getMonth())
        for (var d = 1; d <= daysInMonth; ++d) {
            cells.push({ day: d, inMonth: true, isToday: isCurMonth && d === now.getDate() })
        }
        var rem = 42 - cells.length
        for (var n = 1; n <= rem; ++n) {
            cells.push({ day: n, inMonth: false, isToday: false })
        }
        calendarCells = cells
    }

    function monthHeaderLabel() {
        var dt = new Date(displayYear, displayMonth, 1)
        var s = dt.toLocaleDateString(Qt.locale(), "MMMM yyyy")
        return s.length > 0 ? (s.charAt(0).toUpperCase() + s.slice(1)) : ""
    }

    function changeMonth(delta) {
        var m = displayMonth + delta
        var y = displayYear
        if (m < 0) { m = 11; y-- }
        else if (m > 11) { m = 0; y++ }
        displayMonth = m
        displayYear = y
        rebuildCalendar()
    }

    function jumpToday() {
        var now = new Date()
        displayYear = now.getFullYear()
        displayMonth = now.getMonth()
        rebuildCalendar()
    }

    Timer {
        interval: dock.liveTopBarShowSeconds ? 1000 : 10000
        running: calWin.visible
        repeat: true
        onTriggered: calWin.updateLiveClock()
    }

    function applyCalBlur() {
        if (!visible || typeof topBarBackend === "undefined" || !topBarBackend) return
        if (calPanel.width > 10 && calPanel.height > 10) {
            topBarBackend.setTopBarBlur(
                calWin, true,
                Math.round(calPanel.x), Math.round(calPanel.y),
                Math.round(calPanel.width), Math.round(calPanel.height),
                Math.round(calPanel.radius)
            )
        }
    }

    Timer {
        id: calBlurSettle
        interval: 45
        repeat: false
        onTriggered: calWin.applyCalBlur()
    }

    Timer {
        id: calGraceTimer
        interval: 180
        repeat: false
    }

    Timer {
        id: calFocusDismiss
        interval: 80
        repeat: false
        onTriggered: {
            if (calWin.visible && !calWin.active) {
                calWin.closePopup()
            }
        }
    }

    Component.onCompleted: {
        topBarBackend.initTopBarPopup(calWin, "agildodock-topbar-calendar")
        jumpToday()
    }

    onActiveChanged: {
        if (!active && visible && !calGraceTimer.running) {
            calFocusDismiss.restart()
        } else if (active) {
            calFocusDismiss.stop()
        }
    }

    onVisibleChanged: {
        if (visible) {
            calGraceTimer.restart()
            jumpToday()
            applyCalBlur()
            Qt.callLater(applyCalBlur)
            calBlurSettle.restart()
        } else {
            calBlurSettle.stop()
            calFocusDismiss.stop()
            topBarBackend.setTopBarBlur(calWin, false)
        }
    }

    Shortcut {
        sequences: [StandardKey.Cancel]
        onActivated: calWin.closePopup()
    }

    function openAt(marginLeft, marginTop, anchorRight, marginRight) {
        topBarBackend.positionTopBarPopup(
            calWin,
            Math.max(0, Math.round(marginLeft - shadowPad)),
            Math.max(0, Math.round(marginTop - shadowPad)),
            anchorRight === true,
            Math.max(0, Math.round((marginRight || 0) - shadowPad))
        )
        calWin.show()
        calWin.requestActivate()
    }

    function closePopup() {
        calFocusDismiss.stop()
        calBlurSettle.stop()
        calWin.visible = false
    }

    Item {
        anchors.fill: parent

        Rectangle {
            id: calPanel
            x: calWin.shadowPad
            y: calWin.shadowPad
            width: calWin.panelW
            height: calWin.panelH
            radius: 18
            color: calWin.panelBgColor
            border.color: calWin.panelBorderColor
            border.width: 1
            clip: true

            scale: calWin.visible ? 1.0 : 0.95
            opacity: calWin.visible ? 1.0 : 0.0
            transformOrigin: Item.TopRight

            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Math.max(0, parent.radius - 1)
                color: "transparent"
                border.color: calWin.panelInnerRimColor
                border.width: 1
            }

            ColumnLayout {
                id: calCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 10

                // Cabeçalho relógio + data completa
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: calWin.liveTimeText
                        color: dock.themeTextPrimary
                        font.pixelSize: 28
                        font.weight: Font.Light
                    }

                    Text {
                        text: calWin.liveDateText
                        color: dock.accentFocus
                        font.pixelSize: 13
                        font.weight: Font.Medium
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: calWin.panelBorderColor
                }

                // Navegação de mês
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        Layout.fillWidth: true
                        text: calWin.monthHeaderLabel()
                        color: dock.themeTextPrimary
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }

                    Rectangle {
                        implicitWidth: todayLbl.implicitWidth + 12
                        implicitHeight: 22
                        radius: 6
                        color: todayMa.containsMouse ? calWin.tileHoverColor : calWin.tileBgColor
                        Text {
                            id: todayLbl
                            anchors.centerIn: parent
                            text: qsTr("Hoje")
                            color: dock.themeTextSecondary
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                        MouseArea {
                            id: todayMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: calWin.jumpToday()
                        }
                    }

                    Rectangle {
                        implicitWidth: 24
                        implicitHeight: 24
                        radius: 6
                        color: prevMa.containsMouse ? calWin.tileHoverColor : calWin.tileBgColor
                        Text { anchors.centerIn: parent; text: "‹"; color: dock.themeTextPrimary; font.pixelSize: 15 }
                        MouseArea {
                            id: prevMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: calWin.changeMonth(-1)
                        }
                    }

                    Rectangle {
                        implicitWidth: 24
                        implicitHeight: 24
                        radius: 6
                        color: nextMa.containsMouse ? calWin.tileHoverColor : calWin.tileBgColor
                        Text { anchors.centerIn: parent; text: "›"; color: dock.themeTextPrimary; font.pixelSize: 15 }
                        MouseArea {
                            id: nextMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: calWin.changeMonth(1)
                        }
                    }
                }

                // Dias da semana
                GridLayout {
                    Layout.fillWidth: true
                    columns: 7
                    rowSpacing: 4
                    columnSpacing: 2

                    Repeater {
                        model: 7
                        Text {
                            required property int index
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: Qt.locale().dayName(index === 0 ? 7 : index, Locale.NarrowFormat).toUpperCase()
                            color: dock.themeTextSecondary
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                    }

                    Repeater {
                        model: calWin.calendarCells
                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 28
                            radius: 8
                            color: modelData.isToday ? dock.accentFocus : "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: String(modelData.day)
                                color: modelData.isToday
                                       ? "#12141A"
                                       : (modelData.inMonth ? dock.themeTextPrimary : dock.themeTextSecondary)
                                opacity: modelData.inMonth ? 1.0 : 0.38
                                font.pixelSize: 12
                                font.weight: modelData.isToday ? Font.Bold : Font.Normal
                            }
                        }
                    }
                }

                // Rodapé: configurações de data e hora
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 30
                    radius: 8
                    color: dtMa.containsMouse ? calWin.tileHoverColor : calWin.tileBgColor

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8

                        Kirigami.Icon {
                            source: "preferences-system-time-symbolic"
                            implicitWidth: 14
                            implicitHeight: 14
                            isMask: true
                            color: dock.accentIdle
                        }

                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Configurações de Data e Hora…")
                            color: dock.themeTextPrimary
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                    }

                    MouseArea {
                        id: dtMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            topBarBackend.openSystemSettings("kcm_clock")
                            calWin.closePopup()
                        }
                    }
                }
            }
        }
    }
}
