import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Dialogs

ColumnLayout {

    required property var settingsWin
    required property var dock
    // Durante a busca a aba so' aparece se algo nela bater;
    // caso contrario ficava um bloco vazio a ocupar o ecra.
    visible: settingsWin.searching ? settingsWin.cardMatch("ajustes efeitos magnetico onda animacao inercia perfil suave perfis rapidos trabalho gaming streaming salvar aplicar backup exportar importar restaurar atalhos automacoes json encerrar doca")
                                   : settingsWin.activeTab === 2
    Layout.fillWidth: true
    spacing: 16

    // ONDA E ANIMAÇÃO (BÁSICO)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: waveCol.implicitHeight + 24
        color: settingsWin.uiCardBg
        // Filtro da busca: o card some quando o texto procurado nao bate.
        visible: settingsWin.cardMatch("efeito magnetico onda animacao inercia zoom ampliacao perfil suave")
        radius: settingsWin.uiCardRadius
        border.color: settingsWin.uiCardBorder

        ColumnLayout {
            id: waveCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 12

            SettingsSectionTitle { text: qsTr("Efeito Magnético e Animações") }
            SettingsSectionHint { text: qsTr("Como os ícones reagem ao rato e a que velocidade.") }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Label { text: qsTr("Intensidade da Onda: %1%").arg(Math.round(dock.liveWaveIntensity * 100)); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                Slider { Layout.fillWidth: true; from: 0.6; to: 1.0; stepSize: 0.02; value: dock.liveWaveIntensity; wheelEnabled: false; onMoved: dock.liveWaveIntensity = value }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Label { text: qsTr("Inércia da Onda (Resposta)"); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                    ComboBox {
                        Layout.fillWidth: true
                        wheelEnabled: false
                        model: [qsTr("Rápida / Instantânea (Estilo macOS)"), qsTr("Suave (Padrão)"), qsTr("Amanteigada / Fluida")]
                        currentIndex: dock.liveWaveInertia
                        onActivated: dock.liveWaveInertia = currentIndex
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Label { text: qsTr("Perfil de Animação"); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                    ComboBox {
                        Layout.fillWidth: true
                        wheelEnabled: false
                        model: [qsTr("Suave"), qsTr("Rápido"), qsTr("Elástico"), qsTr("Sem animação")]
                        currentIndex: dock.liveAnimationProfile
                        onActivated: dock.liveAnimationProfile = currentIndex
                    }
                }
            }
        }
    }

    // Card vindo da aba "Aparencia". Aquela transbordava e
    // precisava de rolagem, enquanto esta e a "Comportamento"
    // ficavam com metade da janela vazia. Alem do equilibrio,
    // "Ajustes Finos" pertence por nome a "Ajustes & Efeitos".
    Rectangle {
        // So' no modo avancado, e ainda assim so' se a busca bater.
        visible: settingsWin.advancedMode && settingsWin.cardMatch("ajustes finos aparencia geometria margem espacamento raio borda")
        Layout.fillWidth: true
        implicitHeight: advCol.implicitHeight + 24
        color: settingsWin.uiCardBg
        radius: settingsWin.uiCardRadius
        border.color: settingsWin.uiAccent

        ColumnLayout {
            id: advCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: settingsWin.spaceSm
                SettingsSectionTitle { text: qsTr("Ajustes Finos de Aparência e Geometria") }
                SettingsAdvancedBadge {}
            }
            SettingsSectionHint { text: qsTr("Detalhes de fundo, margem e deslocamento da doca.") }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Label { text: qsTr("Estilo Fundo"); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                    ComboBox {
                        Layout.fillWidth: true
                        wheelEnabled: false
                        model: [qsTr("Padrão"), qsTr("Vidro")]
                        currentIndex: dock.liveBg3dStyle === 0 ? 0 : 1
                        onActivated: dock.liveBg3dStyle = currentIndex === 0 ? 0 : 3
                    }
                }

                CheckBox {
                    text: qsTr("Ícones monocromáticos")
                    checked: dock.liveMonochromeIcons
                    onToggled: dock.liveMonochromeIcons = checked
                    palette.text: settingsWin.uiTextPrimary
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Label { text: dockMarginLabelText() + ": " + Math.round(dock.liveDockMargin) + " px"; color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                Slider { Layout.fillWidth: true; from: 0; to: 50; stepSize: 1; value: dock.liveDockMargin; wheelEnabled: false; onMoved: dock.liveDockMargin = value }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Label { text: qsTr("Brilho da Borda: %1%").arg(Math.round(dock.liveBorderGlow * 100)); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                Slider { Layout.fillWidth: true; from: 0.05; to: 0.60; stepSize: 0.01; value: dock.liveBorderGlow; wheelEnabled: false; onMoved: dock.liveBorderGlow = value }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Label { text: qsTr("Offset X: %1 px").arg(Math.round(dock.liveDockOffsetX)); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                    Slider { Layout.fillWidth: true; from: -300; to: 300; stepSize: 1; value: dock.liveDockOffsetX; wheelEnabled: false; onMoved: dock.liveDockOffsetX = value }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Label { text: qsTr("Offset Y: %1 px").arg(Math.round(dock.liveDockOffsetY)); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                    Slider { Layout.fillWidth: true; from: -300; to: 300; stepSize: 1; value: dock.liveDockOffsetY; wheelEnabled: false; onMoved: dock.liveDockOffsetY = value }
                }
            }
        }
    }

    // PERFIS RÁPIDOS (BÁSICO)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: profCol.implicitHeight + 24
        color: settingsWin.uiCardBg
        // Filtro da busca: o card some quando o texto procurado nao bate.
        visible: settingsWin.cardMatch("perfis rapidos trabalho gaming streaming salvar aplicar preset")
        radius: settingsWin.uiCardRadius
        border.color: settingsWin.uiCardBorder

        ColumnLayout {
            id: profCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            SettingsSectionTitle { text: qsTr("Perfis Rápidos de Configuração") }
            SettingsSectionHint { text: qsTr("Guarda a configuração atual e volta a ela num clique.") }

            // Uma linha por perfil, em vez de duas grelhas de
            // tres botoes ("Salvar X" numa, "Aplicar X" noutra).
            // Eram seis botoes para tres perfis, e obrigava a
            // ler o nome duas vezes para encontrar o certo.
            Repeater {
                model: [qsTr("Trabalho"), qsTr("Gaming"), qsTr("Streaming")]

                RowLayout {
                    required property string modelData
                    Layout.fillWidth: true
                    spacing: 8

                    Label {
                        text: parent.modelData
                        color: settingsWin.uiTextPrimary
                        font.pixelSize: settingsWin.fsBody
                        Layout.preferredWidth: 110
                    }

                    Item { Layout.fillWidth: true }

                    SettingsActionBtn {
                        text: qsTr("Aplicar")
                        onClicked: aplicarPerfil(parent.modelData)
                    }
                    SettingsActionBtn {
                        text: qsTr("Salvar")
                        onClicked: salvarPerfil(parent.modelData)
                    }
                }
            }
        }
    }

    // BACKUP COMPLETO & RESTAURAÇÃO (BÁSICO — 1 CLIQUE)
    Rectangle {
        id: backupCard
        property string statusMsg: ""
        property bool statusError: false
        Layout.fillWidth: true
        implicitHeight: backupCol.implicitHeight + 24
        color: settingsWin.uiCardBg
        visible: settingsWin.cardMatch("backup exportar importar restaurar configuracoes salvar copiar json perfil apps fixados")
        radius: settingsWin.uiCardRadius
        border.color: settingsWin.uiCardBorder

        FileDialog {
            id: exportBackupDlg
            title: qsTr("Exportar Backup Completo da AgildoDock")
            fileMode: FileDialog.SaveFile
            defaultSuffix: "json"
            nameFilters: [qsTr("Backup AgildoDock (*.json)"), qsTr("Todos os ficheiros (*)")]
            onAccepted: {
                settingsWin.gravarValores()
                const r = taskBackend.exportFullBackup(selectedFile.toString())
                if (r && r.ok === true) {
                    backupCard.statusError = false
                    backupCard.statusMsg = qsTr("Backup exportado com sucesso (%1 ajustes, %2 arquivos).").arg(r.keysCount || 0).arg(r.filesCount || 0)
                } else {
                    backupCard.statusError = true
                    backupCard.statusMsg = qsTr("Falha ao exportar: %1").arg(r && r.error ? r.error : qsTr("erro desconhecido"))
                }
            }
        }

        FileDialog {
            id: importBackupDlg
            title: qsTr("Importar Backup Completo da AgildoDock")
            fileMode: FileDialog.OpenFile
            nameFilters: [qsTr("Backup AgildoDock (*.json)"), qsTr("Todos os ficheiros (*)")]
            onAccepted: {
                const r = taskBackend.importFullBackup(selectedFile.toString())
                if (r && r.ok === true) {
                    dock.applyImportedBackup(r)
                    settingsWin.carregarValores()
                    backupCard.statusError = false
                    backupCard.statusMsg = qsTr("Backup restaurado ao vivo (%1 ajustes, %2 arquivos).").arg(r.keysCount || 0).arg(r.filesCount || 0)
                } else {
                    backupCard.statusError = true
                    backupCard.statusMsg = qsTr("Falha ao importar: %1").arg(r && r.error ? r.error : qsTr("arquivo inválido"))
                }
            }
        }

        ColumnLayout {
            id: backupCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            SettingsSectionTitle { text: qsTr("Backup & Restauração Completa") }
            SettingsSectionHint { text: qsTr("Exporta ou restaura num clique todas as preferências da doca, barra superior, apps fixados, perfis e regras.") }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                SettingsActionBtn {
                    text: qsTr("Exportar Backup…")
                    highlighted: true
                    onClicked: exportBackupDlg.open()
                }
                SettingsActionBtn {
                    text: qsTr("Importar Backup…")
                    onClicked: importBackupDlg.open()
                }
                Item { Layout.fillWidth: true }
            }

            Label {
                visible: backupCard.statusMsg.length > 0
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: backupCard.statusMsg
                font.pixelSize: settingsWin.fsHint
                color: backupCard.statusError ? settingsWin.uiDanger : settingsWin.uiSuccess
            }
        }
    }

    // ENCERRAR A DOCA — accao destrutiva, longe dos botoes normais
    Rectangle {
        // So' no modo avancado, e ainda assim so' se a busca bater.
        visible: settingsWin.advancedMode && settingsWin.cardMatch("encerrar fechar sair desligar doca avancado")
        Layout.fillWidth: true
        implicitHeight: quitCol.implicitHeight + 24
        color: settingsWin.uiCardBg
        radius: settingsWin.uiCardRadius
        border.color: settingsWin.uiCardBorder

        ColumnLayout {
            id: quitCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            Label {
                text: qsTr("Encerrar a doca")
                font.weight: Font.DemiBold; font.pixelSize: settingsWin.fsTitle
                color: settingsWin.uiTextPrimary
            }
            Label {
                text: qsTr("Fecha a doca por completo. Para a trazer de volta, reinicie o serviço ou volte a executá-la.")
                font.pixelSize: settingsWin.fsHint
                color: settingsWin.uiTextSecondary
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }

                // Confirmacao em dois passos. Antes este botao
                // vivia no rodape, encostado ao "Restaurar
                // Padroes" e a dois do "Cancelar": um clique ao
                // lado fechava a doca sem aviso nenhum.
                SettingsActionBtn {
                    id: quitBtn
                    property bool armed: false
                    text: armed ? qsTr("Confirmar encerramento") : qsTr("Encerrar doca")
                    highlighted: armed
                    onClicked: {
                        if (armed) {
                            Qt.quit()
                        } else {
                            armed = true
                            quitDisarm.restart()
                        }
                    }
                    Timer {
                        id: quitDisarm
                        interval: 4000
                        onTriggered: quitBtn.armed = false
                    }
                }
            }
        }
    }

    // ATALHOS, REGRAS E AUTOMAÇÃO (REVELADOS PELO MODO AVANÇADO)
    Rectangle {
        visible: settingsWin.advancedMode && settingsWin.cardMatch("atalhos automacoes json avancado teclas agenda tema widgets regras comandos")
        Layout.fillWidth: true
        implicitHeight: advTweaksCol.implicitHeight + 24
        color: settingsWin.uiCardBg
        radius: settingsWin.uiCardRadius
        border.color: settingsWin.uiAccent

        ColumnLayout {
            id: advTweaksCol
            anchors.fill: parent
            anchors.margins: 12
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: settingsWin.spaceSm
                SettingsSectionTitle { text: qsTr("Atalhos, Automações e JSON Avançado") }
                SettingsAdvancedBadge {}
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Label { text: qsTr("Atalho alternar dock"); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                    TextField {
                        Layout.fillWidth: true
                        text: dock.liveToggleDockShortcut
                        onEditingFinished: if (text.trim().length > 0) dock.liveToggleDockShortcut = text.trim()
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Label { text: qsTr("Atalho abrir ajustes"); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                    TextField {
                        Layout.fillWidth: true
                        text: dock.liveOpenSettingsShortcut
                        onEditingFinished: if (text.trim().length > 0) dock.liveOpenSettingsShortcut = text.trim()
                    }
                }
            }

            CheckBox {
                text: qsTr("Tema dinâmico por app em foco")
                checked: dock.liveAutoThemeByActiveApp
                onToggled: dock.liveAutoThemeByActiveApp = checked
                palette.text: settingsWin.uiTextPrimary
            }

            CheckBox {
                text: qsTr("Agenda automática de tema")
                checked: dock.liveScheduleThemeEnabled
                onToggled: {
                    dock.liveScheduleThemeEnabled = checked
                    dock.applyScheduledThemeByClock()
                }
                palette.text: settingsWin.uiTextPrimary
            }

            RowLayout {
                Layout.fillWidth: true
                visible: dock.liveScheduleThemeEnabled
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Label { text: qsTr("Início do dia: %1h").arg(dock.liveDayStartHour); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                    Slider {
                        Layout.fillWidth: true; from: 0; to: 23; stepSize: 1; value: dock.liveDayStartHour; wheelEnabled: false
                        onMoved: { dock.liveDayStartHour = Math.round(value); dock.applyScheduledThemeByClock() }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Label { text: qsTr("Início da noite: %1h").arg(dock.liveNightStartHour); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                    Slider {
                        Layout.fillWidth: true; from: 0; to: 23; stepSize: 1; value: dock.liveNightStartHour; wheelEnabled: false
                        onMoved: { dock.liveNightStartHour = Math.round(value); dock.applyScheduledThemeByClock() }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                SettingsActionBtn { text: qsTr("Exportar perfis"); onClicked: taskBackend.writeUserJsonFile("profiles_export.json", dock.liveProfilesJson) }
                SettingsActionBtn {
                    text: qsTr("Importar perfis")
                    onClicked: {
                        const raw = taskBackend.readUserJsonFile("profiles_export.json")
                        if (raw !== "") dock.liveProfilesJson = raw
                    }
                }
                SettingsActionBtn { text: qsTr("Desfazer"); onClicked: dock.undoCustomization() }
                SettingsActionBtn { text: qsTr("Refazer"); onClicked: dock.redoCustomization() }
            }

            Label { text: qsTr("Widgets/Plugins leves (JSON array)"); font.weight: Font.DemiBold; font.pixelSize: settingsWin.fsBody; color: settingsWin.uiTextPrimary }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                SettingsActionBtn {
                    text: qsTr("+ Monitor")
                    onClicked: adicionarWidgetPreset({
                        name: qsTr("Monitor"),
                        icon: "utilities-system-monitor",
                        cmd: "plasma-systemmonitor"
                    })
                }
                SettingsActionBtn {
                    text: qsTr("+ Separador")
                    onClicked: adicionarWidgetPreset({
                        name: qsTr("Separador"),
                        icon: "draw-separator",
                        type: "separator"
                    })
                }
                SettingsActionBtn {
                    text: qsTr("+ Relógio")
                    onClicked: adicionarWidgetPreset({
                        name: qsTr("Relógio"),
                        icon: "clock",
                        type: "clock"
                    })
                }
            }
            SettingsJsonEditor {
                Layout.fillWidth: true
                Layout.preferredHeight: 64
                value: dock.liveWidgetsJson
                onEdited: (validJson) => dock.liveWidgetsJson = validJson
                placeholderText: "[{\"name\":\"CPU\",\"icon\":\"utilities-system-monitor\",\"cmd\":\"plasma-systemmonitor\"}]"
            }

            Label { text: qsTr("Regras por app (JSON)"); font.weight: Font.DemiBold; font.pixelSize: settingsWin.fsBody; color: settingsWin.uiTextPrimary }
            SettingsJsonEditor {
                Layout.fillWidth: true
                Layout.preferredHeight: 64
                value: dock.liveAppRulesJson
                onEdited: (validJson) => dock.liveAppRulesJson = validJson
                placeholderText: "{\"firefox\":{\"badgeText\":\"3\"}}"
            }

            Label { text: qsTr("Comandos custom por app (JSON)"); font.weight: Font.DemiBold; font.pixelSize: settingsWin.fsBody; color: settingsWin.uiTextPrimary }
            SettingsJsonEditor {
                Layout.fillWidth: true
                Layout.preferredHeight: 64
                value: dock.liveCustomCommandsJson
                onEdited: (validJson) => dock.liveCustomCommandsJson = validJson
                placeholderText: "{\"konsole\":[{\"label\":\"Abrir htop\",\"command\":\"konsole -e htop\"}]}"
            }
        }
    }
}
