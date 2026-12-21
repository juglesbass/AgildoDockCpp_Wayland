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

    readonly property real popupWidth: calView.host.sp(296)
    readonly property real popupHeight: Math.round(calCol.implicitHeight + calView.host.sp(24))

    function onReopened() {
        calView.jumpToday()
        if (calView.backend && calView.dock.liveTopBarShowWeather) {
            calView.backend.refreshWeather(false)
        }
    }

    function syncClockLabels(now) {
        const loc = Qt.locale()
        const fmtMode = calView.dock.liveTopBarClockFormat
        const use12h = (fmtMode === 2) || (fmtMode === 0 && /[aA]/.test(loc.timeFormat(Locale.ShortFormat)))
        const timePattern = use12h
            ? (calView.dock.liveTopBarShowSeconds ? "h:mm:ss AP" : "h:mm AP")
            : (calView.dock.liveTopBarShowSeconds ? "HH:mm:ss" : "HH:mm")
        calView.liveTimeText = now.toLocaleTimeString(loc, timePattern)
        const fullDate = now.toLocaleDateString(loc, Locale.LongFormat)
        calView.liveDateText = fullDate.length > 0 ? (fullDate.charAt(0).toUpperCase() + fullDate.slice(1)) : ""
    }

    function updateLiveClock() {
        const now = new Date()
        calView.syncClockLabels(now)
        const dayKey = now.getFullYear() + "-" + now.getMonth() + "-" + now.getDate()
        if (dayKey !== calView.lastBuiltDayKey) {
            calView.rebuildCalendar()
        }
    }

    function rebuildCalendar() {
        const now = new Date()
        calView.syncClockLabels(now)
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

    Component.onCompleted: {
        calView.jumpToday()
        if (calView.backend && calView.dock.liveTopBarShowWeather) {
            calView.backend.refreshWeather(false)
        }
    }

    Timer {
        interval: calView.dock.liveTopBarShowSeconds ? 1000 : 10000
        running: calView.host.visible
        repeat: true
        onTriggered: calView.updateLiveClock()
    }

    Connections {
        target: calView.dock
        function onLiveTopBarClockFormatChanged() { calView.updateLiveClock() }
        function onLiveTopBarShowSecondsChanged() { calView.updateLiveClock() }
    }

    ColumnLayout {
        id: calCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: calView.host.sp(12)
        spacing: calView.host.sp(10)

        // Cabeçalho relógio + data completa
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                text: calView.liveTimeText
                color: calView.dock.themeTextPrimary
                font.pixelSize: calView.host.sp(28)
                font.weight: Font.Light
            }

            Text {
                text: calView.liveDateText
                color: calView.dock.accentFocus
                font.pixelSize: calView.host.sp(13)
                font.weight: Font.Medium
            }
        }

        // ─────── CARTÃO DE CLIMA (OPEN-METEO ASSÍNCRONO) ───────
        Rectangle {
            id: weatherCard
            visible: calView.dock.liveTopBarShowWeather && Boolean(calView.backend)
            Layout.fillWidth: true
            implicitHeight: calView.host.sp(54)
            radius: calView.host.sp(12)
            color: weatherCardMa.containsMouse ? calView.host.tileHoverColor : calView.host.tileBgColor
            border.color: weatherCardMa.containsMouse ? calView.dock.accentFocus : calView.host.panelBorderColor
            border.width: 1

            Behavior on color { ColorAnimation { duration: 100 } }

            MouseArea {
                id: weatherCardMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: if (calView.backend) calView.backend.refreshWeather(true)
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: calView.host.sp(10)
                anchors.rightMargin: calView.host.sp(8)
                spacing: calView.host.sp(9)

                Kirigami.Icon {
                    source: calView.backend && calView.backend.weatherLoaded
                            ? String(calView.backend.weatherIconName || "weather-clear-symbolic")
                            : "weather-few-clouds-symbolic"
                    implicitWidth: calView.host.sp(26)
                    implicitHeight: calView.host.sp(26)
                    isMask: true
                    color: calView.dock.accentFocus
                    Layout.alignment: Qt.AlignVCenter
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Layout.alignment: Qt.AlignVCenter

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: calView.host.sp(6)

                        Text {
                            text: (calView.backend && calView.backend.weatherLoaded)
                                  ? (calView.backend.weatherTempC + "°C")
                                  : (calView.backend && calView.backend.weatherLoading ? qsTr("Carregando…") : "--°C")
                            color: calView.dock.themeTextPrimary
                            font.pixelSize: calView.host.sp(15)
                            font.weight: Font.Bold
                        }

                        Text {
                            Layout.fillWidth: true
                            text: (calView.backend && calView.backend.weatherLoaded)
                                  ? String(calView.backend.weatherCondition || "")
                                  : qsTr("Previsão do Tempo")
                            color: calView.dock.themeTextSecondary
                            font.pixelSize: calView.host.sp(11)
                            elide: Text.ElideRight
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: {
                            if (!calView.backend || !calView.backend.weatherLoaded) {
                                return qsTr("Clique para atualizar clima local")
                            }
                            const city = String(calView.backend.weatherCity || "")
                            const range = "↓" + calView.backend.weatherMinC + "°  ↑" + calView.backend.weatherMaxC + "°"
                            return city.length > 0 ? (city + " · " + range) : range
                        }
                        color: calView.dock.themeTextSecondary
                        font.pixelSize: calView.host.sp(10)
                        elide: Text.ElideRight
                    }
                }

                Rectangle {
                    implicitWidth: calView.host.sp(24)
                    implicitHeight: calView.host.sp(24)
                    radius: calView.host.sp(7)
                    color: weatherCardMa.containsMouse ? calView.host.tileHoverColor : "transparent"
                    Layout.alignment: Qt.AlignVCenter

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        source: "view-refresh-symbolic"
                        implicitWidth: calView.host.sp(12)
                        implicitHeight: calView.host.sp(12)
                        isMask: true
                        color: weatherCardMa.containsMouse ? calView.dock.accentFocus : calView.dock.themeTextSecondary
                    }
                }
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
            spacing: calView.host.sp(6)

            Text {
                Layout.fillWidth: true
                text: calView.monthHeaderLabel()
                color: calView.dock.themeTextPrimary
                font.pixelSize: calView.host.sp(13)
                font.weight: Font.DemiBold
            }

            Rectangle {
                implicitWidth: todayLbl.implicitWidth + calView.host.sp(12)
                implicitHeight: calView.host.sp(22)
                radius: calView.host.sp(6)
                color: todayMa.containsMouse ? calView.host.tileHoverColor : calView.host.tileBgColor
                Text {
                    id: todayLbl
                    anchors.centerIn: parent
                    text: qsTr("Hoje")
                    color: calView.dock.themeTextSecondary
                    font.pixelSize: calView.host.sp(11)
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
                implicitWidth: calView.host.sp(24)
                implicitHeight: calView.host.sp(24)
                radius: calView.host.sp(6)
                color: prevMa.containsMouse ? calView.host.tileHoverColor : calView.host.tileBgColor
                Text { anchors.centerIn: parent; text: "‹"; color: calView.dock.themeTextPrimary; font.pixelSize: calView.host.sp(15) }
                MouseArea {
                    id: prevMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: calView.changeMonth(-1)
                }
            }

            Rectangle {
                implicitWidth: calView.host.sp(24)
                implicitHeight: calView.host.sp(24)
                radius: calView.host.sp(6)
                color: nextMa.containsMouse ? calView.host.tileHoverColor : calView.host.tileBgColor
                Text { anchors.centerIn: parent; text: "›"; color: calView.dock.themeTextPrimary; font.pixelSize: calView.host.sp(15) }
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
            rowSpacing: calView.host.sp(4)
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
                    font.pixelSize: calView.host.sp(11)
                    font.weight: Font.DemiBold
                }
            }

            Repeater {
                model: calView.calendarCells
                delegate: Rectangle {
                    id: dayCell
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: calView.host.sp(28)
                    radius: calView.host.sp(8)
                    color: dayCell.modelData.isToday ? calView.dock.accentFocus : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: String(dayCell.modelData.day)
                        color: dayCell.modelData.isToday
                               ? "#12141A"
                               : (dayCell.modelData.inMonth ? calView.dock.themeTextPrimary : calView.dock.themeTextSecondary)
                        opacity: dayCell.modelData.inMonth ? 1.0 : 0.38
                        font.pixelSize: calView.host.sp(12)
                        font.weight: dayCell.modelData.isToday ? Font.Bold : Font.Normal
                    }
                }
            }
        }

        // ─────── CARTÃO DE MODO FOCO / POMODORO ───────
        Rectangle {
            visible: Boolean(calView.backend)
            Layout.fillWidth: true
            implicitHeight: Math.round(focusCol.implicitHeight + calView.host.sp(16))
            radius: calView.host.sp(12)
            color: calView.host.tileBgColor
            border.color: (calView.backend && calView.backend.focusRunning)
                          ? Qt.rgba(calView.dock.accentFocus.r, calView.dock.accentFocus.g, calView.dock.accentFocus.b, 0.40)
                          : calView.host.panelBorderColor
            border.width: 1

            ColumnLayout {
                id: focusCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: calView.host.sp(8)
                spacing: calView.host.sp(6)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: calView.host.sp(6)

                    Kirigami.Icon {
                        source: "chronometer-symbolic"
                        implicitWidth: calView.host.sp(14)
                        implicitHeight: calView.host.sp(14)
                        isMask: true
                        color: (calView.backend && calView.backend.focusRunning) ? calView.dock.accentFocus : calView.dock.themeTextSecondary
                    }

                    Text {
                        Layout.fillWidth: true
                        text: (calView.backend && calView.backend.focusRunning)
                              ? (calView.backend.focusPaused ? qsTr("Foco (Pausado)") : qsTr("Foco Ativo"))
                              : qsTr("Modo Foco / Pomodoro")
                        color: calView.dock.themeTextPrimary
                        font.pixelSize: calView.host.sp(12)
                        font.weight: Font.DemiBold
                    }

                    Text {
                        visible: Boolean(calView.backend && calView.backend.focusRunning)
                        text: calView.backend ? String(calView.backend.focusTimeText || "00:00") : ""
                        color: calView.dock.accentFocus
                        font.pixelSize: calView.host.sp(13)
                        font.weight: Font.Bold
                    }
                }

                // Presets quando inativo
                RowLayout {
                    visible: !(calView.backend && calView.backend.focusRunning)
                    Layout.fillWidth: true
                    spacing: calView.host.sp(6)

                    Repeater {
                        model: [15, 25, 45]
                        delegate: Rectangle {
                            id: presetPill
                            required property int modelData
                            Layout.fillWidth: true
                            implicitHeight: calView.host.sp(26)
                            radius: calView.host.sp(7)
                            color: presetMa.containsMouse ? calView.host.tileHoverColor : calView.host.trackBgColor

                            Text {
                                anchors.centerIn: parent
                                text: qsTr("%1 min").arg(presetPill.modelData)
                                color: calView.dock.themeTextPrimary
                                font.pixelSize: calView.host.sp(11)
                                font.weight: Font.Medium
                            }

                            MouseArea {
                                id: presetMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (calView.backend) calView.backend.startFocusTimer(presetPill.modelData, true)
                            }
                        }
                    }
                }

                // Controles quando ativo
                ColumnLayout {
                    visible: Boolean(calView.backend && calView.backend.focusRunning)
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 5
                        radius: 2.5
                        color: calView.host.trackBgColor

                        Rectangle {
                            readonly property real frac: (calView.backend && calView.backend.focusDurationSec > 0)
                                ? Math.max(0, Math.min(1, calView.backend.focusRemainingSec / calView.backend.focusDurationSec))
                                : 0
                            width: Math.round(parent.width * frac)
                            height: parent.height
                            radius: parent.radius
                            color: calView.dock.accentFocus
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: calView.host.sp(6)

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: calView.host.sp(26)
                            radius: calView.host.sp(7)
                            color: pauseMa.containsMouse ? calView.host.tileHoverColor : calView.host.trackBgColor

                            Text {
                                anchors.centerIn: parent
                                text: (calView.backend && calView.backend.focusPaused) ? qsTr("Retomar") : qsTr("Pausar")
                                color: calView.dock.themeTextPrimary
                                font.pixelSize: calView.host.sp(11)
                                font.weight: Font.DemiBold
                            }

                            MouseArea {
                                id: pauseMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (calView.backend) calView.backend.togglePauseFocusTimer()
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: calView.host.sp(26)
                            radius: calView.host.sp(7)
                            color: stopMa.containsMouse ? calView.host.dangerHoverBg : calView.host.trackBgColor

                            Text {
                                anchors.centerIn: parent
                                text: qsTr("Parar")
                                color: stopMa.containsMouse ? calView.host.dangerColor : calView.dock.themeTextPrimary
                                font.pixelSize: calView.host.sp(11)
                                font.weight: Font.DemiBold
                            }

                            MouseArea {
                                id: stopMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (calView.backend) calView.backend.stopFocusTimer()
                            }
                        }
                    }
                }
            }
        }

        // Rodapé: configurações de data e hora
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: calView.host.sp(30)
            radius: calView.host.sp(8)
            color: dtMa.containsMouse ? calView.host.tileHoverColor : calView.host.tileBgColor

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: calView.host.sp(10)
                anchors.rightMargin: calView.host.sp(10)
                spacing: calView.host.sp(8)

                Kirigami.Icon {
                    source: "preferences-system-time-symbolic"
                    implicitWidth: calView.host.sp(14)
                    implicitHeight: calView.host.sp(14)
                    isMask: true
                    color: calView.dock.accentIdle
                }

                Text {
                    Layout.fillWidth: true
                    text: qsTr("Configurações de Data e Hora…")
                    color: calView.dock.themeTextPrimary
                    font.pixelSize: calView.host.sp(12)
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
