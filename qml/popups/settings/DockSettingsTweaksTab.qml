import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Dialogs

ColumnLayout {
    id: tweaksTab

    required property var settingsWin
    required property var dock

    property string profileIoMsg: ""
    property bool profileIoError: false

    function hasSavedProfile(profileEntry, profilesJson) {
        try {
            const profiles = JSON.parse(profilesJson || "{}")
            if (!profiles || !profileEntry) return false
            if (typeof profileEntry === "string") {
                return Boolean(profiles[profileEntry])
            }
            if (profileEntry.key && profiles[profileEntry.key]) return true
            if (Array.isArray(profileEntry.legacyKeys)) {
                for (let i = 0; i < profileEntry.legacyKeys.length; ++i) {
                    if (profiles[profileEntry.legacyKeys[i]]) return true
                }
            }
            return false
        } catch (e) {
            return false
        }
    }

    // Durante a busca a aba so' aparece se algo nela bater;
    // caso contrario ficava um bloco vazio a ocupar o ecra.
    visible: settingsWin.searching ? settingsWin.cardMatch("ajustes efeitos magnetico onda animacao inercia perfil suave perfis rapidos trabalho gaming streaming salvar aplicar backup exportar importar restaurar atalhos automacoes json encerrar doca")
                                   : settingsWin.activeTab === 2
    Layout.fillWidth: true
    spacing: 16

    // ONDA E ANIMAÇÃO (BÁSICO)
    Rectangle {
        id: waveCard
        readonly property bool waveControlsActive: dock.liveMaxIconZoomPercent > 0.5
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

            LatteSliderRow {
                enabled: waveCard.waveControlsActive
                opacity: enabled ? 1.0 : 0.48
                labelText: qsTr("Intensidade da onda")
                valueText: Math.round(dock.liveWaveIntensity * 100) + "%"
                fromValue: 0.6
                toValue: 1.0
                stepValue: 0.02
                currentValue: dock.liveWaveIntensity
                uiTextPrimary: settingsWin.uiTextPrimary
                uiAccent: settingsWin.uiAccent
                settingsDark: settingsWin.settingsDark
                onMoved: (val) => dock.liveWaveIntensity = val
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    enabled: waveCard.waveControlsActive
                    opacity: enabled ? 1.0 : 0.48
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

            SettingsSectionHint {
                visible: !waveCard.waveControlsActive
                text: qsTr("Os controles da onda estão inativos porque o Zoom ao passar o mouse está em 0% (Aparência → Itens).")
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
                        model: [qsTr("Padrão"), qsTr("Vidro"), qsTr("Prateleira 3D"), qsTr("Hyprland")]
                        currentIndex: dock.liveBg3dStyle === 0 ? 0 : (dock.liveBg3dStyle === 4 ? 2 : (dock.liveBg3dStyle === 5 ? 3 : 1))
                        onActivated: {
                            dock.liveBg3dStyle = (currentIndex === 0 ? 0 : (currentIndex === 2 ? 4 : (currentIndex === 3 ? 5 : 3)))
                            if (dock.liveBg3dStyle === 5) {
                                dock.liveDockMargin = 0
                            }
                        }
                    }
                }

                CheckBox {
                    text: qsTr("Ícones monocromáticos")
                    checked: dock.liveMonochromeIcons
                    onToggled: dock.liveMonochromeIcons = checked
                    palette.text: settingsWin.uiTextPrimary
                }
            }

            LatteSliderRow {
                labelText: dockMarginLabelText()
                valueText: Math.round(dock.liveDockMargin) + " px"
                fromValue: 0
                toValue: 50
                stepValue: 1
                currentValue: dock.liveDockMargin
                uiTextPrimary: settingsWin.uiTextPrimary
                uiAccent: settingsWin.uiAccent
                settingsDark: settingsWin.settingsDark
                onMoved: (val) => dock.liveDockMargin = val
            }

            LatteSliderRow {
                labelText: qsTr("Brilho da borda")
                valueText: Math.round(dock.liveBorderGlow * 100) + "%"
                fromValue: 0.05
                toValue: 0.60
                stepValue: 0.01
                currentValue: dock.liveBorderGlow
                uiTextPrimary: settingsWin.uiTextPrimary
                uiAccent: settingsWin.uiAccent
                settingsDark: settingsWin.settingsDark
                onMoved: (val) => dock.liveBorderGlow = val
            }

            LatteSliderRow {
                labelText: qsTr("Deslocamento X")
                valueText: Math.round(dock.liveDockOffsetX) + " px"
                fromValue: -300
                toValue: 300
                stepValue: 1
                currentValue: dock.liveDockOffsetX
                uiTextPrimary: settingsWin.uiTextPrimary
                uiAccent: settingsWin.uiAccent
                settingsDark: settingsWin.settingsDark
                onMoved: (val) => dock.liveDockOffsetX = val
            }

            LatteSliderRow {
                labelText: qsTr("Deslocamento Y")
                valueText: Math.round(dock.liveDockOffsetY) + " px"
                fromValue: -300
                toValue: 300
                stepValue: 1
                currentValue: dock.liveDockOffsetY
                uiTextPrimary: settingsWin.uiTextPrimary
                uiAccent: settingsWin.uiAccent
                settingsDark: settingsWin.settingsDark
                onMoved: (val) => dock.liveDockOffsetY = val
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
                model: [
                    { key: "work", legacyKeys: ["Trabalho", "Work"], label: qsTr("Trabalho") },
                    { key: "gaming", legacyKeys: ["Gaming"], label: qsTr("Gaming") },
                    { key: "streaming", legacyKeys: ["Streaming"], label: qsTr("Streaming") }
                ]

                RowLayout {
                    id: profRow
                    required property var modelData
                    readonly property bool hasSaved: tweaksTab.hasSavedProfile(profRow.modelData, dock.liveProfilesJson)
                    property bool confirmOverwrite: false
                    property bool justSaved: false
                    Layout.fillWidth: true
                    spacing: 8

                    Timer {
                        id: confirmTimer
                        interval: 3500
                        repeat: false
                        onTriggered: profRow.confirmOverwrite = false
                    }

                    Timer {
                        id: savedTimer
                        interval: 1800
                        repeat: false
                        onTriggered: profRow.justSaved = false
                    }

                    Label {
                        text: profRow.modelData.label
                        color: settingsWin.uiTextPrimary
                        font.pixelSize: settingsWin.fsBody
                        Layout.preferredWidth: 110
                    }

                    Item { Layout.fillWidth: true }

                    SettingsActionBtn {
                        enabled: profRow.hasSaved
                        opacity: enabled ? 1.0 : 0.48
                        text: qsTr("Aplicar")
                        onClicked: settingsWin.aplicarPerfil(profRow.modelData.key, profRow.modelData.legacyKeys)
                    }
                    SettingsActionBtn {
                        highlighted: profRow.confirmOverwrite
                        text: profRow.confirmOverwrite ? qsTr("Sobrescrever?") : (profRow.justSaved ? qsTr("Salvo!") : qsTr("Salvar"))
                        onClicked: {
                            if (profRow.hasSaved && !profRow.confirmOverwrite) {
                                profRow.confirmOverwrite = true
                                confirmTimer.restart()
                            } else {
                                confirmTimer.stop()
                                profRow.confirmOverwrite = false
                                settingsWin.salvarPerfil(profRow.modelData.key, profRow.modelData.legacyKeys)
                                profRow.justSaved = true
                                savedTimer.restart()
                            }
                        }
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

            ColumnLayout {
                Layout.fillWidth: true
                visible: dock.liveScheduleThemeEnabled
                spacing: 8

                LatteSliderRow {
                    labelText: qsTr("Início do dia")
                    valueText: dock.liveDayStartHour + "h"
                    fromValue: 0
                    toValue: 23
                    stepValue: 1
                    currentValue: dock.liveDayStartHour
                    uiTextPrimary: settingsWin.uiTextPrimary
                    uiAccent: settingsWin.uiAccent
                    settingsDark: settingsWin.settingsDark
                    onMoved: (val) => { dock.liveDayStartHour = Math.round(val); dock.applyScheduledThemeByClock() }
                }

                LatteSliderRow {
                    labelText: qsTr("Início da noite")
                    valueText: dock.liveNightStartHour + "h"
                    fromValue: 0
                    toValue: 23
                    stepValue: 1
                    currentValue: dock.liveNightStartHour
                    uiTextPrimary: settingsWin.uiTextPrimary
                    uiAccent: settingsWin.uiAccent
                    settingsDark: settingsWin.settingsDark
                    onMoved: (val) => { dock.liveNightStartHour = Math.round(val); dock.applyScheduledThemeByClock() }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                SettingsActionBtn {
                    text: qsTr("Exportar perfis")
                    onClicked: {
                        const ok = taskBackend.writeUserJsonFile("profiles_export.json", dock.liveProfilesJson || "{}")
                        tweaksTab.profileIoError = !ok
                        tweaksTab.profileIoMsg = ok
                            ? qsTr("Perfis exportados para profiles_export.json.")
                            : qsTr("Falha ao gravar profiles_export.json.")
                    }
                }
                SettingsActionBtn {
                    text: qsTr("Importar perfis")
                    onClicked: {
                        const raw = taskBackend.readUserJsonFile("profiles_export.json")
                        if (!raw || raw.trim().length === 0) {
                            tweaksTab.profileIoError = true
                            tweaksTab.profileIoMsg = qsTr("Arquivo profiles_export.json não encontrado.")
                            return
                        }
                        try {
                            const parsed = JSON.parse(raw)
                            if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
                                tweaksTab.profileIoError = true
                                tweaksTab.profileIoMsg = qsTr("profiles_export.json não contém perfis válidos.")
                                return
                            }
                            dock.liveProfilesJson = raw
                            tweaksTab.profileIoError = false
                            tweaksTab.profileIoMsg = qsTr("Perfis importados de profiles_export.json.")
                        } catch (e) {
                            tweaksTab.profileIoError = true
                            tweaksTab.profileIoMsg = qsTr("Erro de JSON ao ler profiles_export.json.")
                        }
                    }
                }
                SettingsActionBtn { text: qsTr("Desfazer"); onClicked: dock.undoCustomization() }
                SettingsActionBtn { text: qsTr("Refazer"); onClicked: dock.redoCustomization() }
            }

            Label {
                visible: tweaksTab.profileIoMsg.length > 0
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: tweaksTab.profileIoMsg
                font.pixelSize: settingsWin.fsHint
                color: tweaksTab.profileIoError ? settingsWin.uiDanger : settingsWin.uiSuccess
            }

            Label { text: qsTr("Widgets/Plugins leves (JSON array)"); font.weight: Font.DemiBold; font.pixelSize: settingsWin.fsBody; color: settingsWin.uiTextPrimary }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                SettingsActionBtn {
                    text: qsTr("+ Monitor")
                    onClicked: settingsWin.adicionarWidgetPreset({
                        name: qsTr("Monitor"),
                        icon: "utilities-system-monitor",
                        cmd: "agildodock://sysmon"
                    })
                }
                SettingsActionBtn {
                    text: qsTr("+ Separador")
                    onClicked: settingsWin.adicionarWidgetPreset({
                        name: qsTr("Separador"),
                        icon: "draw-separator",
                        cmd: "__separator__",
                        type: "separator",
                        isSeparator: true
                    })
                }
                SettingsActionBtn {
                    text: qsTr("+ Relógio")
                    onClicked: settingsWin.adicionarWidgetPreset({
                        name: qsTr("Relógio"),
                        icon: "preferences-system-time",
                        cmd: "agildodock://clock",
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
