pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Popup Liquid Glass do Monitor de Hardware integrado (substitui Agildo Thermo dentro do DockTopBarPopupHost único).
Item {
    id: hwView

    required property var dock
    required property var host
    required property var backend

    readonly property var hw: hwView.backend ? hwView.backend.hardware : null

    readonly property real popupWidth: 328
    readonly property real popupHeight: Math.round(mainCol.implicitHeight + 24)

    function tempColor(celsius) {
        if (celsius >= 85) return "#FF5C5C"
        if (celsius >= 72) return "#F59E0B"
        return hwView.host.isLightTheme ? "#0284C7" : "#38BDF8"
    }

    function syncPopupPolling() {
        if (hwView.hw) {
            hwView.hw.popupOpen = Boolean(hwView.host && hwView.host.visible && hwView.host.activeView === "hardware")
        }
    }

    function onReopened() {
        hwView.syncPopupPolling()
        if (hwView.hw) {
            hwView.hw.refreshNow()
        }
    }

    Component.onCompleted: {
        hwView.syncPopupPolling()
        if (hwView.hw) {
            hwView.hw.refreshNow()
        }
    }

    Component.onDestruction: {
        if (hwView.hw) {
            hwView.hw.topProcessesExpanded = false
            hwView.hw.popupOpen = false
        }
    }

    Connections {
        target: hwView.host
        function onVisibleChanged() {
            if (!hwView.host.visible && hwView.hw) {
                hwView.hw.topProcessesExpanded = false
            }
            hwView.syncPopupPolling()
        }
        function onActiveViewChanged() { hwView.syncPopupPolling() }
    }

    ColumnLayout {
        id: mainCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 12
        spacing: 10

        // ─────── CABEÇALHO ───────
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Kirigami.Icon {
                source: "utilities-system-monitor-symbolic"
                implicitWidth: 16
                implicitHeight: 16
                isMask: true
                color: hwView.dock.accentFocus
                Layout.alignment: Qt.AlignVCenter
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                Text {
                    text: qsTr("Monitor de Hardware")
                    color: hwView.dock.themeTextPrimary
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                Text {
                    text: hwView.hw ? String(hwView.hw.cpuModelName || "") : ""
                    visible: text.length > 0
                    color: hwView.dock.themeTextSecondary
                    font.pixelSize: 10
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            Rectangle {
                implicitWidth: 26
                implicitHeight: 26
                radius: 8
                color: refreshMa.containsMouse ? hwView.host.tileHoverColor : hwView.host.tileBgColor
                border.color: hwView.host.panelBorderColor
                border.width: 1

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: "view-refresh-symbolic"
                    implicitWidth: 13
                    implicitHeight: 13
                    isMask: true
                    color: hwView.dock.themeTextPrimary
                }

                MouseArea {
                    id: refreshMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (hwView.hw) hwView.hw.refreshNow()
                }
            }
        }

        // ─────── GRELHA 2×2 DE MÉTRICAS ───────
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            rowSpacing: 8
            columnSpacing: 8

            // CPU
            MetricCard {
                title: qsTr("CPU")
                primaryValue: (hwView.hw && hwView.hw.hasCpuTemp)
                              ? (hwView.hw.cpuTempC + "°C")
                              : ((hwView.hw ? hwView.hw.cpuUsagePercent : 0) + "%")
                accentColor: (hwView.hw && hwView.hw.hasCpuTemp)
                             ? hwView.tempColor(hwView.hw.cpuTempC)
                             : hwView.dock.accentFocus
                subtitle: qsTr("Uso: %1%").arg(hwView.hw ? hwView.hw.cpuUsagePercent : 0)
                progress: (hwView.hw ? hwView.hw.cpuUsagePercent : 0) / 100.0
                showBar: true
                historyPoints: hwView.hw ? hwView.hw.cpuHistory : []
            }

            // GPU
            MetricCard {
                title: qsTr("GPU")
                primaryValue: (hwView.hw && hwView.hw.hasGpuTemp)
                              ? (hwView.hw.gpuTempC + "°C")
                              : (hwView.hw && hwView.hw.hasGpuUsage ? (hwView.hw.gpuUsagePercent + "%") : "--")
                accentColor: (hwView.hw && hwView.hw.hasGpuTemp)
                             ? hwView.tempColor(hwView.hw.gpuTempC)
                             : hwView.dock.accentFocus
                subtitle: {
                    if (!hwView.hw) return ""
                    const parts = []
                    if (hwView.hw.hasGpuUsage) parts.push(hwView.hw.gpuUsagePercent + "%")
                    if (hwView.hw.hasGpuVram) {
                        parts.push(hwView.hw.gpuVramUsedGb.toFixed(1) + "/" + hwView.hw.gpuVramTotalGb.toFixed(0) + "G")
                    } else if (hwView.hw.gpuHotspotTempC > 0) {
                        parts.push("Hot " + hwView.hw.gpuHotspotTempC + "°")
                    }
                    return parts.join(" · ")
                }
                progress: (hwView.hw && hwView.hw.hasGpuUsage)
                          ? (hwView.hw.gpuUsagePercent / 100.0)
                          : ((hwView.hw && hwView.hw.hasGpuVram && hwView.hw.gpuVramTotalGb > 0)
                             ? (hwView.hw.gpuVramUsedGb / hwView.hw.gpuVramTotalGb) : 0)
                showBar: Boolean(hwView.hw && (hwView.hw.hasGpuUsage || hwView.hw.hasGpuVram))
                historyPoints: hwView.hw ? hwView.hw.gpuHistory : []
            }

            // RAM
            MetricCard {
                title: qsTr("RAM")
                primaryValue: (hwView.hw ? hwView.hw.ramPercent : 0) + "%"
                accentColor: hwView.hw && hwView.hw.ramPercent >= 88
                             ? "#FF5C5C"
                             : hwView.dock.themeTextPrimary
                subtitle: hwView.hw
                          ? (hwView.hw.ramUsedGb.toFixed(1) + " / " + hwView.hw.ramTotalGb.toFixed(1) + " GB")
                          : ""
                progress: (hwView.hw ? hwView.hw.ramPercent : 0) / 100.0
                showBar: true
                historyPoints: hwView.hw ? hwView.hw.ramHistory : []
            }

            // REDE
            MetricCard {
                title: qsTr("Rede")
                primaryValue: hwView.hw ? String(hwView.hw.netRateText || "0B/s") : "0B/s"
                accentColor: hwView.host.isLightTheme ? "#16A34A" : "#4ADE80"
                subtitle: hwView.hw
                          ? ("↓ " + hwView.hw.netDownText + "  ↑ " + hwView.hw.netUpText)
                          : ""
                progress: 0
                showBar: false
                historyPoints: hwView.hw ? hwView.hw.netHistory : []
            }
        }

        // ─────── TOP 3 PROCESSOS (COLAPSÁVEL — LIDO SOMENTE QUANDO EXPANDIDO) ───────
        Rectangle {
            visible: Boolean(hwView.hw)
            Layout.fillWidth: true
            implicitHeight: Math.round(topProcCol.implicitHeight + 16)
            radius: 11
            color: hwView.host.tileBgColor
            border.color: hwView.host.panelBorderColor
            border.width: 1
            clip: true

            ColumnLayout {
                id: topProcCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                spacing: 5

                Item {
                    Layout.fillWidth: true
                    implicitHeight: 20

                    RowLayout {
                        anchors.fill: parent
                        spacing: 6

                        Kirigami.Icon {
                            source: "system-run-symbolic"
                            implicitWidth: 13
                            implicitHeight: 13
                            isMask: true
                            color: hwView.dock.themeTextSecondary
                        }

                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Top Processos (CPU / RAM)")
                            color: hwView.dock.themeTextPrimary
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }

                        Kirigami.Icon {
                            source: (hwView.hw && hwView.hw.topProcessesExpanded) ? "go-up-symbolic" : "go-down-symbolic"
                            implicitWidth: 11
                            implicitHeight: 11
                            isMask: true
                            color: (hwView.hw && hwView.hw.topProcessesExpanded) ? hwView.dock.accentFocus : hwView.dock.themeTextSecondary
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (hwView.hw) {
                                hwView.hw.topProcessesExpanded = !hwView.hw.topProcessesExpanded
                            }
                        }
                    }
                }

                Repeater {
                    model: (hwView.hw && hwView.hw.topProcessesExpanded) ? hwView.hw.topProcesses : []
                    delegate: RowLayout {
                        id: procRow
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            Layout.fillWidth: true
                            text: String(procRow.modelData.name || "")
                            color: hwView.dock.themeTextPrimary
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }

                        Text {
                            text: String(procRow.modelData.cpuText || "0.0%")
                            color: hwView.dock.accentFocus
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            font.features: ({ "tnum": 1 })
                        }

                        Text {
                            text: String(procRow.modelData.memText || "")
                            color: hwView.dock.themeTextSecondary
                            font.pixelSize: 10
                            font.features: ({ "tnum": 1 })
                            horizontalAlignment: Text.AlignRight
                            Layout.preferredWidth: 50
                        }
                    }
                }
            }
        }

        // ─────── FAIXA EXTRA (NVMe + GPU HOTSPOT) ───────
        Rectangle {
            visible: Boolean(hwView.hw && (hwView.hw.hasNvmeTemp || hwView.hw.gpuHotspotTempC > 0))
            Layout.fillWidth: true
            implicitHeight: 32
            radius: 10
            color: hwView.host.tileBgColor
            border.color: hwView.host.panelBorderColor
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 10

                Row {
                    visible: Boolean(hwView.hw && hwView.hw.hasNvmeTemp)
                    spacing: 5
                    Layout.alignment: Qt.AlignVCenter

                    Kirigami.Icon {
                        source: "drive-harddisk-solidstate-symbolic"
                        implicitWidth: 13
                        implicitHeight: 13
                        isMask: true
                        color: hwView.dock.themeTextSecondary
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: qsTr("NVMe: %1°C").arg(hwView.hw ? hwView.hw.nvmeTempC : 0)
                        color: hwView.dock.themeTextPrimary
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Item { Layout.fillWidth: true }

                Text {
                    visible: Boolean(hwView.hw && hwView.hw.gpuHotspotTempC > 0)
                    text: qsTr("GPU Hotspot: %1°C").arg(hwView.hw ? hwView.hw.gpuHotspotTempC : 0)
                    color: hwView.dock.themeTextSecondary
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    Layout.alignment: Qt.AlignVCenter
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: hwView.host.separatorColor
        }

        // ─────── ATALHOS RÁPIDOS ───────
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            QuickActionRow {
                visible: Boolean(hwView.hw && hwView.hw.hasAgildoMonitor)
                iconName: "speedometer-symbolic"
                label: qsTr("Abrir Agildo Monitor")
                onTriggered: {
                    if (hwView.hw) hwView.hw.launchTool("agildomonitor")
                    hwView.host.closeHost()
                }
            }

            QuickActionRow {
                iconName: "utilities-system-monitor-symbolic"
                label: qsTr("Abrir Monitor do Sistema")
                onTriggered: {
                    if (hwView.hw) hwView.hw.launchTool("systemmonitor")
                    hwView.host.closeHost()
                }
            }

            QuickActionRow {
                visible: Boolean(hwView.hw && hwView.hw.hasAgildoSpecs)
                iconName: "computer-symbolic"
                label: qsTr("Abrir Agildo Specs")
                onTriggered: {
                    if (hwView.hw) hwView.hw.launchTool("agildospecs")
                    hwView.host.closeHost()
                }
            }

            QuickActionRow {
                visible: Boolean(hwView.hw && hwView.hw.hasAgildoCheats)
                iconName: "accessories-text-editor-symbolic"
                label: qsTr("Abrir Agildo Cheats")
                onTriggered: {
                    if (hwView.hw) hwView.hw.launchTool("agildocheats")
                    hwView.host.closeHost()
                }
            }
        }
    }

    component MetricCard: Rectangle {
        id: card
        required property string title
        required property string primaryValue
        required property color accentColor
        property string subtitle: ""
        property real progress: 0
        property bool showBar: false
        property var historyPoints: []

        Layout.fillWidth: true
        implicitHeight: showBar ? 88 : 74
        radius: 12
        color: hwView.host.tileBgColor
        border.color: hwView.host.panelBorderColor
        border.width: 1
        clip: true

        // Mini gráfico sparkline posicionado ACIMA da barra de progresso (sem cruzar a barra!)
        Canvas {
            id: sparkCanvas
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.bottomMargin: card.showBar ? 18 : 2
            height: card.showBar ? 22 : 28
            visible: card.historyPoints && card.historyPoints.length >= 2
            opacity: 0.78
            readonly property var pts: card.historyPoints
            readonly property color lineClr: card.accentColor
            onPtsChanged: if (visible) requestPaint()
            onLineClrChanged: if (visible) requestPaint()
            onWidthChanged: if (visible) requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                const data = sparkCanvas.pts
                if (!data || data.length < 2 || width <= 4 || height <= 4) return
                const n = data.length
                const stepX = width / (n - 1)
                const topPad = 3
                const usableH = height - topPad - 2
                ctx.beginPath()
                for (let i = 0; i < n; ++i) {
                    const px = i * stepX
                    const py = topPad + (1.0 - Math.max(0.0, Math.min(1.0, Number(data[i])))) * usableH
                    if (i === 0) ctx.moveTo(px, py)
                    else ctx.lineTo(px, py)
                }
                ctx.lineTo(width, height)
                ctx.lineTo(0, height)
                ctx.closePath()
                const grad = ctx.createLinearGradient(0, 0, 0, height)
                grad.addColorStop(0.0, Qt.rgba(sparkCanvas.lineClr.r, sparkCanvas.lineClr.g, sparkCanvas.lineClr.b, 0.24))
                grad.addColorStop(1.0, Qt.rgba(sparkCanvas.lineClr.r, sparkCanvas.lineClr.g, sparkCanvas.lineClr.b, 0.01))
                ctx.fillStyle = grad
                ctx.fill()

                ctx.beginPath()
                for (let j = 0; j < n; ++j) {
                    const lx = j * stepX
                    const ly = topPad + (1.0 - Math.max(0.0, Math.min(1.0, Number(data[j])))) * usableH
                    if (j === 0) ctx.moveTo(lx, ly)
                    else ctx.lineTo(lx, ly)
                }
                ctx.strokeStyle = Qt.rgba(sparkCanvas.lineClr.r, sparkCanvas.lineClr.g, sparkCanvas.lineClr.b, 0.65)
                ctx.lineWidth = 1.4
                ctx.stroke()
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 9
            spacing: 4

            RowLayout {
                Layout.fillWidth: true

                Text {
                    text: card.title
                    color: hwView.dock.themeTextSecondary
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    Layout.fillWidth: true
                }

                Text {
                    text: card.primaryValue
                    color: card.accentColor
                    font.pixelSize: 16
                    font.weight: Font.Bold
                    font.features: ({ "tnum": 1 })
                }
            }

            Text {
                Layout.fillWidth: true
                text: card.subtitle
                color: hwView.dock.themeTextSecondary
                font.pixelSize: 10
                elide: Text.ElideRight
            }

            Item { Layout.fillHeight: true }

            Rectangle {
                visible: card.showBar
                Layout.fillWidth: true
                implicitHeight: 5
                radius: 2.5
                color: hwView.host.trackBgColor

                Rectangle {
                    width: Math.max(4, Math.round(parent.width * Math.max(0, Math.min(1, card.progress))))
                    height: parent.height
                    radius: parent.radius
                    color: card.accentColor
                    Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                }
            }
        }
    }

    component QuickActionRow: Rectangle {
        id: actRow
        required property string iconName
        required property string label
        signal triggered()

        Layout.fillWidth: true
        implicitHeight: 30
        radius: 8
        color: actMa.containsMouse ? hwView.host.tileHoverColor : "transparent"

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: 8

            Kirigami.Icon {
                source: actRow.iconName
                implicitWidth: 14
                implicitHeight: 14
                isMask: true
                color: hwView.dock.themeTextSecondary
                Layout.alignment: Qt.AlignVCenter
            }

            Text {
                Layout.fillWidth: true
                text: actRow.label
                color: hwView.dock.themeTextPrimary
                font.pixelSize: 12
                font.weight: Font.Medium
                elide: Text.ElideRight
                Layout.alignment: Qt.AlignVCenter
            }

            Kirigami.Icon {
                source: "go-next-context-symbolic"
                implicitWidth: 11
                implicitHeight: 11
                isMask: true
                color: hwView.dock.themeTextSecondary
                Layout.alignment: Qt.AlignVCenter
            }
        }

        MouseArea {
            id: actMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: actRow.triggered()
        }
    }
}
