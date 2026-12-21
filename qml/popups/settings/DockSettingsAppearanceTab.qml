import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Window
import QtQuick.Shapes

ColumnLayout {
    id: appearanceTab

    required property var settingsWin
    required property var dock
    // Durante a busca a aba so' aparece se algo nela bater;
    // caso contrario ficava um bloco vazio a ocupar o ecra.
    visible: settingsWin.searching ? settingsWin.cardMatch("aparencia layout layouts macos tahoe classico 3d prateleira leopard mountain lion osx perspectiva windows 11 taskbar tarefas bandeja relogio calendario ilha flutuante hyprland moderno centro ubuntu lateral compacta estilo estrutura presets temas vidro escuro claro liquido gelo frost neon minimalista catppuccin nord gruvbox dracula tokyo solarizado rose grafite everforest obsidiana obsidian oled pro cristal visionos prisma cyber aurora boreal ambar ouro rubi titanio escovado destaque cor sistema itens tamanho absoluto zoom mouse escala comprimento maximo plano fundo espessura contorno raio opacidade lente refractar gradiente indicadores ponto linha barra sublinhado pulso geometria margem espacamento menu aplicativos apps grade lancador gaveta monocromatico")
                                   : settingsWin.activeTab === 1
    Layout.fillWidth: true
    spacing: settingsWin.spaceLg

    readonly property bool glassLensAvailable: dock.liveBg3dStyle === 3 && DockTheme.presetMaterial(dock.livePresetName).glassLensEnabled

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
            readonly property bool isShelfPreview: dock.liveBg3dStyle === 4 && !dock.isTaskbarMode
            readonly property bool isHyprNotchPreview: dock.liveBg3dStyle === 5 && !dock.isTaskbarMode
            readonly property var mat: DockTheme.presetMaterial(dock.livePresetName)
            readonly property bool isPremiumPreview: dock.liveBg3dStyle !== 0 && !isShelfPreview && !isHyprNotchPreview && mat.isPremium === true
            readonly property bool isLiquidGlassPreview: dock.liveBg3dStyle === 3 && mat.glassLensEnabled === true
            readonly property color matBorderTint: (isPremiumPreview && mat.borderTint && String(mat.borderTint).length > 0) ? Qt.color(mat.borderTint) : Qt.rgba(1, 1, 1, 1.0)
            readonly property color matSheenColor: isPremiumPreview ? Qt.color(mat.sheenColor) : Qt.rgba(1, 1, 1, 1.0)
            readonly property real matSheenStrength: isPremiumPreview ? Math.min(1.5, Math.max(0.3, Number(mat.sheenStrength || 1.0))) : 1.0
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: dock.isTaskbarMode ? 6 : ((isShelfPreview || isHyprNotchPreview) ? 0 : 14)
            width: dock.isTaskbarMode ? (parent.width - 16) : Math.min(parent.width - 32, previewRow.width + (isShelfPreview ? 44 : (isHyprNotchPreview ? 42 : 26)))
            height: Math.max(12, Math.min(96, previewCard.rawBarH * previewCard.previewFitScale))
            radius: isShelfPreview ? 0 : Math.min(height / 2, dock.liveDockRadius * dock.liveScaleFactor * previewCard.previewFitScale)
            color: "transparent"
            border.width: (isShelfPreview || isHyprNotchPreview) ? 0 : Math.max(1, Math.round(dock.liveBorderWidth))
            border.color: Qt.rgba(previewBar.matBorderTint.r, previewBar.matBorderTint.g, previewBar.matBorderTint.b, dock.liveBorderGlow)
            clip: !isShelfPreview && !isHyprNotchPreview

            // Fundo sólido (Modo Padrão)
            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Math.max(0, previewBar.radius - 1)
                opacity: dock.liveBg3dStyle === 0 ? 1.0 : 0.0
                visible: opacity > 0.005
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                color: Qt.rgba(dock.themeColors.dockR, dock.themeColors.dockG, dock.themeColors.dockB, dock.liveBgOpacity)
            }

            // Fundo gradiente vertical (Modo Vidro)
            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Math.max(0, previewBar.radius - 1)
                opacity: (dock.liveBg3dStyle !== 0 && !previewBar.isShelfPreview && !previewBar.isHyprNotchPreview) ? dock.liveBgOpacity : 0.0
                visible: opacity > 0.005
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: dock.liveGradientColorA }
                    GradientStop { position: 0.5; color: dock.liveGradientColorB }
                    GradientStop { position: 1.0; color: dock.liveGradientColorC }
                }
            }

            // Prateleira 3D em vidro fosco (estilo OS X)
            Loader {
                anchors.fill: parent
                opacity: previewBar.isShelfPreview ? 1.0 : 0.0
                visible: opacity > 0.005
                active: previewBar.isShelfPreview || opacity > 0.005
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                sourceComponent: DockShelf3dBackground {
                    dockRoot: dock
                    slantPx: Math.max(10, Math.round(previewBar.height * 0.48))
                }
            }

            // Curvas côncavas acopladas na borda (estilo Hyprland)
            Loader {
                anchors.fill: parent
                opacity: previewBar.isHyprNotchPreview ? 1.0 : 0.0
                visible: opacity > 0.005
                active: previewBar.isHyprNotchPreview || opacity > 0.005
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                sourceComponent: DockHyprlandNotchBackground {
                    dockRoot: dock
                    flarePx: Math.max(8, Math.round(previewBar.height * 0.32))
                    cornerRadius: previewBar.radius
                }
            }

            // Anel interno refrativo suave no preview (exclusivo Temas Premium)
            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: Math.max(0, previewBar.radius - 2)
                color: "transparent"
                border.width: 1
                border.color: Qt.rgba(previewBar.matSheenColor.r, previewBar.matSheenColor.g, previewBar.matSheenColor.b, previewBar.mat.innerRimAlpha)
                visible: previewBar.isPremiumPreview && previewBar.mat.innerRimAlpha > 0.001
            }

            // Realce superior suave (Temas Premium e Liquid Glass clássico)
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 1
                height: Math.max(4, Math.round(parent.height * 0.28))
                radius: Math.max(0, previewBar.radius - 1)
                visible: previewBar.isPremiumPreview || previewBar.isLiquidGlassPreview
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop {
                        position: 0.0
                        color: previewBar.isPremiumPreview
                               ? Qt.rgba(previewBar.matSheenColor.r, previewBar.matSheenColor.g, previewBar.matSheenColor.b,
                                         Math.min(0.12, 0.065 * previewBar.matSheenStrength))
                               : Qt.rgba(1, 1, 1, dock.liveGlassLens ? (0.14 + 0.14 * dock.liveGlassLensIntensity) : 0.10)
                    }
                    GradientStop { position: 1.0; color: Qt.rgba(previewBar.matSheenColor.r, previewBar.matSheenColor.g, previewBar.matSheenColor.b, 0.0) }
                }
            }

            // Filete especular luminoso de 1px no topo do preview (exclusivo Temas Premium)
            Rectangle {
                anchors.top: parent.top
                anchors.topMargin: 2
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Math.min(Math.round(parent.width * 0.18), Math.max(6, Math.round(previewBar.radius * 0.5)))
                anchors.rightMargin: Math.min(Math.round(parent.width * 0.18), Math.max(6, Math.round(previewBar.radius * 0.5)))
                height: 1
                visible: previewBar.isPremiumPreview
                color: Qt.rgba(previewBar.matSheenColor.r, previewBar.matSheenColor.g, previewBar.matSheenColor.b,
                               Math.min(0.36, 0.22 * previewBar.matSheenStrength))
            }

            // Mini prévia da bandeja e relógio à direita quando em Modo Barra de Tarefas
            Row {
                visible: dock.isTaskbarMode
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5
                opacity: 0.72

                Rectangle { width: 5; height: 5; radius: 2.5; color: settingsWin.uiTextSecondary; anchors.verticalCenter: parent.verticalCenter }
                Rectangle { width: 5; height: 5; radius: 2.5; color: settingsWin.uiTextSecondary; anchors.verticalCenter: parent.verticalCenter }
                Rectangle { width: 1; height: 10; color: settingsWin.uiCardBorder; anchors.verticalCenter: parent.verticalCenter }
                Column {
                    spacing: 2
                    anchors.verticalCenter: parent.verticalCenter
                    Rectangle { width: 20; height: 3; radius: 1.5; color: settingsWin.uiTextPrimary }
                    Rectangle { width: 24; height: 2.5; radius: 1.25; color: settingsWin.uiTextSecondary }
                }
            }

            Behavior on radius { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on anchors.bottomMargin { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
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

    // SEÇÃO 0A: ESTILOS DE LAYOUT (LATTE-STYLE 1 CLIQUE)
    SettingsCard {
        searchTerms: "layout layouts macos tahoe classico 3d prateleira leopard mountain lion osx perspectiva windows 11 taskbar tarefas bandeja relogio calendario ilha flutuante hyprland moderno centro ubuntu lateral compacta estilo estrutura formato altura margem barra superior"

        SettingsSectionTitle { text: qsTr("Estilos de Layout") }
        SettingsSectionHint { text: qsTr("Muda posição, altura, contorno, onda e barra superior num clique (Clique em Aplicar para manter).") }

        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 8
            rowSpacing: 8

            Repeater {
                id: layoutRepeater
                model: DockTheme.layoutPresets()

                Rectangle {
                    id: layoutBtn
                    required property int index
                    required property var modelData
                    readonly property bool isCurrentMatch: dock.liveDockEdge === modelData.edge
                        && Math.round(dock.liveDockMargin) === modelData.margin
                        && Math.round(dock.liveDockThickness) === modelData.thickness
                        && Math.round(dock.liveDockRadius) === modelData.radius
                        && dock.liveTopBarEnabled === modelData.topBarEnabled
                        && (!modelData.topBarEnabled || dock.liveTopBarStyle === modelData.topBarStyle)
                        && dock.liveDockTaskbarMode === (modelData.taskbarMode === true)
                        && ((modelData.bg3dStyle === 4) === (dock.liveBg3dStyle === 4))
                        && ((modelData.bg3dStyle === 5) === (dock.liveBg3dStyle === 5))

                    Layout.fillWidth: true
                    Layout.columnSpan: (layoutRepeater.count % 2 === 1 && layoutBtn.index === layoutRepeater.count - 1) ? 2 : 1
                    implicitHeight: 62
                    radius: settingsWin.radiusMd
                    color: isCurrentMatch
                           ? Qt.rgba(settingsWin.uiAccent.r, settingsWin.uiAccent.g, settingsWin.uiAccent.b, 0.16)
                           : (layoutMa.containsMouse
                              ? (settingsWin.settingsDark ? "#252B37" : "#E5E7EB")
                              : (settingsWin.settingsDark ? "#181C24" : "#F3F4F6"))
                    border.width: isCurrentMatch ? 1.5 : 1
                    border.color: isCurrentMatch ? settingsWin.uiAccent : settingsWin.uiCardBorder
                    Behavior on color { ColorAnimation { duration: 110 } }

                    activeFocusOnTab: true
                    Keys.onSpacePressed: dock.applyLayoutPreset(layoutBtn.modelData.id)
                    Keys.onReturnPressed: dock.applyLayoutPreset(layoutBtn.modelData.id)
                    Keys.onEnterPressed: dock.applyLayoutPreset(layoutBtn.modelData.id)
                    Accessible.role: Accessible.Button
                    Accessible.name: layoutBtn.modelData.nome
                    Accessible.checked: layoutBtn.isCurrentMatch
                    Accessible.onPressAction: dock.applyLayoutPreset(layoutBtn.modelData.id)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        anchors.topMargin: 6
                        anchors.bottomMargin: 6
                        spacing: 10

                        // Miniatura esquemática do ecrã mostrando posição da doca e barra superior
                        Rectangle {
                            implicitWidth: 38
                            implicitHeight: 24
                            radius: 4
                            color: settingsWin.settingsDark ? "#0F1218" : "#DCE2EC"
                            border.width: 1
                            border.color: layoutBtn.isCurrentMatch ? settingsWin.uiAccent : settingsWin.uiCardBorder

                            Rectangle {
                                readonly property bool isIslandBar: layoutBtn.modelData.topBarStyle === 1
                                readonly property bool isSegmentedBar: layoutBtn.modelData.topBarStyle === 2
                                readonly property bool isNotchBar: layoutBtn.modelData.topBarStyle === 3
                                visible: layoutBtn.modelData.topBarEnabled && !isSegmentedBar && !isNotchBar
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.topMargin: isIslandBar ? 2.5 : 2
                                anchors.leftMargin: isIslandBar ? 5 : 2
                                anchors.rightMargin: isIslandBar ? 5 : 2
                                height: 2.5
                                radius: isIslandBar ? 1.5 : 1
                                color: layoutBtn.isCurrentMatch ? settingsWin.uiAccent : settingsWin.uiTextSecondary
                                opacity: 0.75
                            }

                            Shape {
                                visible: layoutBtn.modelData.topBarEnabled && layoutBtn.modelData.topBarStyle === 3
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.topMargin: 1
                                anchors.leftMargin: 1
                                anchors.rightMargin: 1
                                height: 5
                                preferredRendererType: Shape.CurveRenderer
                                antialiasing: true

                                ShapePath {
                                    strokeWidth: 0
                                    strokeColor: "transparent"
                                    fillColor: layoutBtn.isCurrentMatch ? settingsWin.uiAccent : settingsWin.uiTextSecondary
                                    startX: 0; startY: 0
                                    PathLine { x: 0; y: 4 }
                                    PathLine { x: 9; y: 4 }
                                    PathCubic { x: 11.5; y: 1.2; control1X: 10.5; control1Y: 4; control2X: 10.5; control2Y: 1.2 }
                                    PathLine { x: 13.5; y: 1.2 }
                                    PathCubic { x: 15.5; y: 4; control1X: 14.5; control1Y: 1.2; control2X: 14.5; control2Y: 4 }
                                    PathLine { x: 20.5; y: 4 }
                                    PathCubic { x: 22.5; y: 1.2; control1X: 21.5; control1Y: 4; control2X: 21.5; control2Y: 1.2 }
                                    PathLine { x: 24.5; y: 1.2 }
                                    PathCubic { x: 27; y: 4; control1X: 25.5; control1Y: 1.2; control2X: 25.5; control2Y: 4 }
                                    PathLine { x: 36; y: 4 }
                                    PathLine { x: 36; y: 0 }
                                    PathLine { x: 0; y: 0 }
                                }
                            }

                            Row {
                                visible: layoutBtn.modelData.topBarEnabled && layoutBtn.modelData.topBarStyle === 2
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.topMargin: 2.5
                                anchors.leftMargin: 3
                                anchors.rightMargin: 3
                                spacing: 2

                                Rectangle {
                                    width: 10; height: 2.5; radius: 1.25
                                    color: layoutBtn.isCurrentMatch ? settingsWin.uiAccent : settingsWin.uiTextSecondary
                                    opacity: 0.78
                                }
                                Rectangle {
                                    width: 8; height: 2.5; radius: 1.25
                                    color: layoutBtn.isCurrentMatch ? settingsWin.uiAccent : settingsWin.uiTextSecondary
                                    opacity: 0.78
                                }
                                Rectangle {
                                    width: 10; height: 2.5; radius: 1.25
                                    color: layoutBtn.isCurrentMatch ? settingsWin.uiAccent : settingsWin.uiTextSecondary
                                    opacity: 0.78
                                }
                            }

                            Shape {
                                visible: layoutBtn.modelData.bg3dStyle === 4
                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottomMargin: 1
                                width: 26
                                height: 5
                                preferredRendererType: Shape.CurveRenderer
                                antialiasing: true

                                ShapePath {
                                    strokeColor: layoutBtn.isCurrentMatch ? settingsWin.uiAccent : settingsWin.uiTextPrimary
                                    strokeWidth: 0.9
                                    fillColor: layoutBtn.isCurrentMatch
                                        ? Qt.rgba(settingsWin.uiAccent.r, settingsWin.uiAccent.g, settingsWin.uiAccent.b, 0.45)
                                        : Qt.rgba(1, 1, 1, 0.35)
                                    startX: 3; startY: 0.5
                                    PathLine { x: 23; y: 0.5 }
                                    PathLine { x: 25.5; y: 4 }
                                    PathLine { x: 0.5; y: 4 }
                                    PathLine { x: 3; y: 0.5 }
                                }
                            }

                            Shape {
                                visible: layoutBtn.modelData.bg3dStyle === 5
                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottomMargin: 1
                                width: 28
                                height: 6
                                preferredRendererType: Shape.CurveRenderer
                                antialiasing: true

                                ShapePath {
                                    strokeColor: layoutBtn.isCurrentMatch ? settingsWin.uiAccent : settingsWin.uiTextPrimary
                                    strokeWidth: 0.9
                                    fillColor: layoutBtn.isCurrentMatch
                                        ? Qt.rgba(settingsWin.uiAccent.r, settingsWin.uiAccent.g, settingsWin.uiAccent.b, 0.45)
                                        : Qt.rgba(1, 1, 1, 0.35)
                                    startX: 0.5; startY: 5.5
                                    PathCubic { x: 4; y: 1.5; control1X: 2.8; control1Y: 5.5; control2X: 4; control2Y: 3.5 }
                                    PathCubic { x: 6; y: 0.5; control1X: 4; control1Y: 0.8; control2X: 4.8; control2Y: 0.5 }
                                    PathLine { x: 22; y: 0.5 }
                                    PathCubic { x: 24; y: 1.5; control1X: 23.2; control1Y: 0.5; control2X: 24; control2Y: 0.8 }
                                    PathCubic { x: 27.5; y: 5.5; control1X: 24; control1Y: 3.5; control2X: 25.2; control2Y: 5.5 }
                                    PathLine { x: 0.5; y: 5.5 }
                                }
                            }

                            Rectangle {
                                id: miniDockBar
                                readonly property bool isLeft: layoutBtn.modelData.edge === 2
                                readonly property bool isTaskbar: layoutBtn.modelData.taskbarMode === true
                                readonly property bool fullFlush: isTaskbar || (layoutBtn.modelData.margin === 0 && !isLeft)
                                visible: layoutBtn.modelData.bg3dStyle !== 4 && layoutBtn.modelData.bg3dStyle !== 5
                                x: isLeft ? 2 : (fullFlush ? 2 : (parent.width - width) * 0.5)
                                y: isLeft ? (parent.height - height) * 0.5 : (parent.height - height - (layoutBtn.modelData.margin > 0 ? 2 : 1))
                                width: isLeft ? 4 : (fullFlush ? parent.width - 4 : 24)
                                height: isLeft ? 15 : 4
                                radius: isLeft ? 1.5 : (layoutBtn.modelData.radius > 10 ? 2 : 1)
                                color: layoutBtn.isCurrentMatch ? settingsWin.uiAccent : settingsWin.uiTextPrimary
                                opacity: isTaskbar ? 0.45 : (layoutBtn.isCurrentMatch ? 1.0 : 0.78)

                                // Pontinhos no centro + relógio à direita para diferenciar visualmente o preset Windows 11
                                Row {
                                    visible: miniDockBar.isTaskbar
                                    anchors.centerIn: parent
                                    spacing: 1.5
                                    Rectangle { width: 2; height: 2; radius: 1; color: settingsWin.settingsDark ? "#FFFFFF" : "#111827" }
                                    Rectangle { width: 2; height: 2; radius: 1; color: settingsWin.settingsDark ? "#FFFFFF" : "#111827" }
                                    Rectangle { width: 2; height: 2; radius: 1; color: settingsWin.settingsDark ? "#FFFFFF" : "#111827" }
                                }
                                Rectangle {
                                    visible: miniDockBar.isTaskbar
                                    anchors.right: parent.right
                                    anchors.rightMargin: 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 5
                                    height: 2
                                    radius: 1
                                    color: layoutBtn.isCurrentMatch ? settingsWin.uiAccent : (settingsWin.settingsDark ? "#FFFFFF" : "#111827")
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Label {
                                Layout.fillWidth: true
                                text: layoutBtn.modelData.nome
                                font.pixelSize: settingsWin.fsBody
                                font.weight: Font.DemiBold
                                color: layoutBtn.isCurrentMatch ? settingsWin.uiAccent : settingsWin.uiTextPrimary
                                elide: Text.ElideRight
                            }

                            Label {
                                Layout.fillWidth: true
                                text: layoutBtn.modelData.desc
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
                        id: layoutMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: dock.applyLayoutPreset(layoutBtn.modelData.id)
                    }
                }
            }
        }

        SettingsDivider {}

        CheckBox {
            text: qsTr("Modo Barra de Tarefas completa (ícones ao centro + bandeja e relógio à direita)")
            checked: dock.liveDockTaskbarMode
            onToggled: {
                dock.liveDockTaskbarMode = checked
                if (checked) {
                    if (dock.dockLayoutVertical) {
                        dock.liveDockEdge = 0
                    }
                    // No modo Windows 11, deixa "Sempre Visível" como padrão quando vinha de "Desviar de Maximizadas".
                    if (dock.liveBehaviorAutoHide && dock.liveBehaviorDodgeWindows) {
                        dock.liveBehaviorAutoHide = false
                        dock.liveBehaviorDodgeWindows = false
                    }
                }
            }
            palette.text: settingsWin.uiTextPrimary
        }
    }

    // SEÇÃO 0: ESTILOS PREDEFINIDOS (PRESETS)
    SettingsCard {
        searchTerms: "presets temas premium vidro escuro claro liquido gelo frost neon minimalista catppuccin nord gruvbox dracula tokyo solarizado rose grafite everforest obsidiana obsidian oled pro tahoe cristal visionos prisma cyber aurora boreal ambar ouro rubi titanio escovado destaque cor wallpaper papel de parede hyprland fundo bordas sistema"

        SettingsSectionTitle { text: qsTr("Presets e Temas") }

        Label {
            text: qsTr("Temas Premium")
            font.pixelSize: settingsWin.fsBody
            font.weight: Font.DemiBold
            color: settingsWin.uiTextPrimary
        }
        SettingsSectionHint {
            text: qsTr("Acabamento em vidro multicamada com bordas temáticas, spotlight no cursor e pareamento automático com a barra superior.")
        }

        // Grade em 2 colunas de Temas Premium com prévia visual da doca
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 8
            rowSpacing: 8

            Repeater {
                model: DockTheme.premiumAppearancePresets()

                Rectangle {
                    id: premThemeCard
                    required property var modelData
                    readonly property bool isSelected: dock.livePresetName === modelData.id

                    Layout.fillWidth: true
                    implicitHeight: 62
                    radius: settingsWin.radiusMd
                    color: isSelected
                           ? Qt.rgba(settingsWin.uiAccent.r, settingsWin.uiAccent.g, settingsWin.uiAccent.b, 0.16)
                           : (premThemeMa.containsMouse
                              ? (settingsWin.settingsDark ? "#252B37" : "#E5E7EB")
                              : (settingsWin.settingsDark ? "#181C24" : "#F3F4F6"))
                    border.width: isSelected ? 1.5 : 1
                    border.color: isSelected ? settingsWin.uiAccent : settingsWin.uiCardBorder
                    Behavior on color { ColorAnimation { duration: 110 } }

                    activeFocusOnTab: true
                    Keys.onSpacePressed: dock.applyAppearancePreset(premThemeCard.modelData.id)
                    Keys.onReturnPressed: dock.applyAppearancePreset(premThemeCard.modelData.id)
                    Keys.onEnterPressed: dock.applyAppearancePreset(premThemeCard.modelData.id)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 9
                        anchors.rightMargin: 9
                        anchors.topMargin: 6
                        anchors.bottomMargin: 6
                        spacing: 9

                        // Mini prévia da doca com borda temática, filete especular e micro-ícones
                        Rectangle {
                            id: dockSwatch
                            readonly property color gradA: Qt.color(premThemeCard.modelData.a)
                            readonly property color gradB: Qt.color(premThemeCard.modelData.b)
                            readonly property color gradC: Qt.color(premThemeCard.modelData.c)
                            readonly property color borderCol: premThemeCard.modelData.borderTint ? Qt.color(premThemeCard.modelData.borderTint) : Qt.rgba(1, 1, 1, 0.45)
                            readonly property color sheenCol: premThemeCard.modelData.sheenColor ? Qt.color(premThemeCard.modelData.sheenColor) : "#FFFFFF"
                            readonly property color accentCol: DockTheme.accentPalette(premThemeCard.modelData.accent).focus

                            implicitWidth: 64
                            implicitHeight: 28
                            radius: 9
                            border.width: 1
                            border.color: Qt.rgba(dockSwatch.borderCol.r, dockSwatch.borderCol.g, dockSwatch.borderCol.b, 0.72)
                            clip: true
                            Layout.alignment: Qt.AlignVCenter

                            // Base neutra para swatches translúcidos (Tahoe Cristal / VisionOS Prisma)
                            Rectangle {
                                anchors.fill: parent
                                color: "#151B26"
                                z: -1
                            }

                            gradient: Gradient {
                                orientation: Gradient.Vertical
                                GradientStop { position: 0.0; color: dockSwatch.gradA }
                                GradientStop { position: 0.5; color: dockSwatch.gradB }
                                GradientStop { position: 1.0; color: dockSwatch.gradC }
                            }

                            // Filete luminoso de 1px no topo
                            Rectangle {
                                anchors.top: parent.top
                                anchors.topMargin: 1
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                height: 1
                                color: Qt.rgba(dockSwatch.sheenCol.r, dockSwatch.sheenCol.g, dockSwatch.sheenCol.b, 0.65)
                            }

                            // 4 micro-ícones + pontinho indicador de foco
                            Row {
                                anchors.centerIn: parent
                                spacing: 4

                                Rectangle { width: 8; height: 8; radius: 2.5; color: Qt.rgba(1, 1, 1, 0.55) }
                                Rectangle { width: 8; height: 8; radius: 2.5; color: dockSwatch.accentCol }
                                Rectangle { width: 8; height: 8; radius: 2.5; color: Qt.rgba(1, 1, 1, 0.75) }
                                Rectangle { width: 8; height: 8; radius: 2.5; color: Qt.rgba(1, 1, 1, 0.45) }
                            }

                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 2.5
                                width: 10
                                height: 2
                                radius: 1
                                color: dockSwatch.accentCol
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Label {
                                Layout.fillWidth: true
                                text: premThemeCard.modelData.nome
                                font.pixelSize: settingsWin.fsBody
                                font.weight: Font.DemiBold
                                color: premThemeCard.isSelected ? settingsWin.uiAccent : settingsWin.uiTextPrimary
                                elide: Text.ElideRight
                            }
                            Label {
                                Layout.fillWidth: true
                                text: premThemeCard.modelData.desc || ""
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
                        id: premThemeMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: dock.applyAppearancePreset(premThemeCard.modelData.id)
                    }
                }
            }
        }

        Label {
            text: qsTr("Temas Clássicos e Paletas")
            font.pixelSize: settingsWin.fsHint
            font.weight: Font.DemiBold
            color: settingsWin.uiTextSecondary
            Layout.topMargin: 4
        }

        // Grade uniforme de 4 colunas com amostra de cor do gradiente de cada tema clássico.
        GridLayout {
            Layout.fillWidth: true
            columns: 4
            columnSpacing: 8
            rowSpacing: 8

            Repeater {
                model: DockTheme.classicAppearancePresets()

                SettingsSegmentedButton {
                    required property var modelData
                    Layout.fillWidth: true
                    labelText: modelData.nome
                    showSwatch: true
                    swatchColorA: modelData.a
                    swatchColorB: modelData.b
                    swatchColorC: modelData.c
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
                Label { text: qsTr("Modo (Claro/Escuro)"); color: settingsWin.uiTextSecondary; font.pixelSize: settingsWin.fsHint }
                ComboBox {
                    Layout.fillWidth: true
                    wheelEnabled: false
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
                    wheelEnabled: false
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

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                CheckBox {
                    Layout.fillWidth: true
                    text: qsTr("Puxar cor do wallpaper no tema Hyprland (doca e barra superior)")
                    checked: dock.liveHyprWallpaperTint
                    onToggled: dock.liveHyprWallpaperTint = checked
                    palette.text: settingsWin.uiTextPrimary
                }

                // Amostra ao vivo da cor obsidiana + borda extraídas do papel de parede atual
                Rectangle {
                    visible: dock.hyprWallpaperColors !== undefined
                    implicitWidth: 26
                    implicitHeight: 16
                    radius: 5
                    color: dock.hyprWallpaperColors ? dock.hyprWallpaperColors.dockA : "#12141A"
                    border.width: 1.5
                    border.color: dock.hyprWallpaperColors ? dock.hyprWallpaperColors.dockRim : Qt.rgba(1, 1, 1, 0.25)
                    opacity: dock.liveHyprWallpaperTint ? 1.0 : 0.45
                    antialiasing: true
                }
            }

            SettingsSectionHint {
                Layout.leftMargin: 28
                text: qsTr("Desativado por padrão. Quando ligado, tinge o fundo e as bordas curvas da doca e da barra superior Hyprland com o tom do wallpaper atual.")
            }
        }
    }

    // SEÇÃO 1: ITENS
    SettingsCard {
        searchTerms: "itens tamanho absoluto espacamento espaco distancia icones zoom passar mouse efeitos menu aplicativos apps grade lancador gaveta"

        SettingsSectionTitle { text: qsTr("Itens") }

        Label {
            text: qsTr("Tamanho")
            font.pixelSize: settingsWin.fsHint
            font.weight: Font.DemiBold
            color: settingsWin.uiTextSecondary
            Layout.topMargin: 2
        }

        LatteSliderRow {
            labelText: qsTr("Tamanho dos ícones")
            valueText: Math.round(dock.liveMinIconSize) + " px"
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
            valueText: Math.round(dock.liveIconSpacing) + " px"
            fromValue: 0
            toValue: 28
            stepValue: 1
            currentValue: dock.liveIconSpacing
            uiTextPrimary: settingsWin.uiTextPrimary
            uiAccent: settingsWin.uiAccent
            settingsDark: settingsWin.settingsDark
            onMoved: (val) => dock.liveIconSpacing = val
        }

        SettingsDivider {}

        Label {
            text: qsTr("Efeitos")
            font.pixelSize: settingsWin.fsHint
            font.weight: Font.DemiBold
            color: settingsWin.uiTextSecondary
            Layout.topMargin: 2
        }

        LatteSliderRow {
            labelText: qsTr("Zoom ao passar o mouse")
            valueText: Math.round(dock.liveMaxIconZoomPercent) + "%"
            fromValue: 0
            toValue: 100
            stepValue: 5
            currentValue: dock.liveMaxIconZoomPercent
            uiTextPrimary: settingsWin.uiTextPrimary
            uiAccent: settingsWin.uiAccent
            settingsDark: settingsWin.settingsDark
            onMoved: (val) => dock.setLiveMaxIconZoomPercent(val)
        }

        SettingsDivider {}

        Label {
            text: qsTr("Menu de aplicativos")
            font.pixelSize: settingsWin.fsHint
            font.weight: Font.DemiBold
            color: settingsWin.uiTextSecondary
            Layout.topMargin: 2
        }

        LatteSliderRow {
            labelText: qsTr("Ícones do menu")
            valueText: Math.round(dock.liveAppMenuIconSize) + " px"
            fromValue: 48
            toValue: 128
            stepValue: 4
            currentValue: dock.liveAppMenuIconSize
            uiTextPrimary: settingsWin.uiTextPrimary
            uiAccent: settingsWin.uiAccent
            settingsDark: settingsWin.settingsDark
            onMoved: (val) => dock.liveAppMenuIconSize = Math.round(val)
        }

        SettingsSectionHint {
            text: qsTr("Tamanho dos ícones dentro do menu de aplicativos. Acima de 96 px alguns ícones antigos, que só existem em imagem pequena, podem ficar menos nítidos.")
        }
    }

    // SEÇÃO 2: ESCALA GLOBAL DA DOCK
    SettingsCard {
        searchTerms: "escala global comprimento maximo tamanho proporcao dock"

        SettingsSectionTitle { text: qsTr("Escala") }

        LatteSliderRow {
            labelText: qsTr("Escala global")
            valueText: Math.round(dock.liveScaleFactor * 100) + "%"
            fromValue: 0.5
            toValue: 1.8
            stepValue: 0.05
            currentValue: dock.liveScaleFactor
            uiTextPrimary: settingsWin.uiTextPrimary
            uiAccent: settingsWin.uiAccent
            settingsDark: settingsWin.settingsDark
            onMoved: (val) => dock.liveScaleFactor = val
        }

        SettingsSectionHint {
            text: qsTr("Amplia ou reduz proporcionalmente toda a doca. Tamanho efetivo dos ícones: %1 px × %2% = %3 px.")
                  .arg(Math.round(dock.liveMinIconSize))
                  .arg(Math.round(dock.liveScaleFactor * 100))
                  .arg(Math.round(dock.liveMinIconSize * dock.liveScaleFactor))
        }
    }

    // SEÇÃO 3: PLANO DE FUNDO (MODO VIDRO, PRATELEIRA 3D, ESPESSURA, RAIO, OPACIDADE, LENTE E GRADIENTE)
    SettingsCard {
        searchTerms: "plano fundo vidro prateleira 3d desfoque solido tamanho espessura contorno raio opacidade transparencia lente refractar gradiente cor"

        SettingsSectionTitle { text: qsTr("Plano de fundo") }

        RowLayout {
            Layout.fillWidth: true
            spacing: settingsWin.spaceSm

            SettingsSegmentedButton {
                labelText: qsTr("Padrão")
                selected: dock.liveBg3dStyle === 0
                onClicked: { dock.beginPresetTransition(); dock.liveBg3dStyle = 0 }
            }
            SettingsSegmentedButton {
                labelText: qsTr("Vidro")
                selected: dock.liveBg3dStyle === 3 || ((dock.liveBg3dStyle === 4 || dock.liveBg3dStyle === 5) && dock.isTaskbarMode)
                onClicked: { dock.beginPresetTransition(); dock.liveBg3dStyle = 3 }
            }
            SettingsSegmentedButton {
                labelText: qsTr("Prateleira 3D")
                enabled: !dock.isTaskbarMode
                opacity: enabled ? 1.0 : 0.45
                selected: dock.liveBg3dStyle === 4 && !dock.isTaskbarMode
                onClicked: { dock.beginPresetTransition(); dock.liveBg3dStyle = 4 }
            }
            SettingsSegmentedButton {
                labelText: qsTr("Hyprland")
                enabled: !dock.isTaskbarMode
                opacity: enabled ? 1.0 : 0.45
                selected: dock.liveBg3dStyle === 5 && !dock.isTaskbarMode
                onClicked: {
                    dock.beginPresetTransition()
                    dock.liveBg3dStyle = 5
                    dock.liveDockMargin = 0
                }
            }
        }

        LatteSliderRow {
            labelText: qsTr("Espessura")
            valueText: Math.round(dock.liveDockThickness) + " px"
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
            valueText: Math.round(dock.liveDockRadius) + " px"
            fromValue: 0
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
            valueText: Math.round(dock.liveBgOpacity * 100) + "%"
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

        SettingsSectionHint {
            text: appearanceTab.glassLensAvailable
                  ? qsTr("Exclusivo do tema Vidro Líquido. O vidro deixa ver o papel de parede atravessando a barra, dobrando-o na aresta como uma lente grossa. Só funciona sobre a área de trabalho: com uma janela atrás, o efeito se apaga sozinho.")
                  : qsTr("Exclusivo do tema Vidro Líquido com Modo Vidro ativado. Selecione o preset \"Vidro Líquido\" acima para habilitar a refração de lente.")
        }

        LatteSliderRow {
            enabled: appearanceTab.glassLensAvailable && dock.liveGlassLens
            opacity: enabled ? 1.0 : 0.45
            labelText: qsTr("Intensidade da lente")
            valueText: Math.round(dock.liveGlassLensIntensity * 100) + "%"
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

            SettingsColorField {
                Layout.fillWidth: true
                label: qsTr("Cor A")
                value: dock.liveGradientColorA
                onEdited: (c) => dock.liveGradientColorA = c
            }

            SettingsColorField {
                Layout.fillWidth: true
                label: qsTr("Cor B")
                value: dock.liveGradientColorB
                onEdited: (c) => dock.liveGradientColorB = c
            }

            SettingsColorField {
                Layout.fillWidth: true
                label: qsTr("Cor C")
                value: dock.liveGradientColorC
                onEdited: (c) => dock.liveGradientColorC = c
            }
        }

        SettingsSectionHint {
            visible: dock.liveBg3dStyle === 0
            text: qsTr("Ative o Modo Vidro acima para personalizar as cores do gradiente (no modo sólido, a cor segue o Tema escolhido).")
        }
    }

    // INDICADORES (BÁSICO)
    SettingsCard {
        // Filtro da busca: o card some quando o texto procurado nao bate.
        searchTerms: "indicadores ponto linha barra sublinhado pulso luz tarefas abertas estilo"

        SettingsSectionTitle { text: qsTr("Indicadores de Tarefas") }
        SettingsSectionHint { text: qsTr("A marca que assinala uma aplicação aberta.") }

        RowLayout {
            Layout.fillWidth: true
            spacing: settingsWin.spaceSm

            SettingsSegmentedButton { labelText: qsTr("Ponto"); selected: dock.liveIndicatorStyle === 0; onClicked: dock.liveIndicatorStyle = 0 }
            SettingsSegmentedButton { labelText: qsTr("Linha"); selected: dock.liveIndicatorStyle === 1; onClicked: dock.liveIndicatorStyle = 1 }
            SettingsSegmentedButton { labelText: qsTr("Barra"); selected: dock.liveIndicatorStyle === 2; onClicked: dock.liveIndicatorStyle = 2 }
            SettingsSegmentedButton { labelText: qsTr("Sublinhado"); selected: dock.liveIndicatorStyle === 3; onClicked: dock.liveIndicatorStyle = 3 }
            SettingsSegmentedButton { labelText: qsTr("Pulso"); selected: dock.liveIndicatorStyle === 4; onClicked: dock.liveIndicatorStyle = 4 }
        }
    }
}
