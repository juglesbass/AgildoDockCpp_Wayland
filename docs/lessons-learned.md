# Lições Aprendidas (Wayland / KWin / Qt 6)

Registro técnico de bugs reais investigados e resolvidos na AgildoDock para evitar regressões futuras.

## 1. Máscara de entrada Wayland (`wl_surface_commit` obrigatório)
- Em `Qt6::WaylandClient`, `QWindow::setMask()` atualiza `wl_surface.set_input_region`, mas **não envia `wl_surface.commit()`** quando a cena está parada.
- **Sintoma:** a faixa transparente reservada para os ícones ampliados da superfície `LayerTop` continua capturando cliques de botões de janelas atrás da doca (como o rodapé *Aplicar & Fechar* das Preferências).
- **Solução:** sempre emitir `wl_surface_commit` + `wl_display_flush` imediatamente em `TaskBackend::setPointerInputRect`.

## 2. HiDPI no `QQuickImageProvider` (`devicePixelRatio`)
- `QIcon::pixmap(logicalSize, dpr)` retorna um `QPixmap`/`QImage` cujo `devicePixelRatio()` já vem marcado como `dpr` (ex.: `2.25` em TV 4K escalada).
- Desenhar essa imagem via `QPainter` em um canvas de `devicePixelRatio == 1.0` sem normalizar faz o Qt dividir as dimensões por `dpr`, encolhendo ícones em `2.25×` ou distorcendo o enquadramento.
- **Solução:** em [`src/core/dock_icon_provider.cpp`](../src/core/dock_icon_provider.cpp), chamar `img.setDevicePixelRatio(1.0)` após converter e também normalizar antes do `QPainter::drawImage` em `fitCenteredSquare()`.

## 3. Fechamento do App Menu com blur KWin (`ScaleEffect`)
- Animar `panel.opacity` em QML ou desligar `KWindowEffects::enableBlurBehind` antes de esconder uma janela popup `LayerOverlay` cria um corte seco: o blur some antes do fundo ou o compositor pisca.
- **Solução:** em [`qml/popups/DockAppMenuWindow.qml`](../qml/popups/DockAppMenuWindow.qml), delegar abertura e fechamento ao compositor (`ScaleEffect` do KWin) e chamar `openGraceTimer` (120 ms) antes do fechamento por perda de foco.

## 4. `anchors.*` condicionais em troca de borda
- `anchors.*` ternários condicionais ligando/desligando bordas (`isHorizontal ? anchors.bottom : undefined`) deixam restrições antigas presas no `QQuickItem` ao alternar `liveDockEdge` em tempo real, gerando retângulos azuis esticados ou deslocados.
- **Solução:** usar `x` e `y` explícitos calculados reativamente em [`qml/dock/DockIconDelegate.qml`](../qml/dock/DockIconDelegate.qml) (`activeIndicator`) e [`qml/dock/DockBlurBackground.qml`](../qml/dock/DockBlurBackground.qml).

## 5. Blur em temas planos e substrato de alfa
- O KWin descarta do blur regiões cujo alfa efetivo cai abaixo do `ignore_alpha` do compositor.
- **Solução:** manter o piso mínimo de 3% de alfa no substrato em [`qml/dock/DockBlurBackground.qml`](../qml/dock/DockBlurBackground.qml) tanto para Vidro quanto para temas planos com `liveBgOpacity < 0.05`.

## 6. `ListModel` com diff em vez de troca de array JS (`PipeWire` e `SNI`)
- Trocar o array JS vinculado a um `Repeater` destrói todos os delegates existentes e os recria do zero.
- Em miniaturas ao vivo PipeWire (`DockWindowPreviewWindow.qml`) e na bandeja SNI (`DockTopBarWindow.qml`, `DockTaskbarRightZone.qml`), isso recria streams no `zkde_screencast_unstable_v1` e imagens `sniicon`.
- **Solução:** manter `ListModel` persistente com sincronização por chave (`uuid`/`key`) preservando delegates vivos.

## 7. Geometria de minimização por ícone no KWin Wayland
- Ao sair do modo de miniaturas na doca (`liveMinimizedWindowsPosition !== 0`) para *Ícone do app* (`0`), `PlasmaWaylandManager::Private::defaultMinGeomRect` permanecia preenchido e os delegates só enviavam `set_minimized_geometry` em `onIsRunningChanged`.
- **Solução:** limpar `defaultMinGeomRect` com `clearDefaultMinimizedGeometry()` e resincronizar a geometria de todos os ícones em execução quando mudam `windowsUpdated`, layout, tamanho, espaçamento ou escala.

## 8. Armadilhas de layout QML
- **`QtObject` não tem default property:** filhos como `Connections` ou `Timer` dentro de um `QtObject` (ex.: `DockPhysicsState.qml`) devem estar ligados a uma `property var`.
- **`Text` com `anchors.right` dentro de `Column`:** zera a largura implícita da `Column` e corta o conteúdo na borda direita da janela. Usar `width` explícito na `Column` + `width` e `horizontalAlignment: Text.AlignRight` nos `Text`.
