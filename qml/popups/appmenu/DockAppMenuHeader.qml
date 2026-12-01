import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import QtQuick.Window

// Cabeçalho de busca inline e barra compacta de categorias (estilo macOS Tahoe).
ColumnLayout {
    id: headerRoot

    required property var appMenuWin
    required property var dock

    spacing: 0

    function clearSearch() {
        searchInput.text = ""
    }

    function focusSearch() {
        searchInput.forceActiveFocus()
    }

    // 1. CABEÇALHO INLINE MACOS TAHOE: [A] Aplicativos (busca direta!) ........ (•••)
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.round(46 * dock.liveScaleFactor)

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Math.round(16 * dock.liveScaleFactor)
            anchors.rightMargin: Math.round(14 * dock.liveScaleFactor)
            spacing: Math.round(9 * dock.liveScaleFactor)

            // Glifo "A" do Aplicativos do macOS Tahoe
            Image {
                readonly property int glyphSrcPx: Math.max(16, Math.round(20 * dock.liveScaleFactor * Screen.devicePixelRatio))
                source: "qrc:/icons/tahoe-apps-glyph.svg"
                sourceSize: Qt.size(glyphSrcPx, glyphSrcPx)
                Layout.preferredWidth: Math.round(19 * dock.liveScaleFactor)
                Layout.preferredHeight: Math.round(19 * dock.liveScaleFactor)
                smooth: true
                opacity: appMenuWin.isLightTheme ? 0.80 : 0.94
                // Em tema claro usa o ícone padrão com tinta escura; em tema escuro usa o SVG branco nítido
                visible: !appMenuWin.isLightTheme
            }
            Kirigami.Icon {
                source: "applications-all"
                implicitWidth: Math.round(19 * dock.liveScaleFactor)
                implicitHeight: implicitWidth
                isMask: true
                color: appMenuWin.menuTextPrimary
                visible: appMenuWin.isLightTheme
            }

            // Campo de busca inline sem caixa (mostra "Aplicativos" quando vazio, digita direto!)
            TextInput {
                id: searchInput
                Layout.fillWidth: true
                text: appMenuWin.searchText
                onTextChanged: appMenuWin.searchText = text
                color: appMenuWin.menuTextPrimary
                font.pixelSize: Math.round(17 * dock.liveScaleFactor)
                font.weight: Font.Medium
                selectByMouse: true
                clip: true

                Keys.onReturnPressed: (event) => { appMenuWin.launchSelectedApp(); event.accepted = true }
                Keys.onEnterPressed: (event) => { appMenuWin.launchSelectedApp(); event.accepted = true }
                Keys.onDownPressed: (event) => {
                    appMenuWin.moveSelection(appMenuWin.viewMode === "list" ? 1 : appMenuWin.gridDynamicCols)
                    event.accepted = true
                }
                Keys.onUpPressed: (event) => {
                    appMenuWin.moveSelection(appMenuWin.viewMode === "list" ? -1 : -appMenuWin.gridDynamicCols)
                    event.accepted = true
                }
                Keys.onRightPressed: (event) => {
                    if (appMenuWin.viewMode === "grid" && (cursorPosition === text.length || appMenuWin.keyboardIndex >= 0)) {
                        appMenuWin.moveSelection(1)
                        event.accepted = true
                    }
                }
                Keys.onLeftPressed: (event) => {
                    if (appMenuWin.viewMode === "grid" && (cursorPosition === 0 || appMenuWin.keyboardIndex >= 0)) {
                        appMenuWin.moveSelection(-1)
                        event.accepted = true
                    }
                }
                Keys.onTabPressed: (event) => { appMenuWin.cycleCategory(1); event.accepted = true }
                Keys.onBacktabPressed: (event) => { appMenuWin.cycleCategory(-1); event.accepted = true }
                Keys.onEscapePressed: (event) => {
                    if (appMenuWin.optionsMenuOpen) {
                        appMenuWin.optionsMenuOpen = false
                    } else if (text.length > 0) {
                        text = ""
                    } else if (appMenuWin.selectedCategory !== "all") {
                        appMenuWin.selectedCategory = "all"
                    } else {
                        appMenuWin.closeMenu()
                    }
                    event.accepted = true
                }

                Text {
                    text: qsTr("Aplicativos")
                    color: appMenuWin.menuTextPrimary
                    opacity: 0.94
                    font: searchInput.font
                    visible: searchInput.text.length === 0
                }
            }

            // Botão limpar busca (só aparece enquanto há texto digitado)
            Rectangle {
                visible: searchInput.text.length > 0
                implicitWidth: Math.round(19 * dock.liveScaleFactor)
                implicitHeight: implicitWidth
                radius: implicitWidth / 2
                color: clearMa.containsMouse ? appMenuWin.menuPillHover : appMenuWin.menuPillBg

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: "edit-clear"
                    implicitWidth: Math.round(11 * dock.liveScaleFactor)
                    implicitHeight: implicitWidth
                    isMask: true
                    color: appMenuWin.menuTextSecondary
                }

                MouseArea {
                    id: clearMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: searchInput.text = ""
                }
            }

            // Botão circular "•••" idêntico ao canto superior direito do macOS Tahoe
            Rectangle {
                id: optionsCircleBtn
                implicitWidth: Math.round(22 * dock.liveScaleFactor)
                implicitHeight: implicitWidth
                radius: implicitWidth / 2
                color: (appMenuWin.optionsMenuOpen || optMa.containsMouse)
                       ? appMenuWin.menuPillHover
                       : "transparent"
                border.color: appMenuWin.isLightTheme
                              ? Qt.rgba(0, 0, 0, 0.45)
                              : Qt.rgba(1, 1, 1, 0.78)
                border.width: Math.max(1.2, 1.4 * dock.liveScaleFactor)

                Row {
                    anchors.centerIn: parent
                    spacing: Math.max(2, Math.round(2.4 * dock.liveScaleFactor))

                    Repeater {
                        model: 3
                        delegate: Rectangle {
                            width: Math.max(2, Math.round(2.4 * dock.liveScaleFactor))
                            height: width
                            radius: width / 2
                            color: appMenuWin.menuTextPrimary
                            opacity: 0.90
                        }
                    }
                }

                MouseArea {
                    id: optMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: appMenuWin.optionsMenuOpen = !appMenuWin.optionsMenuOpen
                }
            }
        }
    }

    // Divisória fina horizontal abaixo do cabeçalho (edge-to-edge como no Tahoe)
    Rectangle {
        Layout.fillWidth: true
        height: 1
        color: appMenuWin.menuDivider
    }

    // 2. BARRA COMPACTA DAS 7 CATEGORIAS DO MACOS TAHOE
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.round(44 * dock.liveScaleFactor)

        Flickable {
            id: categoriesFlick
            anchors.fill: parent
            anchors.leftMargin: Math.round(14 * dock.liveScaleFactor)
            anchors.rightMargin: Math.round(14 * dock.liveScaleFactor)
            contentWidth: catRow.implicitWidth
            contentHeight: height
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: function(evento) {
                    if (categoriesFlick.contentWidth <= categoriesFlick.width) return
                    var delta = evento.pixelDelta.x !== 0 ? evento.pixelDelta.x
                              : (evento.pixelDelta.y !== 0 ? evento.pixelDelta.y
                              : (evento.angleDelta.x !== 0 ? (evento.angleDelta.x / 120) * 70
                              : (evento.angleDelta.y / 120) * 70))
                    if (delta === 0) return
                    var maxX = Math.max(0, categoriesFlick.contentWidth - categoriesFlick.width)
                    categoriesFlick.contentX = Math.max(0, Math.min(maxX, categoriesFlick.contentX - delta))
                    evento.accepted = true
                }
            }

            Row {
                id: catRow
                anchors.verticalCenter: parent.verticalCenter
                x: Math.max(0, (categoriesFlick.width - implicitWidth) * 0.5)
                spacing: Math.round(6 * dock.liveScaleFactor)

                Repeater {
                    model: appMenuWin.tahoeCategories

                    delegate: Rectangle {
                        id: catPill
                        required property var modelData
                        readonly property bool active: appMenuWin.selectedCategory === modelData.id

                        implicitWidth: catLbl.implicitWidth + Math.round(20 * dock.liveScaleFactor)
                        height: Math.round(28 * dock.liveScaleFactor)
                        radius: height / 2
                        color: active
                               ? appMenuWin.menuPillActiveBg
                               : (catMa.containsMouse ? appMenuWin.menuPillHover : appMenuWin.menuPillBg)
                        border.color: active ? "transparent" : Qt.rgba(1, 1, 1, appMenuWin.isLightTheme ? 0.0 : 0.08)
                        border.width: 1
                        Behavior on color { ColorAnimation { duration: 110 } }

                        Text {
                            id: catLbl
                            anchors.centerIn: parent
                            text: catPill.modelData.label
                            color: catPill.active ? appMenuWin.menuPillActiveText : appMenuWin.menuTextPrimary
                            font.pixelSize: Math.round(14 * dock.liveScaleFactor)
                            font.weight: catPill.active ? Font.DemiBold : Font.Medium
                        }

                        MouseArea {
                            id: catMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                // Clicar na categoria ativa desmarca e volta a mostrar todos (igual ao Tahoe)
                                appMenuWin.selectedCategory = catPill.active ? "all" : catPill.modelData.id
                                searchInput.text = ""
                            }
                        }
                    }
                }
            }
        }
    }

    // Banner discreto somente quando o utilizador abre "Aplicativos Ocultos" pelo menu •••
    Rectangle {
        visible: appMenuWin.selectedCategory === "hidden"
        Layout.fillWidth: true
        Layout.leftMargin: Math.round(14 * dock.liveScaleFactor)
        Layout.rightMargin: Math.round(14 * dock.liveScaleFactor)
        Layout.bottomMargin: Math.round(6 * dock.liveScaleFactor)
        implicitHeight: Math.round(30 * dock.liveScaleFactor)
        radius: Math.round(10 * dock.liveScaleFactor)
        color: appMenuWin.menuPillBg

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10 * dock.liveScaleFactor
            anchors.rightMargin: 8 * dock.liveScaleFactor
            spacing: 8

            Text {
                text: qsTr("Aplicativos ocultos (%1)").arg(appMenuWin.hiddenAppsCount)
                color: appMenuWin.menuTextPrimary
                font.pixelSize: 11.5 * dock.liveScaleFactor
                font.weight: Font.Medium
                Layout.fillWidth: true
            }

            Rectangle {
                visible: appMenuWin.hiddenAppsCount > 0
                implicitWidth: restoreAllLbl.implicitWidth + 14
                implicitHeight: Math.round(20 * dock.liveScaleFactor)
                radius: implicitHeight / 2
                color: restoreAllMa.containsMouse ? Qt.rgba(0.2, 0.75, 0.4, 0.35) : Qt.rgba(1, 1, 1, 0.12)

                Text {
                    id: restoreAllLbl
                    anchors.centerIn: parent
                    text: qsTr("Restaurar Todos")
                    color: "#66FF88"
                    font.pixelSize: 10.5 * dock.liveScaleFactor
                    font.bold: true
                }
                MouseArea {
                    id: restoreAllMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: appMenuWin.restoreAllHiddenApps()
                }
            }

            Rectangle {
                implicitWidth: backAllLbl.implicitWidth + 14
                implicitHeight: Math.round(20 * dock.liveScaleFactor)
                radius: implicitHeight / 2
                color: backAllMa.containsMouse ? appMenuWin.menuPillHover : Qt.rgba(1, 1, 1, 0.12)

                Text {
                    id: backAllLbl
                    anchors.centerIn: parent
                    text: qsTr("Voltar")
                    color: appMenuWin.menuTextPrimary
                    font.pixelSize: 10.5 * dock.liveScaleFactor
                    font.weight: Font.DemiBold
                }
                MouseArea {
                    id: backAllMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: appMenuWin.selectedCategory = "all"
                }
            }
        }
    }
}
