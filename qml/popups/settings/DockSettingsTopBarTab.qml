import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

ColumnLayout {

    required property var settingsWin
    required property var dock

    function commitPendingEdits() {
        if (typeof weatherCityField !== "undefined" && weatherCityField) {
            dock.liveTopBarWeatherCity = weatherCityField.text.trim()
        }
    }
    visible: settingsWin.searching
             ? settingsWin.cardMatch("barra superior topbar menu global appmenu bandeja tray relogio calendario midia workspaces classica flutuante ilha ilhas hyprland notch wallpaper cor fundo bordas altura opacidade tela cheia fullscreen maximizada maximizar ocultar painel kde busca spotlight krunner sino notificacoes contraste adaptativo papel de parede atraso topo gestos captura tela luz noturna hardware monitor thermo cpu gpu ram rede temperatura osd volume brilho clima tempo previsao foco pomodoro zona exclusiva folga respiro espaco tema temas paleta tahoe cristal obsidiana oled cyber neon aurora boreal catppuccin tokyo night ambar ouro rubi gelo claro")
             : settingsWin.activeTab === 3
    Layout.fillWidth: true
    spacing: 16

    // ATIVAÇÃO E ESTILO VISUAL
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: tbStyleCol.implicitHeight + 24
        visible: settingsWin.cardMatch("barra superior topbar formato classica flutuante ilha ilhas hyprland notch wallpaper cor papel de parede fundo bordas relogio altura opacidade vidro ativar zona exclusiva folga respiro espaco tema temas paleta tahoe cristal obsidiana oled cyber neon aurora boreal catppuccin tokyo night ambar ouro rubi gelo claro")
        color: settingsWin.uiCardBg
        radius: settingsWin.uiCardRadius
        border.color: settingsWin.uiCardBorder

        ColumnLayout {
            id: tbStyleCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Label {
                        text: qsTr("Barra Superior AgildoDock")
                        font.weight: Font.DemiBold
                        font.pixelSize: settingsWin.fsTitle
                        color: settingsWin.uiTextPrimary
                    }
                    SettingsSectionHint {
                        text: qsTr("Substitui o painel superior do KDE por uma barra integrada em Vidro Líquido com Menu Global, Bandeja do Sistema, Centro de Controle e Calendário.")
                    }
                }
                Switch {
                    checked: dock.liveTopBarEnabled
                    onToggled: dock.liveTopBarEnabled = checked
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                enabled: dock.liveTopBarEnabled
                opacity: enabled ? 1.0 : 0.48
                spacing: 10

                Label {
                    text: qsTr("Formato da barra")
                    font.weight: Font.DemiBold
                    font.pixelSize: settingsWin.fsBody
                    color: settingsWin.uiTextPrimary
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 8
                    rowSpacing: 8

                    SettingsSegmentedButton {
                        labelText: qsTr("Clássica (macOS Full-Width)")
                        selected: dock.liveTopBarStyle === 0
                        onClicked: dock.liveTopBarStyle = 0
                    }
                    SettingsSegmentedButton {
                        labelText: qsTr("Flutuante (Barra Única)")
                        selected: dock.liveTopBarStyle === 1
                        onClicked: dock.liveTopBarStyle = 1
                    }
                    SettingsSegmentedButton {
                        labelText: qsTr("Ilhas (Liquid Glass)")
                        selected: dock.liveTopBarStyle === 2
                        onClicked: dock.liveTopBarStyle = 2
                    }
                    SettingsSegmentedButton {
                        labelText: qsTr("Hyprland (Notch)")
                        selected: dock.liveTopBarStyle === 3
                        onClicked: dock.liveTopBarStyle = 3
                    }
                }

                CheckBox {
                    visible: dock.liveTopBarStyle === 3
                    text: qsTr("Puxar cor do wallpaper no fundo e bordas do estilo Hyprland (doca e barra superior)")
                    checked: dock.liveHyprWallpaperTint
                    onToggled: dock.liveHyprWallpaperTint = checked
                    palette.text: settingsWin.uiTextPrimary
                }

                Label {
                    text: qsTr("Tema visual da barra superior")
                    font.weight: Font.DemiBold
                    font.pixelSize: settingsWin.fsBody
                    color: settingsWin.uiTextPrimary
                    Layout.topMargin: 2
                }
                SettingsSectionHint {
                    text: qsTr("Escolha uma paleta própria para a barra superior e seus popups, ou acompanhe automaticamente o tema da doca.")
                }

                GridLayout {
                    id: tbThemeGrid
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 8
                    rowSpacing: 8

                    Repeater {
                        model: DockTheme.topBarThemes()

                        Rectangle {
                            id: tbThemeCard
                            required property var modelData
                            readonly property bool isSelected: dock.liveTopBarTheme === modelData.id

                            Layout.fillWidth: true
                            implicitHeight: 58
                            radius: settingsWin.radiusMd
                            color: isSelected
                                   ? Qt.rgba(settingsWin.uiAccent.r, settingsWin.uiAccent.g, settingsWin.uiAccent.b, 0.16)
                                   : (tbThemeMa.containsMouse
                                      ? (settingsWin.settingsDark ? "#252B37" : "#E5E7EB")
                                      : (settingsWin.settingsDark ? "#181C24" : "#F3F4F6"))
                            border.width: isSelected ? 1.5 : 1
                            border.color: isSelected ? settingsWin.uiAccent : settingsWin.uiCardBorder
                            Behavior on color { ColorAnimation { duration: 110 } }

                            activeFocusOnTab: true
                            Keys.onSpacePressed: dock.liveTopBarTheme = tbThemeCard.modelData.id
                            Keys.onReturnPressed: dock.liveTopBarTheme = tbThemeCard.modelData.id
                            Keys.onEnterPressed: dock.liveTopBarTheme = tbThemeCard.modelData.id

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 9
                                anchors.rightMargin: 9
                                anchors.topMargin: 6
                                anchors.bottomMargin: 6
                                spacing: 9

                                // Mini prévia da barra superior com gradiente, brilho e acento do tema
                                Rectangle {
                                    id: tbSwatch
                                    readonly property bool followDock: tbThemeCard.modelData.followDock === true
                                    readonly property string pairedId: followDock ? DockTheme.presetMaterial(dock.livePresetName).pairedTopBarTheme : ""
                                    readonly property var effTheme: (followDock && pairedId.length > 0) ? DockTheme.topBarThemeById(pairedId) : tbThemeCard.modelData
                                    readonly property bool useCustomPalette: effTheme.followDock !== true
                                    readonly property color bgTopCol: useCustomPalette ? Qt.color(effTheme.bgTop) : Qt.color(dock.liveGradientColorA)
                                    readonly property color bgBotCol: useCustomPalette ? Qt.color(effTheme.bgBottom) : Qt.color(dock.liveGradientColorC)
                                    readonly property color borderCol: useCustomPalette ? Qt.color(effTheme.borderColor) : Qt.rgba(1, 1, 1, 0.25)
                                    readonly property color sheenCol: useCustomPalette ? Qt.color(effTheme.sheenColor) : Qt.rgba(1, 1, 1, 0.9)
                                    readonly property color accentCol: useCustomPalette ? Qt.color(effTheme.accent) : dock.accentFocus
                                    readonly property color inkCol: useCustomPalette ? Qt.color(effTheme.textPrimary) : dock.themeTextPrimary

                                    implicitWidth: 62
                                    implicitHeight: 24
                                    radius: 8
                                    border.width: 1
                                    border.color: Qt.rgba(borderCol.r, borderCol.g, borderCol.b, useCustomPalette ? Math.min(0.75, Number(effTheme.borderAlpha || 0.30) + 0.15) : 0.28)
                                    clip: true
                                    Layout.alignment: Qt.AlignVCenter

                                    gradient: Gradient {
                                        orientation: Gradient.Vertical
                                        GradientStop { position: 0.0; color: tbSwatch.bgTopCol }
                                        GradientStop { position: 1.0; color: tbSwatch.bgBotCol }
                                    }

                                    // Filete especular superior na miniatura
                                    Rectangle {
                                        anchors.top: parent.top
                                        anchors.topMargin: 1
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.leftMargin: 5
                                        anchors.rightMargin: 5
                                        height: 1
                                        color: Qt.rgba(tbSwatch.sheenCol.r, tbSwatch.sheenCol.g, tbSwatch.sheenCol.b, 0.55)
                                    }

                                    // Micro-elementos simulando workspace ativo + texto/relógio
                                    Row {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.leftMargin: 6
                                        anchors.rightMargin: 6
                                        spacing: 4

                                        Rectangle {
                                            width: 12
                                            height: 6
                                            radius: 3
                                            color: tbSwatch.accentCol
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                        Rectangle {
                                            width: 5
                                            height: 5
                                            radius: 2.5
                                            color: Qt.rgba(tbSwatch.inkCol.r, tbSwatch.inkCol.g, tbSwatch.inkCol.b, 0.40)
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                        Item { width: 10; height: 1 }
                                        Rectangle {
                                            width: 14
                                            height: 4
                                            radius: 2
                                            color: Qt.rgba(tbSwatch.inkCol.r, tbSwatch.inkCol.g, tbSwatch.inkCol.b, 0.85)
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    Label {
                                        Layout.fillWidth: true
                                        text: tbThemeCard.modelData.nome
                                        font.pixelSize: settingsWin.fsBody
                                        font.weight: Font.DemiBold
                                        color: tbThemeCard.isSelected ? settingsWin.uiAccent : settingsWin.uiTextPrimary
                                        elide: Text.ElideRight
                                    }
                                    Label {
                                        Layout.fillWidth: true
                                        text: tbThemeCard.modelData.desc
                                        font.pixelSize: settingsWin.fsHint - 1
                                        color: settingsWin.uiTextSecondary
                                        wrapMode: Text.WordWrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                        lineHeight: 1.12
                                    }
                                }
                            }

                            MouseArea {
                                id: tbThemeMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: dock.liveTopBarTheme = tbThemeCard.modelData.id
                            }
                        }
                    }
                }

                Label {
                    text: qsTr("Posição do relógio")
                    font.weight: Font.DemiBold
                    font.pixelSize: settingsWin.fsBody
                    color: settingsWin.uiTextPrimary
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    SettingsSegmentedButton {
                        labelText: qsTr("Direita (macOS)")
                        selected: dock.liveTopBarClockPosition === 0
                        onClicked: dock.liveTopBarClockPosition = 0
                    }
                    SettingsSegmentedButton {
                        labelText: qsTr("Centro")
                        selected: dock.liveTopBarClockPosition === 1
                        onClicked: dock.liveTopBarClockPosition = 1
                    }
                }

                LatteSliderRow {
                    labelText: qsTr("Altura da barra")
                    valueText: Math.round(dock.liveTopBarHeight) + " px"
                    fromValue: 22
                    toValue: 52
                    stepValue: 1
                    currentValue: dock.liveTopBarHeight
                    uiTextPrimary: settingsWin.uiTextPrimary
                    uiAccent: settingsWin.uiAccent
                    settingsDark: settingsWin.settingsDark
                    onMoved: (val) => dock.liveTopBarHeight = Math.round(val)
                }

                LatteSliderRow {
                    labelText: qsTr("Opacidade do vidro")
                    valueText: Math.round(dock.liveTopBarOpacity * 100) + "%"
                    fromValue: 0.08
                    toValue: 0.95
                    stepValue: 0.02
                    currentValue: dock.liveTopBarOpacity
                    uiTextPrimary: settingsWin.uiTextPrimary
                    uiAccent: settingsWin.uiAccent
                    settingsDark: settingsWin.settingsDark
                    onMoved: (val) => dock.liveTopBarOpacity = val
                }

                LatteSliderRow {
                    labelText: qsTr("Folga da zona exclusiva")
                    valueText: Math.round(dock.liveTopBarExclusiveGap) + " px"
                    fromValue: 0
                    toValue: 24
                    stepValue: 1
                    currentValue: dock.liveTopBarExclusiveGap
                    uiTextPrimary: settingsWin.uiTextPrimary
                    uiAccent: settingsWin.uiAccent
                    settingsDark: settingsWin.settingsDark
                    enabled: dock.liveTopBarEnabled && !dock.liveTopBarAutoHide && !dock.liveTopBarDodgeActive
                    opacity: enabled ? 1.0 : 0.48
                    onMoved: (val) => dock.liveTopBarExclusiveGap = Math.round(val)
                }

                SettingsSectionHint {
                    text: qsTr("Espaço extra abaixo da barra superior para as janelas maximizadas não ficarem coladas nela (0 px = rente).")
                }
            }
        }
    }

    // MÓDULOS E COMPORTAMENTO
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: tbModCol.implicitHeight + 24
        visible: settingsWin.cardMatch("modulos comportamento menu global bandeja tray midia workspaces segundos formato hora 12h 24h am pm busca spotlight notificacoes contraste adaptativo hardware monitor thermo cpu gpu ram rede temperatura osd volume brilho clima tempo previsao foco pomodoro tela cheia maximizar auto-ocultar atraso windows 11 taskbar")
        color: settingsWin.uiCardBg
        radius: settingsWin.uiCardRadius
        border.color: settingsWin.uiCardBorder
        enabled: dock.liveTopBarEnabled || dock.liveDockTaskbarMode
        opacity: enabled ? 1.0 : 0.48

        ColumnLayout {
            id: tbModCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            Label {
                text: qsTr("Módulos e Comportamento")
                font.weight: Font.DemiBold
                font.pixelSize: settingsWin.fsTitle
                color: settingsWin.uiTextPrimary
            }
            SettingsSectionHint {
                text: (!dock.liveTopBarEnabled && dock.liveDockTaskbarMode)
                      ? qsTr("No modo Barra de Tarefas (Windows 11), os módulos compatíveis aparecem no canto direito da barra inferior.")
                      : ((dock.liveTopBarEnabled && dock.liveDockTaskbarMode)
                         ? qsTr("Escolha quais elementos aparecem na barra superior e na faixa direita da barra de tarefas.")
                         : qsTr("Escolha quais elementos aparecem na barra superior."))
            }

            TopBarOnlyCheckBox {
                barEnabled: dock.liveTopBarEnabled
                textColor: settingsWin.uiTextPrimary
                text: qsTr("Menu Global de aplicativos (Arquivo, Editar, Exibir…)")
                checked: dock.liveTopBarShowGlobalMenu
                onToggled: (v) => dock.liveTopBarShowGlobalMenu = v
            }

            CheckBox {
                text: qsTr("Bandeja do sistema (ícones de apps em segundo plano)")
                checked: dock.liveTopBarShowTray
                onToggled: dock.liveTopBarShowTray = checked
                palette.text: settingsWin.uiTextPrimary
            }

            TopBarOnlyCheckBox {
                barEnabled: dock.liveTopBarEnabled
                textColor: settingsWin.uiTextPrimary
                text: qsTr("Mostrar indicador de mídia em reprodução (MPRIS2)")
                checked: dock.liveTopBarShowMedia
                onToggled: (v) => dock.liveTopBarShowMedia = v
            }

            TopBarOnlyCheckBox {
                barEnabled: dock.liveTopBarEnabled
                textColor: settingsWin.uiTextPrimary
                text: qsTr("Mostrar áreas de trabalho virtuais (quando houver 2+)")
                checked: dock.liveTopBarShowWorkspaces
                onToggled: (v) => dock.liveTopBarShowWorkspaces = v
            }

            CheckBox {
                text: qsTr("Mostrar segundos no relógio")
                checked: dock.liveTopBarShowSeconds
                onToggled: dock.liveTopBarShowSeconds = checked
                palette.text: settingsWin.uiTextPrimary
            }

            Label {
                text: qsTr("Formato da hora")
                font.pixelSize: settingsWin.fsHint
                font.weight: Font.DemiBold
                color: settingsWin.uiTextSecondary
                Layout.topMargin: 2
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                SettingsSegmentedButton {
                    labelText: qsTr("Automático")
                    selected: dock.liveTopBarClockFormat === 0
                    onClicked: dock.liveTopBarClockFormat = 0
                }
                SettingsSegmentedButton {
                    labelText: qsTr("24 horas")
                    selected: dock.liveTopBarClockFormat === 1
                    onClicked: dock.liveTopBarClockFormat = 1
                }
                SettingsSegmentedButton {
                    labelText: qsTr("12 horas (AM/PM)")
                    selected: dock.liveTopBarClockFormat === 2
                    onClicked: dock.liveTopBarClockFormat = 2
                }
            }

            TopBarOnlyCheckBox {
                barEnabled: dock.liveTopBarEnabled
                textColor: settingsWin.uiTextPrimary
                text: qsTr("Botão de busca rápida (Spotlight / KRunner)")
                checked: dock.liveTopBarShowSearch
                onToggled: (v) => dock.liveTopBarShowSearch = v
            }

            CheckBox {
                text: qsTr("Sino e Central de Notificações")
                checked: dock.liveTopBarShowNotifications
                onToggled: dock.liveTopBarShowNotifications = checked
                palette.text: settingsWin.uiTextPrimary
            }

            TopBarOnlyCheckBox {
                barEnabled: dock.liveTopBarEnabled
                textColor: settingsWin.uiTextPrimary
                text: qsTr("Contraste adaptativo pelo papel de parede")
                checked: dock.liveTopBarAdaptiveContrast
                onToggled: (v) => dock.liveTopBarAdaptiveContrast = v
            }

            CheckBox {
                text: qsTr("Monitor de Hardware integrado (CPU, GPU, RAM e Rede)")
                checked: dock.liveTopBarShowHardwareMonitor
                onToggled: dock.liveTopBarShowHardwareMonitor = checked
                palette.text: settingsWin.uiTextPrimary
            }

            CheckBox {
                text: qsTr("OSD flutuante em Vidro Líquido (Volume, Brilho e Modo Foco)")
                checked: dock.liveTopBarShowOsd
                onToggled: dock.liveTopBarShowOsd = checked
                palette.text: settingsWin.uiTextPrimary
            }

            CheckBox {
                text: qsTr("Cartão de previsão do tempo no Calendário (Open-Meteo)")
                checked: dock.liveTopBarShowWeather
                onToggled: dock.liveTopBarShowWeather = checked
                palette.text: settingsWin.uiTextPrimary
            }

            RowLayout {
                visible: dock.liveTopBarShowWeather
                Layout.fillWidth: true
                Layout.leftMargin: 24
                spacing: 8

                Label {
                    text: qsTr("Cidade (opcional):")
                    color: settingsWin.uiTextSecondary
                    font.pixelSize: settingsWin.fsHint
                }

                TextField {
                    id: weatherCityField
                    Layout.fillWidth: true
                    placeholderText: qsTr("Automático por IP (ex.: São Paulo, Lisboa)")
                    text: dock.liveTopBarWeatherCity
                    onEditingFinished: dock.liveTopBarWeatherCity = text.trim()
                }

                SettingsActionBtn {
                    visible: dock.liveTopBarWeatherCity.length > 0
                    text: qsTr("Auto")
                    onClicked: {
                        weatherCityField.text = ""
                        dock.liveTopBarWeatherCity = ""
                    }
                }
            }

            SettingsSectionHint {
                visible: dock.liveTopBarShowWeather
                Layout.leftMargin: 24
                text: qsTr("Sem cidade informada, consulta sua localização aproximada pelo IP via serviço externo (Open-Meteo).")
            }

            SettingsDivider {}

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8
                enabled: dock.liveTopBarEnabled
                opacity: enabled ? 1.0 : 0.48

                Label {
                    text: qsTr("Ocultamento")
                    font.pixelSize: settingsWin.fsHint
                    font.weight: Font.DemiBold
                    color: settingsWin.uiTextSecondary
                    Layout.topMargin: 2
                }

                CheckBox {
                    text: qsTr("Ocultar automaticamente em janelas em tela cheia")
                    checked: dock.liveTopBarHideInFullscreen
                    onToggled: dock.liveTopBarHideInFullscreen = checked
                    palette.text: settingsWin.uiTextPrimary
                }

                CheckBox {
                    text: qsTr("Ocultar também ao maximizar janelas (revela ao encostar no topo)")
                    checked: dock.liveTopBarDodgeMaximized
                    onToggled: dock.liveTopBarDodgeMaximized = checked
                    palette.text: settingsWin.uiTextPrimary
                }

                CheckBox {
                    text: qsTr("Desviar da janela ativa (recolhe quando uma janela encosta no topo)")
                    checked: dock.liveTopBarDodgeActive
                    onToggled: dock.liveTopBarDodgeActive = checked
                    palette.text: settingsWin.uiTextPrimary
                }

                CheckBox {
                    text: qsTr("Auto-ocultar barra superior (revela ao encostar no topo)")
                    checked: dock.liveTopBarAutoHide
                    onToggled: dock.liveTopBarAutoHide = checked
                    palette.text: settingsWin.uiTextPrimary
                }

                LatteSliderRow {
                    visible: dock.liveTopBarAutoHide || dock.liveTopBarDodgeMaximized || dock.liveTopBarDodgeActive
                    labelText: qsTr("Atraso ao encostar no topo")
                    valueText: Math.round(dock.liveTopBarRevealDelayMs) + " ms"
                    fromValue: 0
                    toValue: 400
                    stepValue: 20
                    currentValue: dock.liveTopBarRevealDelayMs
                    uiTextPrimary: settingsWin.uiTextPrimary
                    uiAccent: settingsWin.uiAccent
                    settingsDark: settingsWin.settingsDark
                    onMoved: (val) => dock.liveTopBarRevealDelayMs = Math.round(val)
                }
            }
        }
    }

    // DICA DE SUBSTITUIÇÃO DO PAINEL DO KDE
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: kdeTipCol.implicitHeight + 20
        visible: settingsWin.cardMatch("dica painel kde remover excluir barra superior")
        color: settingsWin.uiCardBg
        radius: settingsWin.uiCardRadius
        border.color: settingsWin.uiCardBorder

        ColumnLayout {
            id: kdeTipCol
            anchors.fill: parent
            anchors.margins: 10
            spacing: 4

            Label {
                text: qsTr("Dica: removendo o painel superior antigo do KDE")
                font.weight: Font.DemiBold
                font.pixelSize: settingsWin.fsBody
                color: settingsWin.uiAccent
            }
            SettingsSectionHint {
                text: qsTr("Para evitar duas barras no topo, clique com o botão direito no painel antigo do KDE → Mostrar Configuração do Painel → Excluir Painel. Você pode recriá-lo a qualquer momento pelo menu da área de trabalho.")
            }
        }
    }

    component TopBarOnlyCheckBox: Item {
        id: tbCbRoot
        property string text: ""
        property bool checked: false
        property bool barEnabled: false
        property color textColor: "#F3F4F6"
        property string disabledHint: qsTr("Disponível quando a Barra Superior estiver ativada")
        signal toggled(bool newState)

        Layout.fillWidth: true
        implicitWidth: cb.implicitWidth
        implicitHeight: cb.implicitHeight

        CheckBox {
            id: cb
            anchors.fill: parent
            enabled: tbCbRoot.barEnabled
            opacity: enabled ? 1.0 : 0.48
            text: tbCbRoot.text
            checked: tbCbRoot.checked
            onToggled: tbCbRoot.toggled(checked)
            palette.text: tbCbRoot.textColor
        }

        MouseArea {
            anchors.fill: parent
            enabled: !tbCbRoot.barEnabled
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            ToolTip.visible: containsMouse
            ToolTip.text: tbCbRoot.disabledHint
            ToolTip.delay: 250
        }
    }
}
