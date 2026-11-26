pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Conteúdo leve de Calendário Liquid Glass (renderizado dentro do DockTopBarPopupHost único).
Item {
    id: calView

    required property var dock
    required property var host
    required property var backend

    property int displayYear: (new Date()).getFullYear()
    property int displayMonth: (new Date()).getMonth() // 0..11
    property string liveTimeText: ""
    property string liveDateText: ""
    property string lastBuiltDayKey: ""
    property var calendarCells: []

    readonly property real popupWidth: 296
    readonly property real popupHeight: Math.round(calCol.implicitHeight + 24)

    function onReopened() {
        calView.jumpToday()
    }

    function updateLiveClock() {
        const now = new Date()
        const loc = Qt.locale()
        calView.liveTimeText = now.toLocaleTimeString(loc, calView.dock.liveTopBarShowSeconds ? "HH:mm:ss" : "HH:mm")
        const fullDate = now.toLocaleDateString(loc, "dddd, d 'de' MMMM")
        calView.liveDateText = fullDate.length > 0 ? (fullDate.charAt(0).toUpperCase() + fullDate.slice(1)) : ""
        const dayKey = now.getFullYear() + "-" + now.getMonth() + "-" + now.getDate()
        if (dayKey !== calView.lastBuiltDayKey) {
            calView.rebuildCalendar()
        }
    }

    function rebuildCalendar() {
        const now = new Date()
        const loc = Qt.locale()
        calView.liveTimeText = now.toLocaleTimeString(loc, calView.dock.liveTopBarShowSeconds ? "HH:mm:ss" : "HH:mm")
        const fullDate = now.toLocaleDateString(loc, "dddd, d 'de' MMMM")
        calView.liveDateText = fullDate.length > 0 ? (fullDate.charAt(0).toUpperCase() + fullDate.slice(1)) : ""
        calView.lastBuiltDayKey = now.getFullYear() + "-" + now.getMonth() + "-" + now.getDate()

        const firstDay = new Date(calView.displayYear, calView.displayMonth, 1)
        const startWeekday = firstDay.getDay() // 0 = Sunday
        const daysInMonth = new Date(calView.displayYear, calView.displayMonth + 1, 0).getDate()
        const prevMonthDays = new Date(calView.displayYear, calView.displayMonth, 0).getDate()

        const cells = []
        for (let p = startWeekday - 1; p >= 0; --p) {
            cells.push({ day: prevMonthDays - p, inMonth: false, isToday: false })
        }
        const isCurMonth = (calView.displayYear === now.getFullYear() && calView.displayMonth === now.getMonth())
        for (let d = 1; d <= daysInMonth; ++d) {
            cells.push({ day: d, inMonth: true, isToday: isCurMonth && d === now.getDate() })
        }
        const rem = 42 - cells.length
        for (let n = 1; n <= rem; ++n) {
            cells.push({ day: n, inMonth: false, isToday: false })
        }
        calView.calendarCells = cells
    }

    function monthHeaderLabel() {
        const dt = new Date(calView.displayYear, calView.displayMonth, 1)
        const s = dt.toLocaleDateString(Qt.locale(), "MMMM yyyy")
        return s.length > 0 ? (s.charAt(0).toUpperCase() + s.slice(1)) : ""
    }

    function changeMonth(delta) {
        let m = calView.displayMonth + delta
        let y = calView.displayYear
        if (m < 0) { m = 11; y-- }
        else if (m > 11) { m = 0; y++ }
        calView.displayMonth = m
        calView.displayYear = y
        calView.rebuildCalendar()
    }

    function jumpToday() {
        const now = new Date()
        calView.displayYear = now.getFullYear()
        calView.displayMonth = now.getMonth()
        calView.rebuildCalendar()
    }

    Component.onCompleted: calView.jumpToday()

    Timer {
        interval: calView.dock.liveTopBarShowSeconds ? 1000 : 10000
        running: calView.host.visible
        repeat: true
        onTriggered: calView.updateLiveClock()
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
                text: calView.liveTimeText
                color: calView.dock.themeTextPrimary
                font.pixelSize: 28
                font.weight: Font.Light
            }

            Text {
                text: calView.liveDateText
                color: calView.dock.accentFocus
                font.pixelSize: 13
                font.weight: Font.Medium
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: calView.host.panelBorderColor
        }

        // Navegação de mês
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Text {
                Layout.fillWidth: true
                text: calView.monthHeaderLabel()
                color: calView.dock.themeTextPrimary
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }

            Rectangle {
                implicitWidth: todayLbl.implicitWidth + 12
                implicitHeight: 22
                radius: 6
                color: todayMa.containsMouse ? calView.host.tileHoverColor : calView.host.tileBgColor
                Text {
                    id: todayLbl
                    anchors.centerIn: parent
                    text: qsTr("Hoje")
                    color: calView.dock.themeTextSecondary
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }
                MouseArea {
                    id: todayMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: calView.jumpToday()
                }
            }

            Rectangle {
                implicitWidth: 24
                implicitHeight: 24
                radius: 6
                color: prevMa.containsMouse ? calView.host.tileHoverColor : calView.host.tileBgColor
                Text { anchors.centerIn: parent; text: "‹"; color: calView.dock.themeTextPrimary; font.pixelSize: 15 }
                MouseArea {
                    id: prevMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: calView.changeMonth(-1)
                }
            }

            Rectangle {
                implicitWidth: 24
                implicitHeight: 24
                radius: 6
                color: nextMa.containsMouse ? calView.host.tileHoverColor : calView.host.tileBgColor
                Text { anchors.centerIn: parent; text: "›"; color: calView.dock.themeTextPrimary; font.pixelSize: 15 }
                MouseArea {
                    id: nextMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: calView.changeMonth(1)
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
                    id: weekdayHdr
                    required property int index
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: Qt.locale().dayName(weekdayHdr.index === 0 ? 7 : weekdayHdr.index, Locale.NarrowFormat).toUpperCase()
                    color: calView.dock.themeTextSecondary
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }
            }

            Repeater {
                model: calView.calendarCells
                delegate: Rectangle {
                    id: dayCell
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 28
                    radius: 8
                    color: dayCell.modelData.isToday ? calView.dock.accentFocus : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: String(dayCell.modelData.day)
                        color: dayCell.modelData.isToday
                               ? "#12141A"
                               : (dayCell.modelData.inMonth ? calView.dock.themeTextPrimary : calView.dock.themeTextSecondary)
                        opacity: dayCell.modelData.inMonth ? 1.0 : 0.38
                        font.pixelSize: 12
                        font.weight: dayCell.modelData.isToday ? Font.Bold : Font.Normal
                    }
                }
            }
        }

        // Rodapé: configurações de data e hora
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 30
            radius: 8
            color: dtMa.containsMouse ? calView.host.tileHoverColor : calView.host.tileBgColor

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
                    color: calView.dock.accentIdle
                }

                Text {
                    Layout.fillWidth: true
                    text: qsTr("Configurações de Data e Hora…")
                    color: calView.dock.themeTextPrimary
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
                    calView.backend.openSystemSettings("kcm_clock")
                    calView.host.closeHost()
                }
            }
        }
    }
}
