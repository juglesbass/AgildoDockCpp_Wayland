import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Window

// Janela de configurações completa — estilo moderno inspirado no Latte Dock.
Window {
    id: settingsWin

    required property var dock

    visible: false
    width: 880
    height: Math.min(720, Math.max(620, Screen.desktopAvailableHeight > 0 ? Screen.desktopAvailableHeight - 96 : 720))
    minimumWidth: 740
    maximumWidth: 1300
    minimumHeight: 620
    maximumHeight: 1000
    title: qsTr("Configurações — AgildoDock")

    readonly property bool settingsDark: dock.liveThemeMode === 0 || dock.liveThemeMode === 2 || dock.liveThemeMode === 3
    // Fundos translúcidos para o Hyprland borrar o que está atrás da janela.
    // As camadas se somam: conteúdo ~78%, cabeçalho/lateral/rodapé ~84% e
    // cards ~87% de cobertura (no tema claro, 82/87/90). Por isso o cabeçalho
    // e os cards têm alfa próprio baixo: eles ficam por cima do fundo da
    // janela. Formato #AARRGGBB.
    readonly property color uiBgColor: settingsDark ? "#C716181F" : "#D1F0F2F5"
    readonly property color uiHeaderBg: settingsDark ? "#46101218" : "#47E4E7EC"
    readonly property color uiCardBg: settingsDark ? "#681E2129" : "#6BFFFFFF"
    // Borda quase invisivel: o card passa a separar-se do fundo pelo contraste
    // e pela sombra, nao por um risco duro de 1px. Ver uiCardRadius.
    readonly property color uiCardBorder: settingsDark ? "#282C36" : "#D0D5DD"
    readonly property color uiTextPrimary: settingsDark ? "#F3F4F6" : "#111827"
    readonly property color uiTextSecondary: settingsDark ? "#9AA1AE" : "#6B7280"

    // O destaque vem da MESMA paleta que a doca usa, em vez de um azul cravado.
    // Antes o utilizador escolhia "Destaque: Roxo" e a propria janela onde fez a
    // escolha continuava azul -- a unica peca do sistema que ignorava a opcao.
    readonly property color uiAccent: dock.accentIdle
    readonly property color uiAccentSoft: dock.accentFocus
    // Texto sobre o destaque: as cinco cores da paleta sao claras, por isso o
    // contraste vem de escurecer, nao de branco por cima.
    readonly property color uiAccentActiveText: "#14161B"

    // ---- Escala tipografica -------------------------------------------------
    // Havia 32 usos de 12px e 11 de 14px: praticamente dois niveis para titulo,
    // rotulo, valor e descricao, todos a competir. Tres degraus claros bastam.
    readonly property int fsTitle: 15    // titulo de seccao
    readonly property int fsBody: 13     // rotulo de controlo
    readonly property int fsHint: 12     // descricao, valores, auxiliar

    // Cantos mais macios e sombra em vez de borda dura.
    readonly property int uiCardRadius: 14

    // ---- Escala de espaco (grid de 4px) -----------------------------------
    // Antes os valores 4/8/10/12/16/20/24 estavam espalhados sem regra; uma
    // escala pequena mantem ritmo visual e torna ajustes futuros triviais.
    readonly property int spaceXs: 4
    readonly property int spaceSm: 8
    readonly property int spaceMd: 12
    readonly property int spaceLg: 16
    readonly property int spaceXl: 20
    // padding interno dos cards e espaco entre elementos dentro deles
    readonly property int cardPadding: spaceMd
    readonly property int cardSpacing: 10
    // cantos pequenos (botoes, campos, selos) vs cantos de card
    readonly property int radiusSm: 6
    readonly property int radiusMd: spaceSm

    // ---- Cores de estado (semanticas, nao cravadas no uso) ----------------
    readonly property color uiSuccess: "#22C55E"
    readonly property color uiDanger: "#EF4444"
    readonly property color uiWarning: "#F59E0B"

    color: uiBgColor
    flags: Qt.Window | Qt.WindowTitleHint | Qt.WindowCloseButtonHint
    transientParent: null

    function syncWindowBlur() {
        if (!visible || typeof taskBackend === "undefined" || !taskBackend) {
            return
        }
        taskBackend.enableWindowBlur(settingsWin, true)
    }

    Timer {
        id: settingsBlurSettleTimer
        interval: 50
        repeat: false
        onTriggered: settingsWin.syncWindowBlur()
    }

    Component.onCompleted: {
        if (visible) {
            syncWindowBlur()
            Qt.callLater(syncWindowBlur)
            settingsBlurSettleTimer.restart()
        }
    }

    onActiveChanged: if (active && visible) syncWindowBlur()
    onWidthChanged: if (visible) syncWindowBlur()
    onHeightChanged: if (visible) syncWindowBlur()

    property bool _closingByApply: false

    onClosing: {
        // Fechar pelo X ou por "Cancelar" descarta alterações não aplicadas;
        // apenas "Aplicar & Fechar" grava antes de fechar.
        if (!_closingByApply) {
            carregarValores()
        }
        _closingByApply = false
    }

    // 0: Comportamento, 1: Aparência, 2: Ajustes & Efeitos, 3: Barra Superior
    property int activeTab: 0

    // ---- Busca -------------------------------------------------------------
    // Sao 54 controlos espalhados por quatro abas, mais os que o modo avancado
    // revela. Sem busca, encontrar uma opcao concreta obrigava a percorrer tudo.
    property string searchText: ""
    readonly property bool searching: searchText.trim().length > 0

    // Enquanto se procura, as quatro abas ficam visiveis ao mesmo tempo: a
    // opcao pode estar em qualquer uma, e obrigar a adivinhar qual derrotava o efeito.
    function cardMatch(terms) {
        if (!searching)
            return true
        const q = searchText.trim().toLowerCase()
        return terms.toLowerCase().indexOf(q) !== -1
    }
    property bool advancedMode: false

    // ---- Titulo de seccao -------------------------------------------------
    // Um unico estilo de titulo em todas as abas. Antes havia quatro mistos:
    // 15px DemiBold, 18px bold, fsBody+Medium e fsHint+bold a competir.
    component SectionTitle: Label {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        font.weight: Font.DemiBold
        font.pixelSize: settingsWin.fsTitle
        color: settingsWin.uiTextPrimary
    }

    // ---- Linha de contexto sob o titulo da seccao -------------------------
    // As opcoes eram rotulos nus: "Desviar da Janela Ativa" nao diz o que faz
    // nem em que difere de "Desviar de Maximizadas". Alem de esclarecer,
    // preenche com algo util o espaco que sobrava nas abas.
    component SectionHint: Label {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        font.pixelSize: settingsWin.fsHint
        color: settingsWin.uiTextSecondary
        Layout.bottomMargin: 2
    }

    // ---- Selo "Avancado" --------------------------------------------------
    // Repetido antes tres vezes com largura fixa 70 e texto branco cravado;
    // numa paleta clara o contraste vem de escurecer, nao de branco por cima.
    component AdvancedBadge: Rectangle {
        radius: 4
        color: settingsWin.uiAccent
        implicitWidth: badgeLabel.implicitWidth + 2 * settingsWin.spaceSm
        implicitHeight: 18
        Text {
            id: badgeLabel
            anchors.centerIn: parent
            text: qsTr("Avançado")
            font.pixelSize: 10
            font.weight: Font.DemiBold
            color: settingsWin.uiAccentActiveText
        }
    }

    // ---- Separador interno de card ----------------------------------------
    component SettingsDivider: Rectangle {
        Layout.fillWidth: true
        height: 1
        color: settingsWin.uiCardBorder
        opacity: 0.6
    }

    // ---- Card de seccao ---------------------------------------------------
    // O mesmo bloco repetido dezenas de vezes: fundo, raio, borda, padding
    // 12 e spacing 10/12. Um so' componente mantem ritmo visual e torna o
    // ajuste futuro trivial. `advanced` marca cards so' do modo avancado.
    component SettingsCard: Rectangle {
        id: cardRoot
        default property alias contentData: cardBody.data
        property alias bodySpacing: cardBody.spacing
        property bool advanced: false
        property string searchTerms: ""

        Layout.fillWidth: true
        implicitHeight: cardBody.implicitHeight + 2 * settingsWin.cardPadding
        color: settingsWin.uiCardBg
        radius: settingsWin.uiCardRadius
        border.width: 1
        border.color: advanced ? settingsWin.uiAccent : settingsWin.uiCardBorder
        visible: (!advanced || settingsWin.advancedMode) && settingsWin.cardMatch(searchTerms)

        ColumnLayout {
            id: cardBody
            anchors.fill: parent
            anchors.margins: settingsWin.cardPadding
            spacing: settingsWin.cardSpacing
        }
    }

    // ---- Amostra de cor clicavel + campo hex ------------------------------
    // So' havia o campo hex. Numa aba chamada "Aparencia", escolher cor
    // escrevendo #14161A e' o oposto de pratico: nao se ve' o que se esta' a
    // escolher ate' confirmar. O hex fica, para quem quer colar um valor exacto.
    component ColorField: ColumnLayout {
        id: cf
        property string label: ""
        property string value: "#000000"
        signal edited(string novaCor)

        function isValidHex(str) {
            return /^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(str)
        }

        spacing: 4

        Label { text: cf.label; color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Rectangle {
                width: 30; height: 30; radius: 6
                color: "#22262E"
                border.width: 1
                border.color: settingsWin.uiCardBorder
                clip: true

                // Xadrez sutil por trás para tornar cores translúcidas (#AARRGGBB) visíveis.
                Canvas {
                    anchors.fill: parent
                    anchors.margins: 1
                    onPaint: {
                        const ctx = getContext("2d")
                        const t = 6
                        ctx.clearRect(0, 0, width, height)
                        for (let y = 0; y < height; y += t) {
                            for (let x = 0; x < width; x += t) {
                                ctx.fillStyle = ((x / t + y / t) % 2 === 0) ? "#4B5563" : "#1F2937"
                                ctx.fillRect(x, y, t, t)
                            }
                        }
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 1
                    radius: 5
                    color: cf.isValidHex(cf.value) ? cf.value : "#000000"
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        corDlg.selectedColor = cf.isValidHex(cf.value) ? cf.value : "#000000"
                        corDlg.open()
                    }
                }
            }

            TextField {
                id: hexField
                Layout.fillWidth: true
                text: cf.value
                onTextEdited: {
                    const t = text.trim()
                    if (cf.isValidHex(t) && t.toUpperCase() !== cf.value.toUpperCase()) {
                        cf.edited(t.toUpperCase())
                    }
                }
                onEditingFinished: {
                    const t = text.trim()
                    if (cf.isValidHex(t)) {
                        const norm = t.toUpperCase()
                        text = norm
                        if (norm !== cf.value.toUpperCase())
                            cf.edited(norm)
                    } else {
                        text = cf.value
                    }
                }
            }
        }

        ColorDialog {
            id: corDlg
            options: ColorDialog.ShowAlphaChannel
            selectedColor: cf.isValidHex(cf.value) ? cf.value : "#000000"
            // Em Qt 6, selectedColor.toString() já devolve #RRGGBB (opaco) ou #AARRGGBB (com alfa).
            onAccepted: cf.edited(selectedColor.toString().toUpperCase())
        }
    }

    component ActionBtn: Rectangle {
        id: btnRoot
        property string text: ""
        property bool highlighted: false
        signal clicked()

        implicitWidth: Math.max(92, btnText.implicitWidth + 24)
        implicitHeight: 34
        radius: settingsWin.radiusSm
        color: highlighted ? (btnMouse.pressed ? Qt.darker(settingsWin.uiAccent, 1.2) : settingsWin.uiAccent)
                           : (btnMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.06))
        border.color: highlighted ? settingsWin.uiAccent : (btnMouse.containsMouse ? settingsWin.uiAccent : settingsWin.uiCardBorder)
        border.width: 1

        // Teclado + leitor de ecra, como em SegmentedButton.
        activeFocusOnTab: true
        Keys.onSpacePressed: btnRoot.clicked()
        Keys.onReturnPressed: btnRoot.clicked()
        Keys.onEnterPressed: btnRoot.clicked()
        Accessible.role: Accessible.Button
        Accessible.name: btnRoot.text
        Accessible.onPressAction: btnRoot.clicked()

        Behavior on color { ColorAnimation { duration: 100 } }

        Text {
            id: btnText
            anchors.centerIn: parent
            text: btnRoot.text
            // A paleta de destaque e' clara: contraste vem de escurecer, nao
            // de branco por cima (igual a SegmentedButton).
            color: highlighted ? settingsWin.uiAccentActiveText : (btnMouse.containsMouse ? settingsWin.uiAccent : settingsWin.uiTextPrimary)
            font.pixelSize: settingsWin.fsHint
            font.weight: highlighted || btnMouse.containsMouse ? Font.DemiBold : Font.Normal
        }

        MouseArea {
            id: btnMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            z: 10
            onClicked: btnRoot.clicked()
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: -2
            radius: btnRoot.radius + 2
            color: "transparent"
            border.width: 2
            border.color: settingsWin.uiAccent
            visible: btnRoot.activeFocus
            z: 11
        }
    }

    // ---- Botao segmentado reutilizavel ------------------------------------
    component SegmentedButton: Rectangle {
        id: segBtn
        property string labelText: ""
        property bool selected: false
        signal clicked()

        implicitHeight: 32
        // implicitWidth existe para o botao tambem funcionar fora de um Layout.
        // Com apenas Layout.fillWidth, dentro de um Flow -- que nao e' Layout --
        // a largura ficava em zero e os botoes desapareciam da janela.
        implicitWidth: Math.max(92, segLabel.implicitWidth + 28)
        Layout.fillWidth: true
        radius: settingsWin.radiusSm
        color: selected ? settingsWin.uiAccent : (mouseArea.containsMouse ? (settingsWin.settingsDark ? "#2E3646" : "#E5E7EB") : "transparent")
        border.color: selected ? settingsWin.uiAccent : (settingsWin.settingsDark ? "#3A4559" : "#D1D5DB")
        border.width: selected ? 0 : 1

        // Botoes custom tambem precisam de teclado: Tab + Espaco/Enter, com
        // anel de foco visivel; e nome acessivel + estado para leitores.
        activeFocusOnTab: true
        Keys.onSpacePressed: segBtn.clicked()
        Keys.onReturnPressed: segBtn.clicked()
        Keys.onEnterPressed: segBtn.clicked()
        Accessible.role: Accessible.Button
        Accessible.name: segBtn.labelText
        Accessible.checked: segBtn.selected
        Accessible.onPressAction: segBtn.clicked()

        Behavior on color { ColorAnimation { duration: 120 } }

        RowLayout {
            anchors.centerIn: parent
            spacing: 4
            Text {
                id: segLabel
                text: segBtn.labelText
                color: segBtn.selected ? settingsWin.uiAccentActiveText : settingsWin.uiTextPrimary
                font.pixelSize: settingsWin.fsHint
                font.weight: segBtn.selected ? Font.DemiBold : Font.Normal
            }
        }

        MouseArea {
            id: mouseArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: segBtn.clicked()
        }

        // Anel de foco
        Rectangle {
            anchors.fill: parent
            anchors.margins: -2
            radius: segBtn.radius + 2
            color: "transparent"
            border.width: 2
            border.color: settingsWin.uiAccent
            visible: segBtn.activeFocus
            z: 1
        }
    }

    // Componente de seletor numérico compacto (ms delay)
    component DelayControl: RowLayout {
        id: delayCtrl
        property string labelText: ""
        property int delayValue: 0
        property int step: 50
        property int minValue: 0
        property int maxValue: 3000
        signal valueUpdated(int newValue)

        spacing: 8

        Label {
            text: delayCtrl.labelText
            color: settingsWin.uiTextSecondary
            font.pixelSize: settingsWin.fsHint
        }

        Rectangle {
            height: 30
            width: 120
            color: settingsWin.settingsDark ? "#13151A" : "#E4E7EC"
            radius: 6
            border.color: settingsWin.uiCardBorder
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 4
                spacing: 4

                Text {
                    text: delayCtrl.delayValue + " ms"
                    color: settingsWin.uiTextPrimary
                    font.pixelSize: settingsWin.fsHint
                    font.weight: Font.DemiBold
                    Layout.fillWidth: true
                }

                Rectangle {
                    width: 20; height: 20; radius: 4
                    color: minusMouse.containsMouse ? (settingsWin.settingsDark ? "#323B4A" : "#D1D5DB") : "transparent"
                    Text { text: "-"; anchors.centerIn: parent; color: settingsWin.uiTextPrimary; font.weight: Font.DemiBold }
                    activeFocusOnTab: true
                    Keys.onSpacePressed: delayCtrl.valueUpdated(Math.max(delayCtrl.minValue, delayCtrl.delayValue - delayCtrl.step))
                    Keys.onReturnPressed: delayCtrl.valueUpdated(Math.max(delayCtrl.minValue, delayCtrl.delayValue - delayCtrl.step))
                    Accessible.role: Accessible.Button
                    Accessible.name: delayCtrl.labelText + ": " + qsTr("Diminuir")
                    MouseArea { id: minusMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: delayCtrl.valueUpdated(Math.max(delayCtrl.minValue, delayCtrl.delayValue - delayCtrl.step)) }
                }

                Rectangle {
                    width: 20; height: 20; radius: 4
                    color: plusMouse.containsMouse ? (settingsWin.settingsDark ? "#323B4A" : "#D1D5DB") : "transparent"
                    Text { text: "+"; anchors.centerIn: parent; color: settingsWin.uiTextPrimary; font.weight: Font.DemiBold }
                    activeFocusOnTab: true
                    Keys.onSpacePressed: delayCtrl.valueUpdated(Math.min(delayCtrl.maxValue, delayCtrl.delayValue + delayCtrl.step))
                    Keys.onReturnPressed: delayCtrl.valueUpdated(Math.min(delayCtrl.maxValue, delayCtrl.delayValue + delayCtrl.step))
                    Accessible.role: Accessible.Button
                    Accessible.name: delayCtrl.labelText + ": " + qsTr("Aumentar")
                    MouseArea { id: plusMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: delayCtrl.valueUpdated(Math.min(delayCtrl.maxValue, delayCtrl.delayValue + delayCtrl.step)) }
                }
            }
        }
    }
    // Editor JSON com validação ao vivo (só propaga JSON sintaticamente válido)
    component JsonEditor: Rectangle {
        id: jsonEditor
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

        color: settingsWin.settingsDark ? "#13151A" : "#FFFFFF"
        radius: settingsWin.radiusSm
        border.color: jsonEditor.jsonValid ? settingsWin.uiCardBorder : settingsWin.uiDanger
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
                color: settingsWin.uiTextPrimary
                wrapMode: TextEdit.WrapAnywhere
                font.pixelSize: settingsWin.fsHint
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
            color: settingsWin.uiTextSecondary
            wrapMode: Text.WrapAnywhere
            visible: editor.text.length === 0
            font.pixelSize: 11
        }
    }

    function dockMarginLabelText() {
        switch (dock.liveDockEdge) {
        case 1: return qsTr("Margem superior")
        case 2: return qsTr("Margem esquerda")
        case 3: return qsTr("Margem direita")
        default: return qsTr("Margem inferior")
        }
    }

    readonly property var screenOptionsModel: {
        var opts = [
            { value: "", label: qsTr("Monitor Principal (Automático)") },
            { value: "__active__", label: qsTr("Seguir Monitor Ativo") }
        ]
        var list = (typeof taskBackend !== "undefined" && taskBackend && taskBackend.availableScreens) ? taskBackend.availableScreens : []
        for (var i = 0; i < list.length; ++i) {
            var sc = list[i]
            if (!sc || !sc.name) continue
            var res = (sc.width > 0 && sc.height > 0) ? (" (" + sc.width + "×" + sc.height + ")") : ""
            var prim = sc.primary === true ? (" — " + qsTr("Principal")) : ""
            opts.push({ value: String(sc.name), label: String(sc.name) + res + prim })
        }
        return opts
    }

    function carregarValores() {
        dock.liveScaleFactor = dock.appSettings.scaleFactor
        dock.liveIconSpacing = dock.appSettings.iconSpacing
        dock.liveDockMargin = dock.appSettings.dockMargin
        dock.liveBgOpacity = dock.appSettings.bgOpacity
        dock.liveGlassLens = dock.appSettings.glassLens
        dock.liveGlassLensIntensity = dock.appSettings.glassLensIntensity
        dock.liveAppMenuIconSize = dock.appSettings.appMenuIconSize
        dock.liveMinIconSize = dock.appSettings.minIconSize
        dock.liveMaxIconSize = Math.max(dock.appSettings.minIconSize, dock.appSettings.maxIconSize)
        dock.clampMaxIconSizeForZoomCap()
        dock.liveThemeMode = dock.appSettings.themeMode
        dock.liveAccentMode = dock.appSettings.accentMode
        dock.liveWaveIntensity = Math.max(0.6, Math.min(1.0, dock.appSettings.waveIntensity))
        dock.liveDockRadius = dock.appSettings.dockRadius
        dock.liveDockThickness = dock.appSettings.dockThickness !== undefined ? dock.appSettings.dockThickness : 68.0
        dock.liveMonochromeIcons = dock.appSettings.monochromeIcons
        dock.liveIndicatorStyle = dock.appSettings.indicatorStyle
        dock.liveIndicatorScale = dock.appSettings.indicatorScale
        dock.liveBg3dStyle = dock.normalizeBg3dStyle(dock.appSettings.bg3dStyle)
        dock.liveGradientColorA = dock.appSettings.gradientColorA
        dock.liveGradientColorB = dock.appSettings.gradientColorB
        dock.liveGradientColorC = dock.appSettings.gradientColorC
        dock.liveGradientMix = dock.appSettings.gradientMix
        dock.liveBorderWidth = dock.appSettings.borderWidth
        dock.liveBorderGlow = dock.appSettings.borderGlow
        dock.liveShadowStrength = dock.appSettings.shadowStrength
        dock.liveAnimationProfile = dock.appSettings.animationProfile
        dock.liveWaveRadiusFactor = dock.appSettings.waveRadiusFactor
        dock.liveWaveFalloff = dock.appSettings.waveFalloff
        dock.liveWaveInertia = dock.appSettings.waveInertia !== undefined ? dock.appSettings.waveInertia : 1
        dock.liveLaunchBounceIntensity = dock.appSettings.launchBounceIntensity
        dock.liveAutoThemeByActiveApp = dock.appSettings.autoThemeByActiveApp
        dock.liveFollowSystemTheme = dock.appSettings.followSystemTheme === true
        dock.liveDockEditMode = dock.appSettings.dockEditMode
        dock.liveDockEdge = dock.appSettings.dockEdge
        dock.liveDockScreenName = dock.appSettings.dockScreenName !== undefined ? String(dock.appSettings.dockScreenName) : ""
        dock.liveDockOffsetX = dock.appSettings.dockOffsetX
        dock.liveDockOffsetY = dock.appSettings.dockOffsetY
        dock.liveLeftClickAction = dock.appSettings.leftClickAction
        dock.liveMiddleClickAction = dock.appSettings.middleClickAction
        dock.liveRightClickAction = dock.appSettings.rightClickAction
        dock.liveToggleDockShortcut = dock.appSettings.toggleDockShortcut
        dock.liveOpenSettingsShortcut = dock.appSettings.openSettingsShortcut
        dock.liveScheduleThemeEnabled = dock.appSettings.scheduleThemeEnabled
        dock.liveDayThemeMode = dock.appSettings.dayThemeMode
        dock.liveNightThemeMode = dock.appSettings.nightThemeMode
        dock.liveNightStartHour = dock.appSettings.nightStartHour
        dock.liveDayStartHour = dock.appSettings.dayStartHour
        dock.liveProfilesJson = dock.appSettings.profilesJson
        dock.liveAppRulesJson = dock.appSettings.appRulesJson
        dock.liveCustomCommandsJson = dock.appSettings.customCommandsJson
        dock.liveWidgetsJson = dock.appSettings.userWidgetsJson
        dock.livePresetName = dock.appSettings.presetName

        dock.liveBehaviorAutoHide = dock.appSettings.behaviorAutoHide
        dock.liveBehaviorDodgeWindows = dock.appSettings.behaviorDodgeWindows
        dock.liveBehaviorHideInFullscreen = dock.appSettings.behaviorHideInFullscreen !== undefined ? dock.appSettings.behaviorHideInFullscreen : true
        dock.liveBehaviorKeepAppsFocused = dock.appSettings.behaviorKeepAppsFocused
        dock.liveBehaviorWindowOverviewOnRefocus = dock.appSettings.behaviorWindowOverviewOnRefocus
        dock.liveBehaviorShowUnpinnedApps = dock.appSettings.behaviorShowUnpinnedApps
        dock.liveBehaviorRememberRecentApps = dock.appSettings.behaviorRememberRecentApps
        dock.liveBehaviorFilterCurrentDesktop = dock.appSettings.behaviorFilterCurrentDesktop === true
        dock.liveBehaviorAutoHideDelayMs = dock.appSettings.behaviorAutoHideDelayMs
        dock.liveScrollWheelAction = dock.appSettings.scrollWheelAction
        dock.liveDownloadProgressDisplayMode = dock.appSettings.downloadProgressDisplayMode
        dock.liveMinimizedWindowsPosition = dock.appSettings.minimizedWindowsPosition !== undefined ? dock.appSettings.minimizedWindowsPosition : 2
        dock.liveShowWindowPreviews = dock.appSettings.showWindowPreviews !== undefined ? dock.appSettings.showWindowPreviews : false
        dock.liveTopBarEnabled = dock.appSettings.topBarEnabled !== undefined ? dock.appSettings.topBarEnabled : true
        dock.liveTopBarStyle = dock.appSettings.topBarStyle !== undefined ? dock.appSettings.topBarStyle : 0
        dock.liveTopBarHeight = dock.appSettings.topBarHeight !== undefined ? dock.appSettings.topBarHeight : 26
        dock.liveTopBarOpacity = dock.appSettings.topBarOpacity !== undefined ? dock.appSettings.topBarOpacity : 0.24
        dock.liveTopBarClockPosition = dock.appSettings.topBarClockPosition !== undefined ? dock.appSettings.topBarClockPosition : 0
        dock.liveTopBarShowGlobalMenu = dock.appSettings.topBarShowGlobalMenu !== undefined ? dock.appSettings.topBarShowGlobalMenu : true
        dock.liveTopBarShowTray = dock.appSettings.topBarShowTray !== undefined ? dock.appSettings.topBarShowTray : true
        dock.liveTopBarShowMedia = dock.appSettings.topBarShowMedia !== undefined ? dock.appSettings.topBarShowMedia : true
        dock.liveTopBarShowWorkspaces = dock.appSettings.topBarShowWorkspaces !== undefined ? dock.appSettings.topBarShowWorkspaces : true
        dock.liveTopBarShowSeconds = dock.appSettings.topBarShowSeconds === true
        dock.liveTopBarHideInFullscreen = dock.appSettings.topBarHideInFullscreen !== undefined ? dock.appSettings.topBarHideInFullscreen : true
        dock.liveTopBarDodgeMaximized = dock.appSettings.topBarDodgeMaximized === true
        dock.liveTopBarAutoHide = dock.appSettings.topBarAutoHide === true
        dock.liveTopBarShowSearch = dock.appSettings.topBarShowSearch !== undefined ? dock.appSettings.topBarShowSearch : true
        dock.liveTopBarShowNotifications = dock.appSettings.topBarShowNotifications !== undefined ? dock.appSettings.topBarShowNotifications : true
        dock.liveTopBarAdaptiveContrast = dock.appSettings.topBarAdaptiveContrast !== undefined ? dock.appSettings.topBarAdaptiveContrast : true
        dock.liveTopBarRevealDelayMs = Math.max(0, Math.min(500, dock.appSettings.topBarRevealDelayMs !== undefined ? dock.appSettings.topBarRevealDelayMs : 180))
        dock.liveTopBarShowHardwareMonitor = dock.appSettings.topBarShowHardwareMonitor !== undefined ? dock.appSettings.topBarShowHardwareMonitor : true
        dock.liveTopBarShowOsd = dock.appSettings.topBarShowOsd !== undefined ? dock.appSettings.topBarShowOsd : true
        dock.liveTopBarShowWeather = dock.appSettings.topBarShowWeather === true
        dock.liveTopBarWeatherCity = dock.appSettings.topBarWeatherCity !== undefined ? String(dock.appSettings.topBarWeatherCity) : ""
        taskBackend.windowOverviewOnRefocus = dock.liveBehaviorWindowOverviewOnRefocus
        taskBackend.filterByCurrentDesktop = dock.liveBehaviorFilterCurrentDesktop
        taskBackend.setDownloadProgressDisplayMode(dock.liveDownloadProgressDisplayMode)
        dock.syncGlobalShortcuts()
    }

    // Separado do aplicarValores() para existir um "Aplicar" que nao fecha.
    // O corpo e' o mesmo; a diferenca e' so' o fecho no fim daquele.
    function gravarValores() {
        try {
            var minSz = dock.liveMinIconSize
            var maxSz = Math.max(minSz, Math.min(dock.liveMaxIconSize, minSz * 2.0))
            dock.liveMaxIconSize = maxSz

            dock.appSettings.scaleFactor = dock.liveScaleFactor
            dock.appSettings.iconSpacing = dock.liveIconSpacing
            dock.appSettings.dockMargin = dock.liveDockMargin
            dock.appSettings.bgOpacity = dock.liveBgOpacity
            dock.appSettings.glassLens = dock.liveGlassLens
            dock.appSettings.glassLensIntensity = dock.liveGlassLensIntensity
            dock.appSettings.appMenuIconSize = dock.liveAppMenuIconSize
            dock.appSettings.minIconSize = minSz
            dock.appSettings.maxIconSize = maxSz
            dock.appSettings.themeMode = dock.liveThemeMode
            dock.appSettings.accentMode = dock.liveAccentMode
            dock.appSettings.waveIntensity = dock.liveWaveIntensity
            dock.appSettings.dockRadius = dock.liveDockRadius
            dock.appSettings.dockThickness = dock.liveDockThickness
            dock.appSettings.monochromeIcons = dock.liveMonochromeIcons
            dock.appSettings.indicatorStyle = dock.liveIndicatorStyle
            dock.appSettings.indicatorScale = dock.liveIndicatorScale
            dock.appSettings.bg3dStyle = dock.liveBg3dStyle
            dock.appSettings.gradientColorA = dock.liveGradientColorA
            dock.appSettings.gradientColorB = dock.liveGradientColorB
            dock.appSettings.gradientColorC = dock.liveGradientColorC
            dock.appSettings.gradientMix = dock.liveGradientMix
            dock.appSettings.borderWidth = dock.liveBorderWidth
            dock.appSettings.borderGlow = dock.liveBorderGlow
            dock.appSettings.shadowStrength = dock.liveShadowStrength
            dock.appSettings.animationProfile = dock.liveAnimationProfile
            dock.appSettings.waveRadiusFactor = dock.liveWaveRadiusFactor
            dock.appSettings.waveFalloff = dock.liveWaveFalloff
            dock.appSettings.waveInertia = dock.liveWaveInertia
            dock.appSettings.launchBounceIntensity = dock.liveLaunchBounceIntensity
            dock.appSettings.autoThemeByActiveApp = dock.liveAutoThemeByActiveApp
            dock.appSettings.followSystemTheme = dock.liveFollowSystemTheme
            dock.appSettings.dockEditMode = dock.liveDockEditMode
            dock.appSettings.dockEdge = dock.liveDockEdge
            dock.appSettings.dockScreenName = dock.liveDockScreenName
            dock.appSettings.dockOffsetX = dock.liveDockOffsetX
            dock.appSettings.dockOffsetY = dock.liveDockOffsetY
            dock.appSettings.leftClickAction = dock.liveLeftClickAction
            dock.appSettings.middleClickAction = dock.liveMiddleClickAction
            dock.appSettings.rightClickAction = dock.liveRightClickAction
            dock.appSettings.toggleDockShortcut = dock.liveToggleDockShortcut
            dock.appSettings.openSettingsShortcut = dock.liveOpenSettingsShortcut
            dock.appSettings.scheduleThemeEnabled = dock.liveScheduleThemeEnabled
            dock.appSettings.dayThemeMode = dock.liveDayThemeMode
            dock.appSettings.nightThemeMode = dock.liveNightThemeMode
            dock.appSettings.nightStartHour = dock.liveNightStartHour
            dock.appSettings.dayStartHour = dock.liveDayStartHour
            dock.appSettings.profilesJson = dock.liveProfilesJson
            dock.appSettings.appRulesJson = dock.liveAppRulesJson
            dock.appSettings.customCommandsJson = dock.liveCustomCommandsJson
            dock.appSettings.userWidgetsJson = dock.liveWidgetsJson
            dock.appSettings.presetName = dock.livePresetName

            dock.appSettings.behaviorAutoHide = dock.liveBehaviorAutoHide
            dock.appSettings.behaviorDodgeWindows = dock.liveBehaviorDodgeWindows
            dock.appSettings.behaviorHideInFullscreen = dock.liveBehaviorHideInFullscreen
            dock.appSettings.behaviorKeepAppsFocused = dock.liveBehaviorKeepAppsFocused
            dock.appSettings.behaviorWindowOverviewOnRefocus = dock.liveBehaviorWindowOverviewOnRefocus
            dock.appSettings.behaviorShowUnpinnedApps = dock.liveBehaviorShowUnpinnedApps
            dock.appSettings.behaviorRememberRecentApps = dock.liveBehaviorRememberRecentApps
            dock.appSettings.behaviorFilterCurrentDesktop = dock.liveBehaviorFilterCurrentDesktop
            dock.appSettings.behaviorAutoHideDelayMs = dock.liveBehaviorAutoHideDelayMs
            dock.appSettings.scrollWheelAction = dock.liveScrollWheelAction
            dock.appSettings.downloadProgressDisplayMode = dock.liveDownloadProgressDisplayMode
            dock.appSettings.minimizedWindowsPosition = dock.liveMinimizedWindowsPosition
            dock.appSettings.showWindowPreviews = dock.liveShowWindowPreviews
            dock.appSettings.topBarEnabled = dock.liveTopBarEnabled
            dock.appSettings.topBarStyle = dock.liveTopBarStyle
            dock.appSettings.topBarHeight = dock.liveTopBarHeight
            dock.appSettings.topBarOpacity = dock.liveTopBarOpacity
            dock.appSettings.topBarClockPosition = dock.liveTopBarClockPosition
            dock.appSettings.topBarShowGlobalMenu = dock.liveTopBarShowGlobalMenu
            dock.appSettings.topBarShowTray = dock.liveTopBarShowTray
            dock.appSettings.topBarShowMedia = dock.liveTopBarShowMedia
            dock.appSettings.topBarShowWorkspaces = dock.liveTopBarShowWorkspaces
            dock.appSettings.topBarShowSeconds = dock.liveTopBarShowSeconds
            dock.appSettings.topBarHideInFullscreen = dock.liveTopBarHideInFullscreen
            dock.appSettings.topBarDodgeMaximized = dock.liveTopBarDodgeMaximized
            dock.appSettings.topBarAutoHide = dock.liveTopBarAutoHide
            dock.appSettings.topBarShowSearch = dock.liveTopBarShowSearch
            dock.appSettings.topBarShowNotifications = dock.liveTopBarShowNotifications
            dock.appSettings.topBarAdaptiveContrast = dock.liveTopBarAdaptiveContrast
            dock.appSettings.topBarRevealDelayMs = dock.liveTopBarRevealDelayMs
            dock.appSettings.topBarShowHardwareMonitor = dock.liveTopBarShowHardwareMonitor
            dock.appSettings.topBarShowOsd = dock.liveTopBarShowOsd
            dock.appSettings.topBarShowWeather = dock.liveTopBarShowWeather
            if (typeof weatherCityField !== "undefined" && weatherCityField) {
                dock.liveTopBarWeatherCity = weatherCityField.text.trim()
            }
            dock.appSettings.topBarWeatherCity = dock.liveTopBarWeatherCity
            taskBackend.windowOverviewOnRefocus = dock.liveBehaviorWindowOverviewOnRefocus
            taskBackend.filterByCurrentDesktop = dock.liveBehaviorFilterCurrentDesktop
            taskBackend.setDownloadProgressDisplayMode(dock.liveDownloadProgressDisplayMode)
            dock.syncGlobalShortcuts()

            dock.pushCustomizationHistory()
            if (typeof dock.appSettings.sync === "function") {
                dock.appSettings.sync()
            }
            taskBackend.writeUserJsonFile("profiles.json", dock.liveProfilesJson)
            taskBackend.writeUserJsonFile("app_rules.json", dock.liveAppRulesJson)
            taskBackend.writeUserJsonFile("custom_commands.json", dock.liveCustomCommandsJson)
            taskBackend.writeUserJsonFile("widgets.json", dock.liveWidgetsJson)
            dock.reloadCustomWidgets()
            dock.updateZone()
            dock.applyLayerShellFromSettings()
            dock.applyDockRetractedState()
        } catch (e) {
            taskBackend.debugLog("settings", "Aviso em aplicarValores: " + e)
        }
    }

    function aplicarValores() {
        gravarValores()
        _closingByApply = true
        settingsWin.close()
        settingsWin.visible = false
        _closingByApply = false
    }

    function cancelarValores() {
        _closingByApply = false
        carregarValores()
        settingsWin.close()
        settingsWin.visible = false
    }

    // Restaura padrões de fábrica apenas na prévia ao vivo (clique em Aplicar para salvar ou Cancelar para reverter).
    function restaurarPadroes() {
        dock.pushCustomizationHistory()
        dock.liveFollowSystemTheme = false
        dock.applyAppearancePreset("Dark Glass")
        dock.liveScaleFactor = 1.0
        dock.liveIconSpacing = 10.0
        dock.liveDockMargin = 5.0
        dock.liveMinIconSize = 45.0
        dock.liveMaxIconSize = 75.0
        dock.liveDockRadius = 22.0
        dock.liveDockThickness = 68.0
        dock.liveBorderWidth = 1.0
        dock.liveIndicatorScale = 1.0
        dock.liveGlassLens = true
        dock.liveGlassLensIntensity = 0.55
        dock.liveAppMenuIconSize = 84
        dock.liveWaveIntensity = 1.0
        dock.liveWaveRadiusFactor = 3.15
        dock.liveWaveFalloff = 1.0
        dock.liveWaveInertia = 1
        dock.liveAnimationProfile = 0
        dock.liveLaunchBounceIntensity = 1.0
        dock.liveDockOffsetX = 0
        dock.liveDockOffsetY = 0
        dock.updateZone()
    }

    function adicionarWidgetPreset(preset) {
        let widgets = []
        try {
            widgets = JSON.parse(dock.liveWidgetsJson || "[]")
            if (!Array.isArray(widgets)) widgets = []
        } catch (e) {
            widgets = []
        }
        widgets.push(preset)
        dock.liveWidgetsJson = JSON.stringify(widgets, null, 2)
    }

    function salvarPerfil(nomePerfil) {
        let profiles = {}
        try { profiles = JSON.parse(dock.liveProfilesJson || "{}") } catch (e) { profiles = {} }
        profiles[nomePerfil] = {
            savedAt: Date.now(),
            themeMode: dock.liveThemeMode,
            accentMode: dock.liveAccentMode,
            bg3dStyle: dock.liveBg3dStyle,
            bgOpacity: dock.liveBgOpacity,
            glassLens: dock.liveGlassLens,
            glassLensIntensity: dock.liveGlassLensIntensity,
            appMenuIconSize: dock.liveAppMenuIconSize,
            gradientColorA: dock.liveGradientColorA,
            gradientColorB: dock.liveGradientColorB,
            gradientColorC: dock.liveGradientColorC,
            gradientMix: dock.liveGradientMix,
            borderGlow: dock.liveBorderGlow,
            borderWidth: dock.liveBorderWidth,
            shadowStrength: dock.liveShadowStrength,
            dockRadius: dock.liveDockRadius,
            dockThickness: dock.liveDockThickness,
            monochromeIcons: dock.liveMonochromeIcons,
            indicatorStyle: dock.liveIndicatorStyle,
            indicatorScale: dock.liveIndicatorScale,
            scaleFactor: dock.liveScaleFactor,
            iconSpacing: dock.liveIconSpacing,
            dockMargin: dock.liveDockMargin,
            minIconSize: dock.liveMinIconSize,
            maxIconSize: dock.liveMaxIconSize,
            waveIntensity: dock.liveWaveIntensity,
            waveRadiusFactor: dock.liveWaveRadiusFactor,
            waveFalloff: dock.liveWaveFalloff,
            animationProfile: dock.liveAnimationProfile,
            launchBounceIntensity: dock.liveLaunchBounceIntensity
        }
        dock.liveProfilesJson = JSON.stringify(profiles)
    }

    function aplicarPerfil(nomePerfil) {
        try {
            let profiles = JSON.parse(dock.liveProfilesJson || "{}")
            let p = profiles[nomePerfil]
            if (!p) return
            dock.pushCustomizationHistory()
            if (p.themeMode !== undefined) dock.liveThemeMode = p.themeMode
            if (p.accentMode !== undefined) dock.liveAccentMode = p.accentMode
            if (p.bg3dStyle !== undefined) dock.liveBg3dStyle = dock.normalizeBg3dStyle(p.bg3dStyle)
            if (p.bgOpacity !== undefined) dock.liveBgOpacity = p.bgOpacity
            if (p.glassLens !== undefined) dock.liveGlassLens = p.glassLens
            if (p.glassLensIntensity !== undefined) dock.liveGlassLensIntensity = p.glassLensIntensity
            if (p.appMenuIconSize !== undefined) dock.liveAppMenuIconSize = p.appMenuIconSize
            if (p.gradientColorA !== undefined) dock.liveGradientColorA = p.gradientColorA
            if (p.gradientColorB !== undefined) dock.liveGradientColorB = p.gradientColorB
            if (p.gradientColorC !== undefined) dock.liveGradientColorC = p.gradientColorC
            if (p.gradientMix !== undefined) dock.liveGradientMix = p.gradientMix
            if (p.borderGlow !== undefined) dock.liveBorderGlow = p.borderGlow
            if (p.borderWidth !== undefined) dock.liveBorderWidth = p.borderWidth
            if (p.shadowStrength !== undefined) dock.liveShadowStrength = p.shadowStrength
            if (p.dockRadius !== undefined) dock.liveDockRadius = p.dockRadius
            if (p.dockThickness !== undefined) dock.liveDockThickness = p.dockThickness
            if (p.monochromeIcons !== undefined) dock.liveMonochromeIcons = p.monochromeIcons
            if (p.indicatorStyle !== undefined) dock.liveIndicatorStyle = p.indicatorStyle
            if (p.indicatorScale !== undefined) dock.liveIndicatorScale = p.indicatorScale
            if (p.scaleFactor !== undefined) dock.liveScaleFactor = p.scaleFactor
            if (p.iconSpacing !== undefined) dock.liveIconSpacing = p.iconSpacing
            if (p.dockMargin !== undefined) dock.liveDockMargin = p.dockMargin
            if (p.minIconSize !== undefined) dock.liveMinIconSize = p.minIconSize
            if (p.maxIconSize !== undefined) {
                dock.liveMaxIconSize = Math.max(p.minIconSize || dock.liveMinIconSize, p.maxIconSize)
                dock.clampMaxIconSizeForZoomCap()
            }
            if (p.waveIntensity !== undefined) dock.liveWaveIntensity = p.waveIntensity
            if (p.waveRadiusFactor !== undefined) dock.liveWaveRadiusFactor = p.waveRadiusFactor
            if (p.waveFalloff !== undefined) dock.liveWaveFalloff = p.waveFalloff
            if (p.animationProfile !== undefined) dock.liveAnimationProfile = p.animationProfile
            if (p.launchBounceIntensity !== undefined) dock.liveLaunchBounceIntensity = p.launchBounceIntensity
        } catch (e) {}
    }

    onVisibleChanged: {
        if (visible) {
            _closingByApply = false
            carregarValores()
            var g = null
            if (dock && dock.screen)
                g = dock.screen.geometry
            if (g) {
                settingsWin.x = Math.round(g.x + (g.width - settingsWin.width) / 2)
                settingsWin.y = Math.round(g.y + (g.height - settingsWin.height) / 2)
            } else {
                settingsWin.x = Math.round((Screen.width - settingsWin.width) / 2)
                settingsWin.y = Math.round((Screen.height - settingsWin.height) / 2)
            }
            syncWindowBlur()
            Qt.callLater(syncWindowBlur)
            settingsBlurSettleTimer.restart()
        } else if (typeof taskBackend !== "undefined" && taskBackend) {
            taskBackend.enableWindowBlur(settingsWin, false)
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // ================= HEADER / TOP BAR (ESTILO LATTE) =================
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 56
            implicitHeight: 56
            z: 50
            color: settingsWin.uiHeaderBg

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 16

                RowLayout {
                    spacing: 8
                    Rectangle {
                        width: 26; height: 26; radius: 13
                        color: "#C59B27"
                        border.color: "#E2B845"; border.width: 1
                        Text { anchors.centerIn: parent; text: "A"; font.weight: Font.DemiBold; font.pixelSize: settingsWin.fsTitle; color: "#FFFFFF" }
                    }
                    Text {
                        text: "AgildoDock"
                        font.pixelSize: 15
                        font.italic: true
                        font.weight: Font.DemiBold
                        color: settingsWin.uiTextPrimary
                    }
                }

                Item { Layout.fillWidth: true }


                // Toggle Modo Avançado (Advanced)
                RowLayout {
                    spacing: 6
                    Label { text: qsTr("Avançado"); color: settingsWin.advancedMode ? settingsWin.uiAccent : settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint; font.weight: settingsWin.advancedMode ? Font.DemiBold : Font.Normal }
                    Switch {
                        checked: settingsWin.advancedMode
                        onToggled: settingsWin.advancedMode = checked
                        Accessible.name: qsTr("Avançado")
                    }
                }
            }

            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: settingsWin.uiCardBorder
            }
        }

        // ================= CORPO: BARRA LATERAL + CONTEÚDO =================
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // Barra lateral no lugar das abas no topo. As abas horizontais nao
            // escalam: cada categoria nova rouba largura das outras. Numa
            // coluna cabem quantas forem precisas, e a busca fica logo acima,
            // que e' onde se procura por ela.
            Rectangle {
                Layout.preferredWidth: 208
                Layout.fillHeight: true
                color: settingsWin.uiHeaderBg

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 6

                    // ---- Busca ----
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 34
                        radius: 8
                        color: settingsWin.uiCardBg
                        border.width: 1
                        border.color: buscaField.activeFocus ? settingsWin.uiAccent
                                                             : settingsWin.uiCardBorder

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 6
                            spacing: 4

                            Label {
                                text: "⌕"
                                font.pixelSize: 15
                                color: settingsWin.uiTextSecondary
                            }
                            TextField {
                                id: buscaField
                                Layout.fillWidth: true
                                placeholderText: qsTr("Procurar…")
                                text: settingsWin.searchText
                                onTextChanged: settingsWin.searchText = text
                                background: Item {}
                                color: settingsWin.uiTextPrimary
                                font.pixelSize: settingsWin.fsHint
                                Accessible.name: qsTr("Procurar nas definições")
                            }
                            Rectangle {
                                id: clearSearchBtn
                                visible: settingsWin.searching
                                implicitWidth: 18
                                implicitHeight: 18
                                radius: 9
                                color: clearSearchMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : "transparent"
                                function clearSearch() { settingsWin.searchText = ""; buscaField.text = "" }
                                activeFocusOnTab: true
                                Keys.onSpacePressed: clearSearchBtn.clearSearch()
                                Keys.onReturnPressed: clearSearchBtn.clearSearch()
                                Accessible.role: Accessible.Button
                                Accessible.name: qsTr("Limpar busca")
                                Accessible.onPressAction: clearSearchBtn.clearSearch()
                                Text { anchors.centerIn: parent; text: "✕"; color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                                MouseArea {
                                    id: clearSearchMouse
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: clearSearchBtn.clearSearch()
                                }
                            }
                        }
                    }

                    Item { implicitHeight: 6 }

                    // ---- Categorias ----
                    Repeater {
                        model: [qsTr("Comportamento"), qsTr("Aparência"), qsTr("Ajustes & Efeitos"), qsTr("Barra Superior")]

                        Rectangle {
                            id: catItem
                            required property int index
                            required property string modelData
                            readonly property bool isSelected: !settingsWin.searching && settingsWin.activeTab === index
                            Layout.fillWidth: true
                            implicitHeight: 36
                            radius: settingsWin.radiusMd
                            // Enquanto se procura, nenhuma categoria fica marcada:
                            // o resultado vem de todas, e destacar uma seria mentira.
                            color: isSelected ? settingsWin.uiAccent : "transparent"

                            function activate() {
                                settingsWin.activeTab = catItem.index
                                settingsWin.searchText = ""
                                buscaField.text = ""
                            }

                            activeFocusOnTab: true
                            Keys.onSpacePressed: catItem.activate()
                            Keys.onReturnPressed: catItem.activate()
                            Keys.onEnterPressed: catItem.activate()
                            Accessible.role: Accessible.Button
                            Accessible.name: catItem.modelData
                            Accessible.checked: catItem.isSelected
                            Accessible.onPressAction: catItem.activate()

                            Label {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: settingsWin.spaceMd
                                anchors.right: parent.right
                                anchors.rightMargin: settingsWin.spaceSm
                                text: catItem.modelData
                                font.pixelSize: settingsWin.fsBody
                                font.weight: catItem.isSelected ? Font.DemiBold : Font.Normal
                                color: catItem.isSelected ? settingsWin.uiAccentActiveText : settingsWin.uiTextPrimary
                                elide: Text.ElideRight
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: catItem.activate()
                            }

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -2
                                radius: catItem.radius + 2
                                color: "transparent"
                                border.width: 2
                                border.color: settingsWin.uiAccent
                                visible: catItem.activeFocus
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }

                Rectangle {
                    anchors.right: parent.right
                    height: parent.height
                    width: 1
                    color: settingsWin.uiCardBorder
                }
            }

        ScrollView {
            id: settingsScrollView
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: availableWidth
            ScrollBar.vertical.policy: ScrollBar.AsNeeded

            property real scrollTarget: 0
            property bool scrollAnimating: false

            NumberAnimation {
                id: settingsSmoothScrollAnim
                target: settingsScrollView.contentItem
                property: "contentY"
                duration: 200
                easing.type: Easing.OutCubic
                onStopped: settingsScrollView.scrollAnimating = false
            }

            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: function(evento) {
                    var flick = settingsScrollView.contentItem
                    if (!flick) return
                    var limite = Math.max(0, flick.contentHeight - flick.height)
                    if (limite <= 0) return

                    var pixels = evento.pixelDelta.y
                    if (pixels !== 0) {
                        settingsSmoothScrollAnim.stop()
                        settingsScrollView.scrollAnimating = false
                        flick.contentY = Math.max(0, Math.min(limite, flick.contentY - pixels))
                        evento.accepted = true
                        return
                    }

                    var graus = evento.angleDelta.y
                    if (graus === 0) return
                    var passo = -(graus / 120) * 96

                    if (Math.abs(graus) < 120) {
                        settingsSmoothScrollAnim.stop()
                        settingsScrollView.scrollAnimating = false
                        flick.contentY = Math.max(0, Math.min(limite, flick.contentY + passo))
                        evento.accepted = true
                        return
                    }

                    var base = settingsScrollView.scrollAnimating ? settingsScrollView.scrollTarget : flick.contentY
                    var destino = Math.max(0, Math.min(limite, base + passo))
                    if (Math.abs(destino - flick.contentY) < 1) {
                        evento.accepted = true
                        return
                    }
                    settingsScrollView.scrollTarget = destino
                    settingsScrollView.scrollAnimating = true
                    settingsSmoothScrollAnim.stop()
                    settingsSmoothScrollAnim.from = flick.contentY
                    settingsSmoothScrollAnim.to = destino
                    settingsSmoothScrollAnim.start()
                    evento.accepted = true
                }
            }

            ColumnLayout {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 16
                spacing: 16
                Layout.topMargin: 16
                Layout.bottomMargin: 16

                Label {
                    visible: !taskBackend.windowManagementAvailable
                    text: qsTr("⚠️ Gestão de janelas indisponível nesta sessão (requer Plasma Wayland, Hyprland ou X11).")
                    wrapMode: Text.WordWrap
                    font.pixelSize: settingsWin.fsHint
                    color: settingsWin.uiWarning
                    Layout.fillWidth: true
                }

                // ================= TAB 0: BEHAVIOR (COMPORTAMENTO) =================
                ColumnLayout {
                    // Durante a busca a aba so' aparece se algo nela bater;
                    // caso contrario ficava um bloco vazio a ocupar o ecra.
                    visible: settingsWin.searching ? settingsWin.cardMatch("posicao doca monitor ecra tela multi-monitor inferior superior esquerda direita visibilidade ocultar auto-ocultar desviar janela maximizada tarefas apps execucao fixados macos acoes clique atraso area trabalho desktop virtual")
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

                            SectionTitle { text: qsTr("Posição da Doca") }
                            SectionHint { text: qsTr("Em que borda e monitor a doca fica ancorada.") }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 4
                                rowSpacing: 8
                                columnSpacing: 8

                                SegmentedButton {
                                    labelText: qsTr("▾ Inferior")
                                    selected: dock.liveDockEdge === 0
                                    onClicked: dock.liveDockEdge = 0
                                }
                                SegmentedButton {
                                    labelText: qsTr("◂ Esquerda")
                                    selected: dock.liveDockEdge === 2
                                    onClicked: dock.liveDockEdge = 2
                                }
                                SegmentedButton {
                                    labelText: qsTr("▴ Superior")
                                    selected: dock.liveDockEdge === 1
                                    onClicked: dock.liveDockEdge = 1
                                }
                                SegmentedButton {
                                    labelText: qsTr("▸ Direita")
                                    selected: dock.liveDockEdge === 3
                                    onClicked: dock.liveDockEdge = 3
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
                        visible: settingsWin.cardMatch("visibilidade ocultar auto-ocultar esconder desviar janela maximizada tela cheia fullscreen mostrar")
                        radius: settingsWin.uiCardRadius
                        border.color: settingsWin.uiCardBorder

                        ColumnLayout {
                            id: visCol
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 10

                            SectionTitle { text: qsTr("Visibilidade") }
                            SectionHint { text: qsTr("Quando a doca aparece e se cede espaço às janelas.") }

                            // Uma linha, igual a "Posicao da Doca" logo acima.
                            // Eram dois grupos da mesma natureza -- escolha
                            // unica entre quatro -- desenhados de formas
                            // diferentes: um em linha, outro em grelha 2x2.
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                SegmentedButton {
                                    labelText: qsTr("Sempre Visível")
                                    selected: !dock.liveBehaviorAutoHide && !dock.liveBehaviorDodgeWindows
                                    onClicked: { dock.liveBehaviorAutoHide = false; dock.liveBehaviorDodgeWindows = false }
                                }
                                SegmentedButton {
                                    labelText: qsTr("Auto-Ocultar")
                                    selected: dock.liveBehaviorAutoHide && !dock.liveBehaviorDodgeWindows
                                    onClicked: { dock.liveBehaviorAutoHide = true; dock.liveBehaviorDodgeWindows = false }
                                }
                                SegmentedButton {
                                    labelText: qsTr("Desviar da Janela Ativa")
                                    selected: dock.liveBehaviorDodgeWindows && !dock.liveBehaviorAutoHide
                                    onClicked: { dock.liveBehaviorDodgeWindows = true; dock.liveBehaviorAutoHide = false }
                                }
                                SegmentedButton {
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
                        }
                    }

                    // COMPORTAMENTO DAS TAREFAS (BÁSICO)
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: appCol.implicitHeight + 24
                        color: settingsWin.uiCardBg
                        // Filtro da busca: o card some quando o texto procurado nao bate.
                        visible: settingsWin.cardMatch("tarefas apps execucao nao fixados macos exibicao miniaturas preview hover minimizadas esquerda direita area trabalho desktop virtual")
                        radius: settingsWin.uiCardRadius
                        border.color: settingsWin.uiCardBorder

                        ColumnLayout {
                            id: appCol
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 10

                            SectionTitle { text: qsTr("Exibição de Tarefas") }
                            SectionHint { text: qsTr("O que mostrar além dos ícones que fixaste.") }

                            CheckBox {
                                text: qsTr("Mostrar apps em execução não fixados (estilo macOS)")
                                checked: dock.liveBehaviorShowUnpinnedApps
                                onToggled: dock.liveBehaviorShowUnpinnedApps = checked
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
                                text: qsTr("Janelas minimizadas na doca (estilo macOS)")
                                font.weight: Font.DemiBold
                                font.pixelSize: settingsWin.fsBody
                                color: settingsWin.uiTextPrimary
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                SegmentedButton {
                                    labelText: qsTr("Desativado")
                                    selected: dock.liveMinimizedWindowsPosition === 0
                                    onClicked: dock.liveMinimizedWindowsPosition = 0
                                }
                                SegmentedButton {
                                    labelText: qsTr("◂ Esquerda")
                                    selected: dock.liveMinimizedWindowsPosition === 1
                                    onClicked: dock.liveMinimizedWindowsPosition = 1
                                }
                                SegmentedButton {
                                    labelText: qsTr("▸ Direita (macOS)")
                                    selected: dock.liveMinimizedWindowsPosition === 2
                                    onClicked: dock.liveMinimizedWindowsPosition = 2
                                }
                            }

                            SectionHint {
                                text: qsTr("Mostra miniaturas das janelas minimizadas numa divisória dedicada e aponta a animação de minimizar do KWin para essa área.")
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
                                SectionTitle { text: qsTr("Ações e Ocultamento Avançado") }
                                AdvancedBadge {}
                            }
                            SectionHint { text: qsTr("Cliques do rato e tempos de resposta ao ocultar.") }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 24

                                DelayControl {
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

                // ================= TAB 1: APPEARANCE (APARÊNCIA ESTILO LATTE) =================
                ColumnLayout {
                    id: appearanceTab
                    // Durante a busca a aba so' aparece se algo nela bater;
                    // caso contrario ficava um bloco vazio a ocupar o ecra.
                    visible: settingsWin.searching ? settingsWin.cardMatch("aparencia presets temas vidro escuro claro liquido neon minimalista catppuccin nord gruvbox dracula tokyo solarizado rose grafite noite azul ametista tema destaque cor sistema itens tamanho absoluto zoom mouse escala comprimento maximo plano fundo espessura contorno raio opacidade lente refractar gradiente indicadores ponto linha barra sublinhado pulso geometria margem espacamento menu aplicativos apps grade lancador gaveta monocromatico")
                                                   : settingsWin.activeTab === 1
                    Layout.fillWidth: true
                    spacing: settingsWin.spaceLg

                    readonly property bool glassLensAvailable: dock.liveBg3dStyle !== 0 && dock.livePresetName === "Liquid Glass"

                    // ---- Prévia ao vivo -------------------------------------
                    // Reflete fielmente espessura, escala, gradiente vertical (ou sólido),
                    // opacidade, borda, lente Liquid Glass, monocromático e estilo de indicador.
                    Rectangle {
                        id: previewCard
                        Layout.fillWidth: true
                        implicitHeight: 140
                        radius: settingsWin.uiCardRadius
                        color: settingsWin.uiHeaderBg
                        border.width: 1
                        border.color: settingsWin.uiCardBorder
                        clip: true

                        readonly property real rawPeakIcon: Math.min(dock.liveMaxIconSize,
                            dock.liveMinIconSize * (1 + dock.liveMaxIconZoomPercent / 100)) * dock.liveScaleFactor
                        readonly property real rawBarH: dock.liveDockThickness * dock.liveScaleFactor
                        readonly property real previewFitScale: Math.min(1.0,
                            92.0 / Math.max(40.0, rawPeakIcon + 14.0, rawBarH + 8.0))

                        // Xadrez discreto por tras: sem ele, uma doca muito
                        // transparente ficaria indistinguivel do fundo do card
                        // e a opacidade nao se perceberia.
                        Canvas {
                            anchors.fill: parent
                            opacity: 0.5
                            onPaint: {
                                const ctx = getContext("2d")
                                const t = 10
                                ctx.clearRect(0, 0, width, height)
                                for (let y = 0; y < height; y += t)
                                    for (let x = 0; x < width; x += t) {
                                        ctx.fillStyle = ((x / t + y / t) % 2 === 0)
                                            ? "#20242C" : "#191C22"
                                        ctx.fillRect(x, y, t, t)
                                    }
                            }
                        }

                        // A barra da doca (espelhando DockBlurBackground)
                        Rectangle {
                            id: previewBar
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 14
                            width: Math.min(parent.width - 32, previewRow.width + 26)
                            height: Math.max(12, Math.min(96, previewCard.rawBarH * previewCard.previewFitScale))
                            radius: Math.min(height / 2, dock.liveDockRadius * dock.liveScaleFactor * previewCard.previewFitScale)
                            color: "transparent"
                            border.width: Math.max(1, Math.round(dock.liveBorderWidth))
                            border.color: Qt.rgba(1, 1, 1, dock.liveBorderGlow)
                            clip: true

                            // Fundo sólido (Modo Padrão)
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 1
                                radius: Math.max(0, previewBar.radius - 1)
                                visible: dock.liveBg3dStyle === 0
                                color: Qt.rgba(dock.themeColors.dockR, dock.themeColors.dockG, dock.themeColors.dockB, dock.liveBgOpacity)
                            }

                            // Fundo gradiente vertical (Modo Vidro)
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 1
                                radius: Math.max(0, previewBar.radius - 1)
                                visible: dock.liveBg3dStyle !== 0
                                opacity: dock.liveBgOpacity
                                gradient: Gradient {
                                    orientation: Gradient.Vertical
                                    GradientStop { position: 0.0; color: dock.liveGradientColorA }
                                    GradientStop { position: 0.5; color: dock.liveGradientColorB }
                                    GradientStop { position: 1.0; color: dock.liveGradientColorC }
                                }
                            }

                            // Realce superior característico do Vidro Líquido
                            Rectangle {
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.margins: 1
                                height: Math.max(4, Math.round(parent.height * 0.28))
                                radius: Math.max(0, previewBar.radius - 1)
                                visible: dock.liveBg3dStyle !== 0 && dock.livePresetName === "Liquid Glass"
                                gradient: Gradient {
                                    orientation: Gradient.Vertical
                                    GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, dock.liveGlassLens ? (0.14 + 0.14 * dock.liveGlassLensIntensity) : 0.10) }
                                    GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                                }
                            }

                            Behavior on radius { NumberAnimation { duration: 120 } }
                            Behavior on height { NumberAnimation { duration: 120 } }
                        }

                        // Os icones + indicadores reais. O do meio aparece focado e ampliado.
                        Row {
                            id: previewRow
                            anchors.horizontalCenter: previewBar.horizontalCenter
                            anchors.bottom: previewBar.bottom
                            anchors.bottomMargin: Math.max(4, Math.round(8 * dock.liveScaleFactor * previewCard.previewFitScale))
                            spacing: Math.max(2, dock.liveIconSpacing * dock.liveScaleFactor * previewCard.previewFitScale)

                            Repeater {
                                model: 7
                                Item {
                                    required property int index
                                    readonly property bool destaque: index === 3
                                    readonly property bool emExecucao: index === 1 || index === 3 || index === 5
                                    readonly property real baseSz: dock.liveMinIconSize * dock.liveScaleFactor * previewCard.previewFitScale
                                    readonly property real iconSz: destaque
                                        ? Math.min(dock.liveMaxIconSize * dock.liveScaleFactor * previewCard.previewFitScale,
                                                   baseSz * (1 + dock.liveMaxIconZoomPercent / 100))
                                        : baseSz
                                    width: iconSz
                                    height: iconSz
                                    anchors.bottom: parent.bottom

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: width * 0.28
                                        color: dock.liveMonochromeIcons
                                               ? (destaque ? settingsWin.uiAccent : settingsWin.uiTextPrimary)
                                               : (destaque ? settingsWin.uiAccent : settingsWin.uiAccentSoft)
                                        opacity: destaque ? 1.0 : (dock.liveMonochromeIcons ? 0.65 : 0.55)
                                    }

                                    // Prévia do indicador selecionado (0 Ponto, 1 Linha, 2 Barra, 3 Sublinhado, 4 Pulso)
                                    Rectangle {
                                        visible: emExecucao
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.top: parent.bottom
                                        anchors.topMargin: 2
                                        width: dock.liveIndicatorStyle === 1 ? 16
                                               : dock.liveIndicatorStyle === 2 ? 18
                                               : dock.liveIndicatorStyle === 3 ? 22
                                               : (destaque ? 14 : 5)
                                        height: dock.liveIndicatorStyle === 1 ? 2
                                                : dock.liveIndicatorStyle === 2 ? 4
                                                : dock.liveIndicatorStyle === 3 ? 1.5
                                                : (destaque ? 3.5 : 5)
                                        radius: height / 2
                                        color: destaque ? dock.accentFocus : dock.accentIdle
                                    }

                                    Behavior on width { NumberAnimation { duration: 120 } }
                                    Behavior on height { NumberAnimation { duration: 120 } }
                                }
                            }
                        }

                        Label {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.margins: 10
                            text: qsTr("Prévia")
                            font.pixelSize: settingsWin.fsHint
                            color: settingsWin.uiTextSecondary
                        }
                    }

                    // SEÇÃO 0: ESTILOS PREDEFINIDOS (PRESETS)
                    SettingsCard {
                        searchTerms: "presets temas vidro escuro claro liquido neon minimalista catppuccin nord gruvbox dracula tokyo solarizado rose grafite noite azul ametista tema destaque cor wallpaper sistema"

                        SectionTitle { text: qsTr("Presets e Temas") }

                        // Flow em vez de RowLayout: com treze temas uma unica linha nao cabe,
                        // e o Flow quebra sozinho conforme a largura da janela.
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: DockTheme.appearancePresets()

                                SegmentedButton {
                                    required property var modelData
                                    labelText: modelData.nome
                                    selected: dock.livePresetName === modelData.id
                                    onClicked: dock.applyAppearancePreset(modelData.id)
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Label { text: qsTr("Tema"); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                                ComboBox {
                                    Layout.fillWidth: true
                                    enabled: !dock.liveFollowSystemTheme
                                    opacity: enabled ? 1.0 : 0.55
                                    model: [qsTr("Escuro"), qsTr("Claro"), qsTr("Noite Azul"), qsTr("Ametista")]
                                    currentIndex: dock.liveThemeMode
                                    onActivated: dock.liveThemeMode = currentIndex
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Label { text: qsTr("Destaque"); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                                ComboBox {
                                    Layout.fillWidth: true
                                    model: [qsTr("Ciano"), qsTr("Roxo"), qsTr("Verde"), qsTr("Laranja"), qsTr("Rosa"), qsTr("Wallpaper (Dinâmico)")]
                                    currentIndex: dock.liveAccentMode
                                    onActivated: dock.liveAccentMode = currentIndex
                                }
                            }
                        }

                        CheckBox {
                            text: qsTr("Seguir tema do sistema (Claro/Escuro automaticamente)")
                            checked: dock.liveFollowSystemTheme
                            onToggled: dock.liveFollowSystemTheme = checked
                            palette.text: settingsWin.uiTextPrimary
                        }
                    }

                    // SEÇÃO 1: ITENS (ESTILO IMAGEM REFERÊNCIA)
                    SettingsCard {
                        searchTerms: "itens tamanho absoluto espacamento espaco distancia icones zoom passar mouse efeitos menu aplicativos apps grade lancador gaveta"

                        SectionTitle { text: qsTr("Itens") }

                        Label {
                            text: qsTr("Tamanho")
                            font.pixelSize: settingsWin.fsHint
                            color: settingsWin.uiTextSecondary
                            Layout.alignment: Qt.AlignHCenter
                        }

                        LatteSliderRow {
                            labelText: qsTr("Absoluto")
                            valueText: Math.round(dock.liveMinIconSize) + " px."
                            fromValue: 30
                            toValue: 80
                            stepValue: 1
                            currentValue: dock.liveMinIconSize
                            uiTextPrimary: settingsWin.uiTextPrimary
                            uiAccent: settingsWin.uiAccent
                            settingsDark: settingsWin.settingsDark
                            // Preserva a porcentagem de zoom escolhida ao redimensionar o tamanho base.
                            onMoved: (val) => {
                                const prevZoom = dock.liveMaxIconZoomPercent
                                dock.liveMinIconSize = val
                                dock.setLiveMaxIconZoomPercent(prevZoom)
                            }
                        }

                        LatteSliderRow {
                            labelText: qsTr("Espaçamento entre ícones")
                            valueText: Math.round(dock.liveIconSpacing) + " px."
                            fromValue: 0
                            toValue: 28
                            stepValue: 1
                            currentValue: dock.liveIconSpacing
                            uiTextPrimary: settingsWin.uiTextPrimary
                            uiAccent: settingsWin.uiAccent
                            settingsDark: settingsWin.settingsDark
                            onMoved: (val) => dock.liveIconSpacing = val
                        }

                        Label {
                            text: qsTr("Efeitos")
                            font.pixelSize: settingsWin.fsHint
                            color: settingsWin.uiTextSecondary
                            Layout.alignment: Qt.AlignHCenter
                        }

                        LatteSliderRow {
                            labelText: qsTr("Zoom ao passar o mouse")
                            valueText: Math.round(dock.liveMaxIconZoomPercent) + " %"
                            fromValue: 0
                            toValue: 100
                            stepValue: 5
                            currentValue: dock.liveMaxIconZoomPercent
                            uiTextPrimary: settingsWin.uiTextPrimary
                            uiAccent: settingsWin.uiAccent
                            settingsDark: settingsWin.settingsDark
                            onMoved: (val) => dock.setLiveMaxIconZoomPercent(val)
                        }

                        Label {
                            text: qsTr("Menu de aplicativos")
                            font.pixelSize: settingsWin.fsHint
                            color: settingsWin.uiTextSecondary
                            Layout.alignment: Qt.AlignHCenter
                        }

                        LatteSliderRow {
                            labelText: qsTr("Tamanho dos ícones")
                            valueText: Math.round(dock.liveAppMenuIconSize) + " px."
                            fromValue: 48
                            toValue: 128
                            stepValue: 4
                            currentValue: dock.liveAppMenuIconSize
                            uiTextPrimary: settingsWin.uiTextPrimary
                            uiAccent: settingsWin.uiAccent
                            settingsDark: settingsWin.settingsDark
                            onMoved: (val) => dock.liveAppMenuIconSize = Math.round(val)
                        }

                        SectionHint {
                            text: qsTr("Tamanho dos ícones dentro do menu de aplicativos. Acima de 96 px alguns ícones antigos, que só existem em imagem pequena, podem ficar menos nítidos.")
                        }
                    }

                    // SEÇÃO 2: ESCALA GLOBAL DA DOCK
                    SettingsCard {
                        searchTerms: "escala global comprimento maximo tamanho proporcao dock"

                        SectionTitle { text: qsTr("Escala") }

                        LatteSliderRow {
                            labelText: qsTr("Escala global")
                            valueText: Math.round(dock.liveScaleFactor * 100) + " %"
                            fromValue: 0.5
                            toValue: 1.8
                            stepValue: 0.05
                            currentValue: dock.liveScaleFactor
                            uiTextPrimary: settingsWin.uiTextPrimary
                            uiAccent: settingsWin.uiAccent
                            settingsDark: settingsWin.settingsDark
                            onMoved: (val) => dock.liveScaleFactor = val
                        }

                        SectionHint {
                            text: qsTr("Amplia ou reduz proporcionalmente toda a doca (ícones, altura da barra, margens e raio).")
                        }
                    }

                    // SEÇÃO 3: PLANO DE FUNDO (MODO VIDRO, ESPESSURA, RAIO, OPACIDADE, LENTE E GRADIENTE)
                    SettingsCard {
                        searchTerms: "plano fundo vidro desfoque solido tamanho espessura contorno raio opacidade transparencia lente refractar gradiente cor"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: settingsWin.spaceSm
                            SectionTitle { text: qsTr("Plano de fundo"); Layout.fillWidth: true }
                            Label {
                                text: qsTr("Modo Vidro (desfoque)")
                                font.pixelSize: settingsWin.fsHint
                                color: settingsWin.uiTextSecondary
                            }
                            Switch {
                                checked: dock.liveBg3dStyle !== 0
                                onToggled: dock.liveBg3dStyle = checked ? 3 : 0
                                Accessible.name: qsTr("Modo Vidro (desfoque)")
                            }
                        }

                        LatteSliderRow {
                            labelText: qsTr("Espessura")
                            valueText: Math.round(dock.liveDockThickness) + " px."
                            fromValue: 4
                            toValue: 120
                            stepValue: 1
                            currentValue: dock.liveDockThickness
                            uiTextPrimary: settingsWin.uiTextPrimary
                            uiAccent: settingsWin.uiAccent
                            settingsDark: settingsWin.settingsDark
                            onMoved: (val) => dock.liveDockThickness = val
                        }

                        LatteSliderRow {
                            labelText: qsTr("Contorno")
                            valueText: Math.round(dock.liveDockRadius) + " px."
                            fromValue: 8
                            toValue: 40
                            stepValue: 1
                            currentValue: dock.liveDockRadius
                            uiTextPrimary: settingsWin.uiTextPrimary
                            uiAccent: settingsWin.uiAccent
                            settingsDark: settingsWin.settingsDark
                            onMoved: (val) => dock.liveDockRadius = val
                        }

                        LatteSliderRow {
                            labelText: qsTr("Opacidade")
                            valueText: Math.round(dock.liveBgOpacity * 100) + " %"
                            fromValue: 0.0
                            toValue: 1.0
                            stepValue: 0.02
                            currentValue: dock.liveBgOpacity
                            uiTextPrimary: settingsWin.uiTextPrimary
                            uiAccent: settingsWin.uiAccent
                            settingsDark: settingsWin.settingsDark
                            onMoved: (val) => dock.liveBgOpacity = val
                        }

                        Label {
                            text: qsTr("Lente de Vidro")
                            font.pixelSize: settingsWin.fsBody
                            font.weight: Font.DemiBold
                            color: settingsWin.uiTextPrimary
                            Layout.topMargin: 4
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            enabled: appearanceTab.glassLensAvailable
                            opacity: enabled ? 1.0 : 0.45
                            Label {
                                Layout.fillWidth: true
                                text: qsTr("Refractar o papel de parede no rebordo")
                                color: settingsWin.uiTextPrimary
                                font.pixelSize: settingsWin.fsBody
                            }
                            Switch {
                                checked: dock.liveGlassLens
                                onToggled: dock.liveGlassLens = checked
                            }
                        }

                        SectionHint {
                            text: appearanceTab.glassLensAvailable
                                  ? qsTr("Exclusivo do tema Vidro Líquido. O vidro deixa ver o papel de parede atravessando a barra, dobrando-o na aresta como uma lente grossa. Só funciona sobre a área de trabalho: com uma janela atrás, o efeito se apaga sozinho.")
                                  : qsTr("Exclusivo do tema Vidro Líquido com Modo Vidro ativado. Selecione o preset \"Vidro Líquido\" acima para habilitar a refração de lente.")
                        }

                        LatteSliderRow {
                            enabled: appearanceTab.glassLensAvailable && dock.liveGlassLens
                            opacity: enabled ? 1.0 : 0.45
                            labelText: qsTr("Intensidade da lente")
                            valueText: Math.round(dock.liveGlassLensIntensity * 100) + " %"
                            fromValue: 0.1
                            toValue: 1.0
                            stepValue: 0.05
                            currentValue: dock.liveGlassLensIntensity
                            uiTextPrimary: settingsWin.uiTextPrimary
                            uiAccent: settingsWin.uiAccent
                            settingsDark: settingsWin.settingsDark
                            onMoved: (val) => dock.liveGlassLensIntensity = val
                        }

                        Label {
                            text: qsTr("Cores do Gradiente (Estilo Vidro)")
                            font.pixelSize: settingsWin.fsBody
                            font.weight: Font.DemiBold
                            color: settingsWin.uiTextPrimary
                            Layout.topMargin: 4
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10
                            enabled: dock.liveBg3dStyle !== 0
                            opacity: enabled ? 1.0 : 0.45

                            ColorField {
                                Layout.fillWidth: true
                                label: qsTr("Cor A")
                                value: dock.liveGradientColorA
                                onEdited: (c) => dock.liveGradientColorA = c
                            }

                            ColorField {
                                Layout.fillWidth: true
                                label: qsTr("Cor B")
                                value: dock.liveGradientColorB
                                onEdited: (c) => dock.liveGradientColorB = c
                            }

                            ColorField {
                                Layout.fillWidth: true
                                label: qsTr("Cor C")
                                value: dock.liveGradientColorC
                                onEdited: (c) => dock.liveGradientColorC = c
                            }
                        }

                        SectionHint {
                            visible: dock.liveBg3dStyle === 0
                            text: qsTr("Ative o Modo Vidro acima para personalizar as cores do gradiente (no modo sólido, a cor segue o Tema escolhido).")
                        }
                    }

                    // INDICADORES (BÁSICO)
                    SettingsCard {
                        // Filtro da busca: o card some quando o texto procurado nao bate.
                        searchTerms: "indicadores ponto linha barra sublinhado pulso luz tarefas abertas estilo"

                        SectionTitle { text: qsTr("Indicadores de Tarefas") }
                        SectionHint { text: qsTr("A marca que assinala uma aplicação aberta.") }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: settingsWin.spaceSm

                            SegmentedButton { labelText: qsTr("Ponto"); selected: dock.liveIndicatorStyle === 0; onClicked: dock.liveIndicatorStyle = 0 }
                            SegmentedButton { labelText: qsTr("Linha"); selected: dock.liveIndicatorStyle === 1; onClicked: dock.liveIndicatorStyle = 1 }
                            SegmentedButton { labelText: qsTr("Barra"); selected: dock.liveIndicatorStyle === 2; onClicked: dock.liveIndicatorStyle = 2 }
                            SegmentedButton { labelText: qsTr("Sublinhado"); selected: dock.liveIndicatorStyle === 3; onClicked: dock.liveIndicatorStyle = 3 }
                            SegmentedButton { labelText: qsTr("Pulso"); selected: dock.liveIndicatorStyle === 4; onClicked: dock.liveIndicatorStyle = 4 }
                        }
                    }
                }

                // ================= TAB 2: TWEAKS & ADVANCED (EFEITOS E REGRAS) =================
                ColumnLayout {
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

                            SectionTitle { text: qsTr("Efeito Magnético e Animações") }
                            SectionHint { text: qsTr("Como os ícones reagem ao rato e a que velocidade.") }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Label { text: qsTr("Intensidade da Onda: %1%").arg(Math.round(dock.liveWaveIntensity * 100)); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                                Slider { Layout.fillWidth: true; from: 0.6; to: 1.0; stepSize: 0.02; value: dock.liveWaveIntensity; onMoved: dock.liveWaveIntensity = value }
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
                                SectionTitle { text: qsTr("Ajustes Finos de Aparência e Geometria") }
                                AdvancedBadge {}
                            }
                            SectionHint { text: qsTr("Detalhes de fundo, margem e deslocamento da doca.") }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    Label { text: qsTr("Estilo Fundo"); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                                    ComboBox {
                                        Layout.fillWidth: true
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
                                Slider { Layout.fillWidth: true; from: 0; to: 50; stepSize: 1; value: dock.liveDockMargin; onMoved: dock.liveDockMargin = value }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Label { text: qsTr("Brilho da Borda: %1%").arg(Math.round(dock.liveBorderGlow * 100)); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                                Slider { Layout.fillWidth: true; from: 0.05; to: 0.60; stepSize: 0.01; value: dock.liveBorderGlow; onMoved: dock.liveBorderGlow = value }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    Label { text: qsTr("Offset X: %1 px").arg(Math.round(dock.liveDockOffsetX)); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                                    Slider { Layout.fillWidth: true; from: -300; to: 300; stepSize: 1; value: dock.liveDockOffsetX; onMoved: dock.liveDockOffsetX = value }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    Label { text: qsTr("Offset Y: %1 px").arg(Math.round(dock.liveDockOffsetY)); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                                    Slider { Layout.fillWidth: true; from: -300; to: 300; stepSize: 1; value: dock.liveDockOffsetY; onMoved: dock.liveDockOffsetY = value }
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

                            SectionTitle { text: qsTr("Perfis Rápidos de Configuração") }
                            SectionHint { text: qsTr("Guarda a configuração atual e volta a ela num clique.") }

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

                                    ActionBtn {
                                        text: qsTr("Aplicar")
                                        onClicked: aplicarPerfil(parent.modelData)
                                    }
                                    ActionBtn {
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

                            SectionTitle { text: qsTr("Backup & Restauração Completa") }
                            SectionHint { text: qsTr("Exporta ou restaura num clique todas as preferências da doca, barra superior, apps fixados, perfis e regras.") }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                ActionBtn {
                                    text: qsTr("Exportar Backup…")
                                    highlighted: true
                                    onClicked: exportBackupDlg.open()
                                }
                                ActionBtn {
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
                                ActionBtn {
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
                                SectionTitle { text: qsTr("Atalhos, Automações e JSON Avançado") }
                                AdvancedBadge {}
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
                                        Layout.fillWidth: true; from: 0; to: 23; stepSize: 1; value: dock.liveDayStartHour
                                        onMoved: { dock.liveDayStartHour = Math.round(value); dock.applyScheduledThemeByClock() }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    Label { text: qsTr("Início da noite: %1h").arg(dock.liveNightStartHour); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                                    Slider {
                                        Layout.fillWidth: true; from: 0; to: 23; stepSize: 1; value: dock.liveNightStartHour
                                        onMoved: { dock.liveNightStartHour = Math.round(value); dock.applyScheduledThemeByClock() }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                ActionBtn { text: qsTr("Exportar perfis"); onClicked: taskBackend.writeUserJsonFile("profiles_export.json", dock.liveProfilesJson) }
                                ActionBtn {
                                    text: qsTr("Importar perfis")
                                    onClicked: {
                                        const raw = taskBackend.readUserJsonFile("profiles_export.json")
                                        if (raw !== "") dock.liveProfilesJson = raw
                                    }
                                }
                                ActionBtn { text: qsTr("Desfazer"); onClicked: dock.undoCustomization() }
                                ActionBtn { text: qsTr("Refazer"); onClicked: dock.redoCustomization() }
                            }

                            Label { text: qsTr("Widgets/Plugins leves (JSON array)"); font.weight: Font.DemiBold; font.pixelSize: settingsWin.fsBody; color: settingsWin.uiTextPrimary }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                ActionBtn {
                                    text: qsTr("+ Monitor")
                                    onClicked: adicionarWidgetPreset({
                                        name: qsTr("Monitor"),
                                        icon: "utilities-system-monitor",
                                        cmd: "plasma-systemmonitor"
                                    })
                                }
                                ActionBtn {
                                    text: qsTr("+ Separador")
                                    onClicked: adicionarWidgetPreset({
                                        name: qsTr("Separador"),
                                        icon: "draw-separator",
                                        type: "separator"
                                    })
                                }
                                ActionBtn {
                                    text: qsTr("+ Relógio")
                                    onClicked: adicionarWidgetPreset({
                                        name: qsTr("Relógio"),
                                        icon: "clock",
                                        type: "clock"
                                    })
                                }
                            }
                            JsonEditor {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 64
                                value: dock.liveWidgetsJson
                                onEdited: (validJson) => dock.liveWidgetsJson = validJson
                                placeholderText: "[{\"name\":\"CPU\",\"icon\":\"utilities-system-monitor\",\"cmd\":\"plasma-systemmonitor\"}]"
                            }

                            Label { text: qsTr("Regras por app (JSON)"); font.weight: Font.DemiBold; font.pixelSize: settingsWin.fsBody; color: settingsWin.uiTextPrimary }
                            JsonEditor {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 64
                                value: dock.liveAppRulesJson
                                onEdited: (validJson) => dock.liveAppRulesJson = validJson
                                placeholderText: "{\"firefox\":{\"badgeText\":\"3\"}}"
                            }

                            Label { text: qsTr("Comandos custom por app (JSON)"); font.weight: Font.DemiBold; font.pixelSize: settingsWin.fsBody; color: settingsWin.uiTextPrimary }
                            JsonEditor {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 64
                                value: dock.liveCustomCommandsJson
                                onEdited: (validJson) => dock.liveCustomCommandsJson = validJson
                                placeholderText: "{\"konsole\":[{\"label\":\"Abrir htop\",\"command\":\"konsole -e htop\"}]}"
                            }
                        }
                    }
                }

                // ================= TAB 3: TOP BAR (BARRA SUPERIOR LIQUID GLASS) =================
                ColumnLayout {
                    visible: settingsWin.searching
                             ? settingsWin.cardMatch("barra superior topbar menu global appmenu bandeja tray relogio calendario midia workspaces classica flutuante ilha altura opacidade tela cheia fullscreen maximizada maximizar ocultar painel kde busca spotlight krunner sino notificacoes contraste adaptativo papel de parede atraso topo gestos captura tela luz noturna hardware monitor thermo cpu gpu ram rede temperatura osd volume brilho clima tempo previsao foco pomodoro")
                             : settingsWin.activeTab === 3
                    Layout.fillWidth: true
                    spacing: 16

                    // ATIVAÇÃO E ESTILO VISUAL
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: tbStyleCol.implicitHeight + 24
                        visible: settingsWin.cardMatch("barra superior topbar formato classica flutuante ilha relogio altura opacidade vidro ativar")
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
                                    SectionHint {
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

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    SegmentedButton {
                                        labelText: qsTr("Clássica (macOS Full-Width)")
                                        selected: dock.liveTopBarStyle === 0
                                        onClicked: dock.liveTopBarStyle = 0
                                    }
                                    SegmentedButton {
                                        labelText: qsTr("Flutuante (Ilha)")
                                        selected: dock.liveTopBarStyle === 1
                                        onClicked: dock.liveTopBarStyle = 1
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

                                    SegmentedButton {
                                        labelText: qsTr("Direita (macOS)")
                                        selected: dock.liveTopBarClockPosition === 0
                                        onClicked: dock.liveTopBarClockPosition = 0
                                    }
                                    SegmentedButton {
                                        labelText: qsTr("Centro")
                                        selected: dock.liveTopBarClockPosition === 1
                                        onClicked: dock.liveTopBarClockPosition = 1
                                    }
                                }

                                LatteSliderRow {
                                    labelText: qsTr("Altura da barra")
                                    valueText: Math.round(dock.liveTopBarHeight) + " px"
                                    fromValue: 22
                                    toValue: 42
                                    stepValue: 1
                                    currentValue: dock.liveTopBarHeight
                                    uiTextPrimary: settingsWin.uiTextPrimary
                                    uiAccent: settingsWin.uiAccent
                                    settingsDark: settingsWin.settingsDark
                                    onMoved: (val) => dock.liveTopBarHeight = Math.round(val)
                                }

                                LatteSliderRow {
                                    labelText: qsTr("Opacidade do vidro")
                                    valueText: Math.round(dock.liveTopBarOpacity * 100) + " %"
                                    fromValue: 0.08
                                    toValue: 0.95
                                    stepValue: 0.02
                                    currentValue: dock.liveTopBarOpacity
                                    uiTextPrimary: settingsWin.uiTextPrimary
                                    uiAccent: settingsWin.uiAccent
                                    settingsDark: settingsWin.settingsDark
                                    onMoved: (val) => dock.liveTopBarOpacity = val
                                }
                            }
                        }
                    }

                    // MÓDULOS E COMPORTAMENTO
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: tbModCol.implicitHeight + 24
                        visible: settingsWin.cardMatch("modulos comportamento menu global bandeja tray midia workspaces segundos busca spotlight notificacoes contraste adaptativo hardware monitor thermo cpu gpu ram rede temperatura osd volume brilho clima tempo previsao foco pomodoro tela cheia maximizar auto-ocultar atraso")
                        color: settingsWin.uiCardBg
                        radius: settingsWin.uiCardRadius
                        border.color: settingsWin.uiCardBorder
                        enabled: dock.liveTopBarEnabled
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
                            SectionHint {
                                text: qsTr("Escolha quais elementos aparecem na barra superior.")
                            }

                            CheckBox {
                                text: qsTr("Menu Global de aplicativos (Arquivo, Editar, Exibir…)")
                                checked: dock.liveTopBarShowGlobalMenu
                                onToggled: dock.liveTopBarShowGlobalMenu = checked
                                palette.text: settingsWin.uiTextPrimary
                            }

                            CheckBox {
                                text: qsTr("Bandeja do sistema (ícones de apps em segundo plano)")
                                checked: dock.liveTopBarShowTray
                                onToggled: dock.liveTopBarShowTray = checked
                                palette.text: settingsWin.uiTextPrimary
                            }

                            CheckBox {
                                text: qsTr("Mostrar indicador de mídia em reprodução (MPRIS2)")
                                checked: dock.liveTopBarShowMedia
                                onToggled: dock.liveTopBarShowMedia = checked
                                palette.text: settingsWin.uiTextPrimary
                            }

                            CheckBox {
                                text: qsTr("Mostrar áreas de trabalho virtuais (quando houver 2+)")
                                checked: dock.liveTopBarShowWorkspaces
                                onToggled: dock.liveTopBarShowWorkspaces = checked
                                palette.text: settingsWin.uiTextPrimary
                            }

                            CheckBox {
                                text: qsTr("Mostrar segundos no relógio")
                                checked: dock.liveTopBarShowSeconds
                                onToggled: dock.liveTopBarShowSeconds = checked
                                palette.text: settingsWin.uiTextPrimary
                            }

                            CheckBox {
                                text: qsTr("Botão de busca rápida (Spotlight / KRunner)")
                                checked: dock.liveTopBarShowSearch
                                onToggled: dock.liveTopBarShowSearch = checked
                                palette.text: settingsWin.uiTextPrimary
                            }

                            CheckBox {
                                text: qsTr("Sino e Central de Notificações")
                                checked: dock.liveTopBarShowNotifications
                                onToggled: dock.liveTopBarShowNotifications = checked
                                palette.text: settingsWin.uiTextPrimary
                            }

                            CheckBox {
                                text: qsTr("Contraste adaptativo pelo papel de parede")
                                checked: dock.liveTopBarAdaptiveContrast
                                onToggled: dock.liveTopBarAdaptiveContrast = checked
                                palette.text: settingsWin.uiTextPrimary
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

                                ActionBtn {
                                    visible: dock.liveTopBarWeatherCity.length > 0
                                    text: qsTr("Auto")
                                    onClicked: {
                                        weatherCityField.text = ""
                                        dock.liveTopBarWeatherCity = ""
                                    }
                                }
                            }

                            SettingsDivider {}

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
                                text: qsTr("Auto-ocultar barra superior (revela ao encostar no topo)")
                                checked: dock.liveTopBarAutoHide
                                onToggled: dock.liveTopBarAutoHide = checked
                                palette.text: settingsWin.uiTextPrimary
                            }

                            LatteSliderRow {
                                visible: dock.liveTopBarAutoHide || dock.liveTopBarDodgeMaximized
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
                            SectionHint {
                                text: qsTr("Para evitar duas barras no topo, clique com o botão direito no painel antigo do KDE → Mostrar Configuração do Painel → Excluir Painel. Você pode recriá-lo a qualquer momento pelo menu da área de trabalho.")
                            }
                        }
                    }
                }
            }
        }
        }


        // ================= RODAPÉ / FOOTER (AÇÕES GLOBAIS) =================
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 56
            implicitHeight: 56
            z: 50
            color: settingsWin.uiHeaderBg

            Rectangle {
                anchors.top: parent.top
                width: parent.width
                height: 1
                color: settingsWin.uiCardBorder
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 12

                // "Encerrar doca" saiu daqui de proposito. Fechava a doca
                // inteira e estava encostado ao "Restaurar Padroes", a dois
                // botoes do "Cancelar" -- um clique ao lado e a doca desaparecia.
                // Passou para a seccao avancada, com confirmacao.
                ActionBtn {
                    text: qsTr("Restaurar Padrões")
                    onClicked: settingsWin.restaurarPadroes()
                }

                Item { Layout.fillWidth: true }

                ActionBtn {
                    text: qsTr("Cancelar")
                    onClicked: settingsWin.cancelarValores()
                }

                // Os controlos ja' aplicam ao vivo, mas so' havia como confirmar
                // saindo. Para acertar o visual era preciso fechar, olhar e
                // reabrir a cada ajuste.
                ActionBtn {
                    text: qsTr("Aplicar")
                    onClicked: settingsWin.gravarValores()
                }

                ActionBtn {
                    text: qsTr("Aplicar & Fechar")
                    highlighted: true
                    onClicked: settingsWin.aplicarValores()
                }
            }
        }
    }
}
