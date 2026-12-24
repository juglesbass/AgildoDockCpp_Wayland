import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

ColumnLayout {

    required property var settingsWin
    required property var dock
    // Durante a busca a aba so' aparece se algo nela bater;
    // caso contrario ficava um bloco vazio a ocupar o ecra.
    visible: settingsWin.searching ? settingsWin.cardMatch("posicao doca monitor ecra tela multi-monitor inferior superior esquerda direita visibilidade ocultar auto-ocultar desviar janela maximizada tela cheia fullscreen navegador browser youtube video dwell borda tarefas apps execucao fixados macos acoes clique atraso area trabalho desktop virtual zona exclusiva folga respiro espaco margem gerenciador arquivos ficheiros finder fixar")
                                   : settingsWin.activeTab === 0
    Layout.fillWidth: true
    spacing: 16

    // POSIÇÃO DA DOCA (BÁSICO)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: posCol.implicitHeight + 24
        color: settingsWin.uiCardBg
        // Filtro da busca: o card some quando o texto procurado nao bate.
        visible: settingsWin.cardMatch("posicao doca lado monitor ecra tela multi-monitor inferior superior esquerda direita orientacao")
        radius: settingsWin.uiCardRadius
        border.color: settingsWin.uiCardBorder

        ColumnLayout {
            id: posCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            SettingsSectionTitle { text: qsTr("Posição da Doca") }
            SettingsSectionHint { text: qsTr("Em que borda e monitor a doca fica ancorada.") }

            GridLayout {
                Layout.fillWidth: true
                columns: 4
                rowSpacing: 8
                columnSpacing: 8

                SettingsSegmentedButton {
                    labelText: qsTr("▾ Inferior")
                    selected: dock.liveDockEdge === 0
                    onClicked: dock.liveDockEdge = 0
                }
                SettingsSegmentedButton {
                    labelText: qsTr("◂ Esquerda")
                    selected: dock.liveDockEdge === 2
                    onClicked: dock.liveDockEdge = 2
                }
                SettingsSegmentedButton {
                    labelText: qsTr("▴ Superior")
                    selected: dock.liveDockEdge === 1
                    onClicked: dock.liveDockEdge = 1
                }
                SettingsSegmentedButton {
                    labelText: qsTr("▸ Direita")
                    selected: dock.liveDockEdge === 3
                    onClicked: dock.liveDockEdge = 3
                }
            }

            Rectangle {
                visible: dock.liveDockEdge === 1 && dock.liveTopBarEnabled
                Layout.fillWidth: true
                implicitHeight: topEdgeWarnCol.implicitHeight + 16
                radius: settingsWin.radiusMd
                color: Qt.rgba(settingsWin.uiWarning.r, settingsWin.uiWarning.g, settingsWin.uiWarning.b, 0.14)
                border.width: 1
                border.color: Qt.rgba(settingsWin.uiWarning.r, settingsWin.uiWarning.g, settingsWin.uiWarning.b, 0.45)

                ColumnLayout {
                    id: topEdgeWarnCol
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 6

                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: qsTr("A doca na borda superior pode sobrepor a Barra Superior, pois ambas ancoram no topo da tela.")
                        color: settingsWin.uiTextPrimary
                        font.pixelSize: settingsWin.fsHint
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        SettingsActionBtn {
                            text: qsTr("Desativar Barra Superior")
                            onClicked: dock.liveTopBarEnabled = false
                        }

                        SettingsActionBtn {
                            text: qsTr("Mover para Inferior")
                            onClicked: dock.liveDockEdge = 0
                        }

                        Item { Layout.fillWidth: true }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Label {
                    text: qsTr("Monitor:")
                    color: settingsWin.uiTextSecondary
                    font.pixelSize: settingsWin.fsHint
                }

                ComboBox {
                    Layout.fillWidth: true
                    wheelEnabled: false
                    model: settingsWin.screenOptionsModel
                    textRole: "label"
                    currentIndex: {
                        var cur = String(dock.liveDockScreenName || "")
                        for (var i = 0; i < settingsWin.screenOptionsModel.length; ++i) {
                            if (settingsWin.screenOptionsModel[i].value === cur) {
                                return i
                            }
                        }
                        return 0
                    }
                    onActivated: function(idx) {
                        if (idx >= 0 && idx < settingsWin.screenOptionsModel.length) {
                            dock.liveDockScreenName = settingsWin.screenOptionsModel[idx].value
                        }
                    }
                }
            }
        }
    }

    // MODOS DE VISIBILIDADE (BÁSICO)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: visCol.implicitHeight + 24
        color: settingsWin.uiCardBg
        // Filtro da busca: o card some quando o texto procurado nao bate.
        visible: settingsWin.cardMatch("visibilidade ocultar auto-ocultar esconder desviar janela maximizada tela cheia fullscreen navegador browser youtube video dwell borda mostrar zona exclusiva folga respiro espaco margem")
        radius: settingsWin.uiCardRadius
        border.color: settingsWin.uiCardBorder

        ColumnLayout {
            id: visCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            SettingsSectionTitle { text: qsTr("Visibilidade") }
            SettingsSectionHint { text: qsTr("Quando a doca aparece e se cede espaço às janelas.") }

            // Uma linha, igual a "Posicao da Doca" logo acima.
            // Eram dois grupos da mesma natureza -- escolha
            // unica entre quatro -- desenhados de formas
            // diferentes: um em linha, outro em grelha 2x2.
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                SettingsSegmentedButton {
                    labelText: qsTr("Sempre Visível")
                    selected: !dock.liveBehaviorAutoHide && !dock.liveBehaviorDodgeWindows
                    onClicked: { dock.liveBehaviorAutoHide = false; dock.liveBehaviorDodgeWindows = false }
                }
                SettingsSegmentedButton {
                    labelText: qsTr("Auto-Ocultar")
                    selected: dock.liveBehaviorAutoHide && !dock.liveBehaviorDodgeWindows
                    onClicked: { dock.liveBehaviorAutoHide = true; dock.liveBehaviorDodgeWindows = false }
                }
                SettingsSegmentedButton {
                    labelText: qsTr("Desviar da Janela Ativa")
                    selected: dock.liveBehaviorDodgeWindows && !dock.liveBehaviorAutoHide
                    onClicked: { dock.liveBehaviorDodgeWindows = true; dock.liveBehaviorAutoHide = false }
                }
                SettingsSegmentedButton {
                    labelText: qsTr("Desviar de Maximizadas")
                    selected: dock.liveBehaviorAutoHide && dock.liveBehaviorDodgeWindows
                    onClicked: { dock.liveBehaviorAutoHide = true; dock.liveBehaviorDodgeWindows = true }
                }
            }

            // Sao quatro botoes lado a lado, sem espaco para uma
            // descricao debaixo de cada um. Uma linha so', que
            // acompanha a escolha, explica sem ocupar quatro vezes.
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                font.pixelSize: settingsWin.fsHint
                color: settingsWin.uiTextSecondary
                text: {
                    if (dock.liveBehaviorAutoHide && dock.liveBehaviorDodgeWindows)
                        return qsTr("Recolhe apenas quando existe uma janela maximizada. Nos restantes casos fica visível.")
                    if (dock.liveBehaviorDodgeWindows)
                        return qsTr("Recolhe quando a janela em foco se aproxima da doca, mesmo sem estar maximizada.")
                    if (dock.liveBehaviorAutoHide)
                        return qsTr("Fica recolhida e volta ao aproximar o rato da borda. Não reserva espaço às janelas.")
                    return qsTr("Sempre à vista. Reserva espaço no ecrã: as janelas param antes de a alcançar.")
                }
            }

            CheckBox {
                text: qsTr("Ocultar automaticamente em janelas em tela cheia")
                checked: dock.liveBehaviorHideInFullscreen
                onToggled: dock.liveBehaviorHideInFullscreen = checked
                palette.text: settingsWin.uiTextPrimary
            }

            ColumnLayout {
                visible: typeof taskBackend !== "undefined" && taskBackend && taskBackend.isHyprland
                Layout.fillWidth: true
                spacing: 8

                CheckBox {
                    text: qsTr("Revelar doca e barra superior sobre vídeos em tela cheia de navegadores")
                    checked: dock.liveFullscreenRevealOverBrowsers
                    onToggled: dock.liveFullscreenRevealOverBrowsers = checked
                    palette.text: settingsWin.uiTextPrimary
                }

                SettingsSectionHint {
                    text: qsTr("Mantém a doca e a barra recolhidas com sensor de 2 px na borda sem redimensionar o vídeo. Jogos e apps fora da lista continuam 100% ocultos.")
                }

                LatteSliderRow {
                    labelText: qsTr("Atraso na borda sobre vídeo")
                    valueText: Math.round(dock.liveFullscreenBrowserDwellMs) + " ms"
                    fromValue: 100
                    toValue: 600
                    stepValue: 20
                    currentValue: dock.liveFullscreenBrowserDwellMs
                    uiTextPrimary: settingsWin.uiTextPrimary
                    uiAccent: settingsWin.uiAccent
                    settingsDark: settingsWin.settingsDark
                    enabled: dock.liveFullscreenRevealOverBrowsers
                    opacity: enabled ? 1.0 : 0.48
                    onMoved: (val) => dock.liveFullscreenBrowserDwellMs = Math.round(val)
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    enabled: dock.liveFullscreenRevealOverBrowsers
                    opacity: enabled ? 1.0 : 0.48

                    Label {
                        text: qsTr("Classes de navegadores permitidos (separadas por vírgula):")
                        color: settingsWin.uiTextSecondary
                        font.pixelSize: settingsWin.fsHint
                    }

                    TextField {
                        Layout.fillWidth: true
                        text: dock.liveFullscreenBrowserClasses
                        placeholderText: "zen, firefox, chromium, google-chrome, brave-browser"
                        onEditingFinished: dock.liveFullscreenBrowserClasses = text.trim()
                    }
                }
            }

            SettingsDivider {}

            LatteSliderRow {
                labelText: qsTr("Folga da zona exclusiva")
                valueText: Math.round(dock.liveDockExclusiveGap) + " px"
                fromValue: 0
                toValue: 24
                stepValue: 1
                currentValue: dock.liveDockExclusiveGap
                uiTextPrimary: settingsWin.uiTextPrimary
                uiAccent: settingsWin.uiAccent
                settingsDark: settingsWin.settingsDark
                enabled: !(dock.liveBehaviorAutoHide && !dock.liveBehaviorDodgeWindows)
                opacity: enabled ? 1.0 : 0.48
                onMoved: (val) => dock.liveDockExclusiveGap = Math.round(val)
            }

            SettingsSectionHint {
                text: qsTr("Espaço extra entre a doca e as janelas maximizadas quando a doca reserva espaço no ecrã (0 px = rente).")
            }
        }
    }

    // COMPORTAMENTO DAS TAREFAS (BÁSICO)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: appCol.implicitHeight + 24
        color: settingsWin.uiCardBg
        // Filtro da busca: o card some quando o texto procurado nao bate.
        visible: settingsWin.cardMatch("tarefas apps execucao nao fixados macos exibicao miniaturas preview hover minimizadas minimizar destino icone app aplicativo janela windows 11 esquerda direita area trabalho desktop virtual gerenciador arquivos ficheiros finder fixar")
        radius: settingsWin.uiCardRadius
        border.color: settingsWin.uiCardBorder

        ColumnLayout {
            id: appCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            SettingsSectionTitle { text: qsTr("Exibição de Tarefas") }
            SettingsSectionHint { text: qsTr("O que mostrar além dos ícones que fixaste.") }

            CheckBox {
                text: qsTr("Mostrar apps em execução não fixados")
                checked: dock.liveBehaviorShowUnpinnedApps
                onToggled: dock.liveBehaviorShowUnpinnedApps = checked
                palette.text: settingsWin.uiTextPrimary
            }

            CheckBox {
                text: qsTr("Manter gerenciador de arquivos fixo na primeira posição (estilo Finder)")
                checked: dock.liveBehaviorPinFileManager
                onToggled: dock.liveBehaviorPinFileManager = checked
                palette.text: settingsWin.uiTextPrimary
            }

            CheckBox {
                text: qsTr("Mostrar apenas janelas da área de trabalho atual")
                checked: dock.liveBehaviorFilterCurrentDesktop
                onToggled: dock.liveBehaviorFilterCurrentDesktop = checked
                palette.text: settingsWin.uiTextPrimary
            }

            CheckBox {
                text: qsTr("Miniaturas ao vivo ao passar o mouse sobre apps abertos")
                checked: dock.liveShowWindowPreviews
                onToggled: dock.liveShowWindowPreviews = checked
                palette.text: settingsWin.uiTextPrimary
            }

            SettingsDivider {}

            Label {
                text: qsTr("Destino ao minimizar janelas")
                font.weight: Font.DemiBold
                font.pixelSize: settingsWin.fsBody
                color: settingsWin.uiTextPrimary
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                enabled: !dock.liveDockTaskbarMode
                opacity: enabled ? 1.0 : 0.45

                SettingsSegmentedButton {
                    labelText: qsTr("Ícone do app")
                    selected: dock.liveMinimizedWindowsPosition === 0
                    onClicked: dock.liveMinimizedWindowsPosition = 0
                }
                SettingsSegmentedButton {
                    labelText: qsTr("◂ Miniatura à esquerda")
                    selected: dock.liveMinimizedWindowsPosition === 1
                    onClicked: dock.liveMinimizedWindowsPosition = 1
                }
                SettingsSegmentedButton {
                    labelText: qsTr("▸ Miniatura à direita")
                    selected: dock.liveMinimizedWindowsPosition === 2
                    onClicked: dock.liveMinimizedWindowsPosition = 2
                }
            }

            SettingsSectionHint {
                text: dock.liveDockTaskbarMode
                      ? qsTr("No modo Barra de Tarefas (Windows 11), as janelas sempre minimizam direto para o ícone do aplicativo.")
                      : (dock.liveMinimizedWindowsPosition === 0
                         ? qsTr("Minimiza a janela direto para o ícone do aplicativo na doca (como no Windows 11 e na opção do macOS). Clique no ícone para restaurar.")
                         : qsTr("Mostra miniaturas das janelas minimizadas numa divisória dedicada da doca e aponta a animação de minimizar do KWin para essa área (estilo macOS)."))
            }
        }
    }

    // ATRASOS E OPÇÕES AVANÇADAS DE JANELAS (REVELADAS PELO MODO AVANÇADO)
    Rectangle {
        // So' no modo avancado, e ainda assim so' se a busca bater.
        visible: settingsWin.advancedMode && settingsWin.cardMatch("acoes clique ocultamento avancado atraso delay botao")
        Layout.fillWidth: true
        implicitHeight: actCol.implicitHeight + 24
        color: settingsWin.uiCardBg
        radius: settingsWin.uiCardRadius
        border.color: settingsWin.uiAccent

        ColumnLayout {
            id: actCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: settingsWin.spaceSm
                SettingsSectionTitle { text: qsTr("Ações e Ocultamento Avançado") }
                SettingsAdvancedBadge {}
            }
            SettingsSectionHint { text: qsTr("Cliques do rato e tempos de resposta ao ocultar.") }

            RowLayout {
                Layout.fillWidth: true
                spacing: 24

                SettingsDelayControl {
                    labelText: qsTr("Atraso para ocultar:")
                    delayValue: dock.liveBehaviorAutoHideDelayMs
                    minValue: 100
                    maxValue: 4000
                    step: 50
                    onValueUpdated: (val) => dock.liveBehaviorAutoHideDelayMs = val
                }
            }

            CheckBox {
                text: qsTr("Não roubar foco do teclado")
                checked: dock.liveBehaviorKeepAppsFocused
                onToggled: dock.liveBehaviorKeepAppsFocused = checked
                palette.text: settingsWin.uiTextPrimary
            }

            CheckBox {
                text: qsTr("Visão geral de janelas ao refocar no ícone (2+ janelas)")
                checked: dock.liveBehaviorWindowOverviewOnRefocus
                onToggled: {
                    dock.liveBehaviorWindowOverviewOnRefocus = checked
                    taskBackend.windowOverviewOnRefocus = checked
                }
                palette.text: settingsWin.uiTextPrimary
            }

            CheckBox {
                text: qsTr("Lembrar apps da sessão anterior ao abrir a dock")
                checked: dock.liveBehaviorRememberRecentApps
                enabled: dock.liveBehaviorShowUnpinnedApps
                onToggled: dock.liveBehaviorRememberRecentApps = checked
                palette.text: settingsWin.uiTextPrimary
            }

            SettingsDivider { Layout.topMargin: 4; Layout.bottomMargin: 4 }

            // Ações de clique e scroll
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Label { text: qsTr("Ação clique esquerdo"); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                    ComboBox {
                        Layout.fillWidth: true
                        wheelEnabled: false
                        model: [qsTr("Padrão"), qsTr("Abrir menu"), qsTr("Sempre nova janela")]
                        currentIndex: dock.liveLeftClickAction
                        onActivated: dock.liveLeftClickAction = currentIndex
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Label { text: qsTr("Ação clique do meio"); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                    ComboBox {
                        Layout.fillWidth: true
                        wheelEnabled: false
                        model: [qsTr("Padrão"), qsTr("Fechar app"), qsTr("Nova janela"), qsTr("Minimizar/Restaurar")]
                        currentIndex: dock.liveMiddleClickAction
                        onActivated: dock.liveMiddleClickAction = currentIndex
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Label { text: qsTr("Scroll no ícone"); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                    ComboBox {
                        Layout.fillWidth: true
                        wheelEnabled: false
                        model: [qsTr("Alternar janelas"), qsTr("Volume"), qsTr("Brilho")]
                        currentIndex: dock.liveScrollWheelAction
                        onActivated: dock.liveScrollWheelAction = currentIndex
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Label { text: qsTr("Progresso de download"); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                    ComboBox {
                        Layout.fillWidth: true
                        wheelEnabled: false
                        model: [
                            qsTr("No ícone do navegador"),
                            qsTr("Na pasta Transferências"),
                            qsTr("Transferências com ícone do arquivo (macOS)")
                        ]
                        currentIndex: dock.liveDownloadProgressDisplayMode
                        onActivated: dock.liveDownloadProgressDisplayMode = currentIndex
                    }
                }
            }
        }
    }
}
