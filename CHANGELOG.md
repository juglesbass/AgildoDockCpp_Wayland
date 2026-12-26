# Changelog

Todas as alterações notáveis deste projeto são documentadas neste ficheiro.

## [2.3.5] — 2026-12-26

### Corrigido
- **Falso positivo de janela por título no Hyprland:** `DockHyprlandHelper::clientMatchesCommand` restringiu o casamento por substring no título (`clientTitleLower.contains(appName)`) exclusivamente para web apps (`--app-id=`), evitando que janelas de outros aplicativos cujo título contenha o nome de um app (ex.: editor/navegador com o nome de outro app no título) sequestrem o clique na Doca em vez de abrir o aplicativo correto. Inclui proteção para `clientClsLower` vazio e teste de regressão em `test_taskbackend.cpp`.

## [2.3.4] — 2026-12-24

### Adicionado & Melhorado
- **Revelação da Doca e Barra Superior sobre vídeos em tela cheia de navegadores (Hyprland):** detecção fail-safe via Hyprland IPC (`fullscreenOnMonitor`, `fullscreenBrowserOnMonitor` e lista configurável `fullscreenBrowserClasses`) verificando `class` e `initialClass` por monitor — jogos (Steam/Proton), emuladores e apps fora da lista continuam 100% ocultos (`win->hide()`).
- **Sobreposição sem reflow + sensor fino de 2 px + dwell anti-acidente:** sobre vídeos em tela cheia de navegadores permitidos, Doca e Barra Superior permanecem em `LayerOverlay` com `exclusiveZone = 0` e `KeyboardInteractivityNone` (preservando atalhos do player e evitando qualquer redimensionamento/piscada), recolhidas com `input_region` de `2 px` e atraso configurável (`100–600 ms`, padrão `280 ms`) para não interferir na barra de progresso do vídeo.
- **Configurações, i18n e testes:** novos controles em *Comportamento → Visibilidade* (ativar/desativar, slider de atraso e lista de classes de navegadores persistidos em `AgildoDock.conf`), traduções atualizadas (`en_US`, `pt_BR`, `pt_PT`) e novos testes unitários em `test_taskbackend.cpp`.

## [2.3.3] — 2026-12-21

### Adicionado & Melhorado
- **Animação de entrada sincronizada estilo macOS (Doca + Barra Superior):** na inicialização da sessão, Doca e Barra Superior surgem juntas em uníssono travadas no VSync (`FrameAnimation`, `640 ms` / `440 ms` no perfil rápido, curva Bézier `(0.16, 1.0, 0.30, 1.0)` em opacidade `1.0` sem pop de blur), acompanhadas de cascata suave nos ícones do centro para fora, funcionando em todos os temas, layouts e nas 4 bordas.

### Corrigido
- **Piscada da Barra Superior na inicialização do sistema:** `DockHyprlandHelper::applyDockLayerRules()` movido para antes de `engine.load()`, `topBarLoader` ativado somente após `loadInitialState()` concluir (`settingsApplied`) e `syncHyprTopBarBlurAlpha()` executado antes do primeiro `win->show()`, eliminando o quadro inicial no estilo padrão ou com animação do compositor no boot.

## [2.3.2] — 2026-12-21

### Adicionado & Melhorado
- **Miniaturas nativas no Hyprland (`hyprland_toplevel_export_v1`):** novo capturador Wayland nativo (`dock_hyprland_capture.cpp`) via `wl_shm` + `memfd_create` fora da GUI thread (zero processos externos, zero FDs ociosos), trazendo previews reais tanto nas miniaturas minimizadas (incluindo workspace `99` do `agildowin`) quanto no popup de pré-visualização ao passar o mouse.
- **Transição suave entre temas e layouts:** crossfade de `220 ms` entre fundos (*Vidro*, *Padrão*, *Prateleira 3D* e *Hyprland Notch*), fade nos squircles `hyprIconTile`, animação de margem/espessura/raio/gradiente/largura na Doca, Barra Superior e Prévia ao trocar de tema ou layout (mantendo sliders e onda instantâneos).
- **Padrão de minimização inteligente por ambiente:** *No ícone* (`0`) por padrão no Hyprland e no layout *Windows 11*, preservando *À direita* (`2`) nos temas macOS/KDE Plasma; badge de aplicativo exibido somente quando a miniatura real está pronta (evitando ícone duplicado no fallback).
- **Animações sincronizadas no VSync (`FrameAnimation`) e otimizações de memória/CPU:** deslize da Doca e da Barra Superior alinhado ao VSync em pixels físicos, bloqueio de subárvore via `opacity: 0` sem colapsar `Row`/`RowLayout` no Qt 6 e melhorias contínuas na bandeja SNI, menu de janelas e suíte de testes.

### Corrigido
- **Atraso/piscada do fundo da Doca ao revelar sobre janelas:** eliminado o colapso de largura do `QQuickBasePositioner` (`visible: false` substituído por `opacity: 0` com `enabled: false`), mantida opacidade `1.0` durante o deslize para evitar cruzar `ignore_alpha` e FBOs temporários, snap imediato da lente `DockGlassLens` antes do 1º quadro e remoção do `clearBlurRegion()` fora de fase ao acordar.
- **Mesmo ajuste aplicado na Barra Superior (`DockTopBarWindow.qml`):** prevenção de salto de largura nas Ilhas/Notch e pop de blur ao desviar de janelas ativas ou maximizadas.
- **Detecção de janelas minimizadas no Hyprland (`TaskBackend::minimizedWindows`):** incluídas janelas no workspace `99` (`kMinimizedWorkspace`) com resolução completa de metadados `.desktop`.

## [2.3.1] — 2026-12-18

### Melhorado & Corrigido
- **Curvas analíticas na GPU (`Shape.CurveRenderer`):** todos os fundos vetoriais da Doca (*Hyprland Notch*, *Prateleira 3D*), da Barra Superior (*Hyprland Notch*) e das prévias de layout passam a usar `Shape.CurveRenderer` com `RoundJoin`/`RoundCap` e deslocamento interno de `0.5 px` no contorno, eliminando serrilhado nas curvas arredondadas e o corte da borda superior.
- **Blur limpo no Hyprland (`ignore_alpha` dinâmico):** calibração automática de `ignore_alpha` proporcional à opacidade real da superfície (`0.36` no *Hyprland Notch*, `0.20` em popups/Menu de Aplicativos e `0.03` sobre piso `0.045` em *Liquid Glass*/*Prateleira 3D*), removendo o halo serrilhado do blur nos cantos curvos sem abrir buracos em temas translúcidos.
- **Animações sincronizadas & zero trabalho extra no Hyprland:** tempos de deslize refinados para `300 ms / 280 ms` em sintonia com o compositor e retorno imediato em `syncTopBarBlurOnly()` no Hyprland (eliminando alocações JS por quadro durante o deslize da barra).
- **Menu de Aplicativos uniforme em HiDPI/4K:** dimensionamento consistente e padronizado de ícones na grade, lista e overlays (`dock_icon_provider.cpp` e `DockAppMenu*.qml`).
- **Desviar de janelas ativas no Hyprland:** correção na detecção de sobreposição logo na abertura de aplicativos não fixados na doca.

## [2.3.0] — 2026-12-17

### Adicionado & Melhorado
- **Tema Hyprland Notch (Doca + Barra Superior):** novo estilo de layout *Hyprland* com cantos invertidos suaves (`DockHyprlandNotchBackground.qml`, `DockTopBarNotchBackdrop.qml`, `DockTopBarGlassCapsule.qml`) e opção de puxar as cores de fundo/bordas diretamente do wallpaper atual.
- **Integração nativa Hyprland + AgildoWin:** sincronização em tempo real de *Game Mode* e *Modo Zen* via `$XDG_RUNTIME_DIR/agildowin/state` (`QFileSystemWatcher` com rearmamento após `rename`), limpeza de estado no `configReloaded`, reconexão automática do `.socket2.sock` com re-sincronização e suporte a eventos `pin>>`, além de modo *Desviar da Janela Ativa* na Barra Superior e janelas/menus com animações nativas do Hyprland.
- **Zero polling ocioso & wallpapers 8K:** removida a varredura periódica `/proc` de `1400 ms` em sessão Hyprland e o polling de `3000 ms` via `awww query` (substituído por leitura direta do cache binário `awww`/`swww` via `inotify`), pausa automática do Monitor de Hardware, `clockTimer`, `scheduledThemeTimer` e fallback de Caps Lock quando oculto/tela cheia/Game Mode (`0.000%` CPU ocioso), e `QImageReader::setAllocationLimit(1024)` para wallpapers 8K.

### Corrigido
- **Estabilidade no Hyprland e ícones `.desktop`:** estabilização de hover, onda, revelação e escala da Barra Superior/popups no Hyprland; validação de caminhos locais em `Icon=` via `QImageReader::canRead()` com fallback automático para o `.desktop` do sistema quando um ícone personalizado estiver ausente ou ilegível, além de invalidação imediata do cache `image://dockicon/` ao recarregar arquivos `.desktop`.

## [2.2.6] — 2026-12-09

### Corrigido & Melhorado
- **Inicialização e varredura assíncrona de apps:** deduplicação da varredura assíncrona de aplicativos conhecidos (`loadKnownAppsAsync`) e adiamento consistente dos watchers para após o primeiro quadro da doca.
- **Testes e CI com KWin Wayland real:** endurecimento do script `tests/run-with-kwin.sh`, adição de job de integração KWin Wayland no GitHub Actions (`.github/workflows/build.yml`) com limpeza de `cap_sys_nice` e garantia de `dbus machine-id` no container, além de cobertura adicional em `test_taskbackend`.

## [2.2.5] — 2026-12-06

### Corrigido & Melhorado
- **Apps lançados isolados em `app.slice` (systemd):** lançamento via `StartTransientUnit` com `ExitType=cgroup`, `Slice=app.slice` e sanitização de ambiente (`Environment=`), garantindo que reiniciar ou atualizar a doca nunca feche apps abertos por ela (incluindo apps com fork duplo como navegadores e Flatpaks), além de `KillMode=process` em `data/agildodock.service`.
- **Inicialização mais rápida:** varredura de apps conhecidos (`loadKnownAppsAsync` em `QtConcurrent::run`) e inicialização de watchers adiadas para depois do primeiro quadro da doca.
- **Desviar de janelas maximizadas + overlays e Barra Superior:** abrir o Menu de Aplicativos ou popups próprios da doca sobre uma janela maximizada não perde mais o estado maximizado nem dispara reserva de `exclusiveZone` (mantendo a janela maximizada intacta); `configureTopBarWindow()` agora aplica `setExclusiveEdge(AnchorTop)` e faz commit imediato na superfície Wayland ao alterar `exclusiveZone`/margens; e o modo *Desviar de janelas maximizadas* (doca + Barra Superior) passa a ser o padrão nos estilos macOS.
- **Clique em app já focado por modo:** minimiza no modo *Windows 11 / Barra de Tarefas* ou quando o destino ao minimizar é o ícone do aplicativo, preservando o foco no modo macOS com miniaturas laterais (e mantendo *WindowView* para 2+ janelas).
- **Calendário, Áudio, Hyprland e Preferências:** popup do calendário respeitando formato 12h/24h e locale do sistema; reconexão contínua do cliente PulseAudio/PipeWire a cada 15 s sem desistir; faixa *Mostrar área de trabalho* oculta no Hyprland; opção para fixar ou desafixar o gerenciador de arquivos na 1ª posição; aviso em log caso a versão minor do Qt em execução difira da compilada; strings de UI C++ traduzidas (`en_US`, `pt_BR`, `pt_PT` 100% sincronizados).
- **CI e testes reais no KWin Wayland:** adicionadas dependências `glib2`, `kguiaddons` e `libpulse` no CI e suíte de integração real com `kwin_wayland --virtual` (`tests/run-with-kwin.sh` + `test_wayland_integration`) cobrindo `exclusiveZone`, foco de overlays sobre janelas maximizadas, minimização/restauração e `XDG_ACTIVATION_TOKEN`.

## [2.2.4] — 2026-12-06

### Adicionado & Melhorado
- **Subsistemas 100% nativos (zero subprocessos CLI / zero polling):** controle de volume, mudo e troca de saídas de áudio via `libpulse` + `pa_glib_mainloop` (`DockAudioClient`, removendo `wpctl`/`pactl`), Wi-Fi e VPN via NetworkManager D-Bus (removendo `nmcli`), indicador de Caps Lock orientado a eventos via `KModifierKeyInfo` (`KF6::GuiAddons`, removendo polling `/sys` de 350 ms no KWin), bateria orientada a eventos via `org.freedesktop.UPower` (`DisplayDevice` D-Bus) e lançamento `.desktop` nativo com `KWaylandExtras::xdgActivationToken` e `org.freedesktop.Application.Activate` (removendo `kioclient`/`gio`).
- **Folga configurável da zona exclusiva Wayland (`0–24 px`):** novos controles *Folga da zona exclusiva* nas Preferências (aba *Comportamento → Visibilidade* para a doca e aba *Barra Superior* para a barra) aplicados nativamente via `zwlr_layer_surface_v1.set_exclusive_zone` com persistência em perfis e desfazer/refazer.
- **Logo colorido da distro na Barra Superior:** ícone oficial da distribuição renderizado em cores originais (sem máscara chapada) com suporte ao fallback `org.cachyos.hello`.

### Corrigido
- **KWin Visão Geral (*Overview* / *WindowView*):** scopes semânticos nativos do Layer-Shell (`dock`, `notification`, `tooltip`, `on-screen-display` fora do Hyprland) e congelamento do estado durante o *Overview*, evitando que a doca encolha ou deslize para `(0, 0)` ao ativar a visão geral.
- **Clique esquerdo estilo macOS:** clicar num aplicativo já focado não o minimiza mais; mantém o foco (ou abre o *WindowView* quando houver 2+ janelas).
- **Menu Global e nome do app na Barra Superior:** abrir o menu do aplicativo ativo na barra não troca mais o título para *Área de Trabalho* nem oculta o Menu Global enquanto o popup recebe foco.
- **Inicialização limpa & cursor de lançamento:** removida a janela inicial fechada via workaround (`visible: false` no QML antes do Layer-Shell) e suprimido o ícone extra saltitante de `StartupFeedback` no cursor ao abrir apps preservando a ativação nativa de foco XDG.

## [2.2.3] — 2026-12-05

### Adicionado & Melhorado
- **Gerenciador de arquivos permanente (estilo Finder):** o gerenciador padrão detectado (`Dolphin`, `Nautilus`, `Thunar`, `pcmanfm-qt`, etc.) agora vem fixado por padrão na 1ª posição da doca e protegido contra remoção ou deslocamento (mantendo atalhos de pasta/Lixeira removíveis).
- **Área dinâmica e estado em execução 100% nativos:** lista de apps não fixados (`getUnpinnedApps`) e indicador `isAppRunning` agora usam diretamente eventos do compositor (`org_kde_plasma_window_management` no Plasma Wayland e `socket2` no Hyprland), eliminando o atraso de polling `/proc` no Plasma Wayland.
- **Animação sedosa estilo macOS na área dinâmica:** abertura e fechamento progressivos dos slots e da divisória dinâmica desde `0 px` em sincronia com o vidro/blur e a onda magnética.
- **Miniaturas minimizadas instantâneas em thread dedicada:** `DockSnapshotWorker` move o `PipeWireSourceStream` e o redimensionamento para uma thread separada e inicia a captura imediatamente no `state_minimized` do KWin, com crossfade suave de 140 ms.

### Corrigido
- **Visão geral de janelas (Exposé) ao clicar em app focado com 2+ janelas:** preservado `m_lastActiveWindowUuid` durante a janela de transição da superfície LayerShell com `KeyboardInteractivityOnDemand`, normalizando handles para `WindowView1.activate`.
- **Parser de `.desktop` (`parseDropInfo`):** leitura restrita à seção `[Desktop Entry]`, evitando vazamento de `Name`/`Exec` de seções `[Desktop Action ...]` (ex.: `Store` na Steam).

## [2.2.2] — 2026-12-03

### Corrigido & Melhorado
- **Zona exclusiva / colisão Wayland restaurada (estilo `v2.0.0`):** corrigida a regressão da refatoração que zerava `exclusiveZone` em *Desviar de Maximizadas* e *Desviar da Janela Ativa* mesmo sem janela maximizada ou cobrindo a tela; cálculo mantido justo à barra (`effectiveBarThickness + margem`), com `setExclusiveEdge()`, `wl_surface_commit()` imediato e aplicação síncrona antes de `window->show()` na inicialização.
- **Preset *Compacta* (`compact-minimal`):** novos padrões com espessura `52`, Barra Superior ativada e modo *Desviar de Maximizadas* ativado (coberto em `tests/tst_DockTheme.qml`).

## [2.2.1] — 2026-12-03

### Adicionado
- **Estilo de layout *macOS Clássico 3D* (*Prateleira 3D*):** novo modo de fundo em trapézio 3D de vidro cristalino (`DockShelf3dBackground.qml`, `bg3dStyle = 4`) com polígono de blur do KWin alinhado aos 4 lados, substituindo *Painel KDE* nos 6 *Estilos de Layout* com prévia dedicada na aba *Aparência*.
- **Modo Windows 11 aprimorado:** bandeja do sistema colapsável (`^`) com popup de ícones ocultos (`DockTopBarTrayPopup.qml`), faixa lateral **Mostrar área de trabalho** (`toggleShowDesktop()`), formato de relógio configurável por locale (`topBarClockFormat`) e modo *Sempre Visível* mantido como padrão.
- **Ícone da distro adaptativo na Barra Superior:** logo do menu do sistema renderizado como máscara (`isMask: true`) acompanhando automaticamente `barTextPrimary` e o contraste adaptativo da barra.

### Corrigido & Otimizado
- **Máscara de entrada Wayland (`LayerTop`) em docas finas:** corrigido o fallback que desativava o recorte de ponteiro quando `restReach < pointerMaskMinMarginPx` (ex.: `dockThickness = 36` em escala `0.8`), garantindo que cliques nos botões *Aplicar*, *Aplicar & Fechar* e *Cancelar* das Configurações nunca sejam interceptados.
- **Bandeja do sistema (SNI):** tooltips substituídos por janela click-through não bloqueante (liberando clique esquerdo/direito imediato nos ícones), remoção automática de sufixos técnicos (`_status_icon_N`) nos títulos e guarda de abertura do menu de contexto na Barra Superior.
- **Prévia ao vivo, blur e animação de minimizar:** janela de preview sem ativação/roubo de foco, captura GPU única via `grabToImage` (evitando stream PipeWire 4K duplicado) com diff incremental via `ListModel`, sincronização contínua do blur durante o deslize da doca e geometria de minimização estabilizada ao desmaximizar janelas.
- **CI, documentação e higiene:** verificação automática de sincronia de versão (`scripts/check_version_sync.py`), validação de higiene do `CMakeLists.txt` no workflow de lint, `clang-format` e documentação interna (`AGENTS.md`, `docs/lessons-learned.md`).

## [2.2.0] — 2026-12-02

### Adicionado
- **6 Estilos de Layout em 1 clique (*Estilos de Layout*):** *macOS Tahoe*, *Windows 11*, *Painel KDE*, *Ubuntu Lateral*, *Compacta* e *Ilha Flutuante*, com miniaturas esquemáticas na aba *Aparência*.
- **Modo Windows 11 / Barra de Tarefas completa (`DockTaskbarRightZone`):** barra inferior de largura total em superfície única com ícones centralizados, bandeja do sistema (SNI), Acesso Rápido (Rede/Volume/Bateria), sino de notificações, monitor de hardware compacto e relógio/data em 2 linhas abrindo Calendário, Centro de Controle, Notificações e Toasts para cima.
- **3 novos presets de tema:** *Gelo (`Frost`)*, *Everforest* e *Obsidiana (`Obsidian`)* completando a grade uniforme 4×4 (16 temas) com amostra visual de cores em cada cartão.
- **Ícones HiDPI + recarga ao vivo:** preferência por variantes `@2x`/`@3x` conforme `devicePixelRatio` da tela e atualização instantânea dos ícones da doca ao trocar o tema de ícones do sistema no KDE/Qt6.
- **Física balística macOS Tahoe no lançamento:** salto inicial e pouso amortecido sem corte no ar ao abrir apps rápidos, além de sombra de contato sutil sob cada ícone.

### Corrigido & Melhorado
- **Minimizar para o ícone do aplicativo:** sincronização contínua da geometria de todos os ícones em execução com o KWin Wayland (`set_minimized_geometry`), limpeza automática do fallback da zona de miniaturas, rótulos claros em *Comportamento → Destino ao minimizar janelas* e travamento direto no ícone com prévia ao vivo ativada no modo *Windows 11*.
- **Estabilidade da prévia ao vivo ao passar o mouse:** eliminação de prévias presas ao navegar rapidamente pela dock entre apps abertos, ícones fechados e bandeja.
- **Animação do Menu de Aplicativos:** abertura imediata e fechamento fluido delegado integralmente ao `ScaleEffect` nativo do compositor (sem corte seco do blur), além de pílulas de categoria maiores (`14 px`) e fechamento por segundo clique no ícone do lançador.
- **Configurações:** desativado o scroll acidental do mouse em sliders e comboboxes, ícones monocromáticos (`-symbolic`) na barra lateral, liberação dos módulos compartilhados na aba *Barra Superior* quando em modo *Windows 11*, e persistência completa de layout nos *Perfis Rápidos* e *Restaurar Padrões*.
- **Padrões iniciais na primeira execução:** espaçamento de ícones em `6 px`, zoom em `50%` e ícones do menu de aplicativos em `64 px`; correção do artefato retangular azul nos indicadores ao trocar a doca de borda.
- **Refatoração modular C++/QML:** decomposição de `taskbackend.cpp`, `plasma_wayland_manager.cpp`, `dock_hyprland_helper.cpp`, `dock_topbar_backend.cpp`, `dock_topbar_controls.cpp`, `dock_wallpaper_source.cpp`, `main.qml`, `DockAppMenuWindow.qml` e `DockSettingsWindow.qml` em módulos menores e coesos.

## [2.1.3] — 2026-11-30

### Adicionado
- **Espaçamento dos ícones da dock:** novo slider em *Aparência → Itens* para ajustar o espaço entre ícones.
- **Ordem igual à Dock do macOS:** um único divisor, com janelas minimizadas posicionadas entre *Downloads* e *Lixeira*.

### Corrigido
- **Downloads/Lixeira com zoom ao passar o mouse:** os slots voltam a crescer com o efeito de onda (removido tamanho explícito do `Loader` que quebrava o binding de largura).
- **Espaçamento mais compacto estilo macOS:** `baseItemPaddingPx` reduzido de 15 para 4.
- **Minimizar no KDE Plasma:** eliminado o engasgo ao minimizar; a miniatura da janela agora é atualizada em minimizações seguintes em vez de ficar congelada na primeira captura.
- **Temas:** detalhes de ícones monocromáticos preservados e blur do KWin corrigido em temas planos e na Barra Superior.
- **IPC:** eliminada a corrida de arranque simultâneo de duas instâncias com `QLockFile` atômico.
- Endurecimento de PipeWire, backup e launcher; backend da Barra Superior modularizado.

### Interface
- **Janela de Preferências:** escala de espaçamento unificada (grid de 4 px), um único estilo de título de secção, selo *Avançado* reutilizável e cores de estado semânticas; traduções `en_US`, `pt_BR` e `pt_PT` atualizadas.

### Build & CI
- **AUR:** paralelismo da compilação limitado pela RAM disponível (~1,5 GiB por job), evitando OOM em máquinas com 8 GB.
- Novo job de CI com Sanitizers.

## [2.1.2] — 2026-11-28

### Corrigido & Segurança
- **Launcher sem falha silenciosa (`DockAppLauncher`):** cadeia de fallback `kioclient exec` -> `gio launch` -> execução direta via `QProcess::splitCommand` (removendo field codes `.desktop` e expandindo `~` / `~/`) -> `sh -c` apenas com operadores de shell ou último recurso, com aviso em `qWarning` quando `startDetached()` falha.
- **Controle de volume e áudio:** corrigida a sintaxe inválida `"5+%"` em `TaskBackend::adjustVolume` (`wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+`/`5%-` e `pactl set-sink-volume @DEFAULT_SINK@ +5%`/`-5%`) e tratamento de `QProcess::FailedToStart` em `DockTopBarBackend::refreshAudio`.
- **Scanner de processos (`DockProcessScanner`):** leitura de `/proc/*/cmdline` ampliada para 8192 bytes preservando separadores `\0`, eliminação de falsos positivos (Steam, `code-insiders`, interpretadores Python/`env`) reutilizando `DockBrowserUtils::processRunsExec`, índice dedicado `m_pwaApps` para PWAs (`--app-id=`) e centralização de daemons ignorados (`noctalia`, `lact-daemon`, `lact daemon`).
- **Hardening do socket IPC (`DockIpcServer`):** socket movido de `/tmp` para `$XDG_RUNTIME_DIR` (com sanitização de `WAYLAND_DISPLAY` e truncamento por hash acima de 100 bytes), `QLocalServer::UserAccessOption` e limites de leitura por linha/buffer.
- **Privacidade (Clima):** widget de clima agora vem desligado por padrão na primeira execução (`false`), com `User-Agent` dinâmico (`AgildoDock/2.1.2`) e documentação explícita dos endpoints consultados.

### Build, Empacotamento & Testes
- **CMake:** uso de `find_package(PlasmaWaylandProtocols REQUIRED)`, geração de ícones PNG no diretório de build (compatível com árvore somente leitura e fallback sem `librsvg`) e targets de teste condicionados a `BUILD_TESTING`.
- **AUR & CI:** `optdepends` atualizados com `kde-cli-tools`, `wireplumber` e `pipewire-pulse`; `permissions: contents: write` adicionado no job `release` do GitHub Actions; remoção de arquivos legados (`packaging/PKGBUILD`, `packaging/publicar-no-github.sh` e gitlink quebrado `pacote_aur`).
- **Testes unitários:** novos testes para `DockProcessScanner`, `DockAppLauncher::resolveLaunchPlan`, `DockIpcServer` e padrão `weatherEnabled() == false`.

## [2.1.1] — 2026-11-28

### Corrigido & Internacionalização (i18n)
- **Tradução 100% completa (`en_US`, `pt_BR`, `pt_PT`):** adicionadas traduções para todas as novas strings do Lançador macOS 26 Tahoe (*Apps*, *Productivity & Finance*, *Entertainment*, *Creativity*, *Games*, *Social*, *Grid*, *List*, *Hidden Apps*, *Default Size*) e do atalho *Open Agildo Monitor* na Top Bar.
- **Fallback automático para inglês em qualquer locale não-português:** sistemas em `en_*`, `de_*`, `es_*`, `fr_*`, `C` etc. agora carregam automaticamente `en_US` na primeira execução; previsão do tempo (condições WMO e geocodificação Open-Meteo) também segue o idioma ativo.
- **Metadados do AUR em inglês:** `pkgdesc` e `optdepends` padronizados em inglês conforme as diretrizes do Arch User Repository.

## [2.1.0] — 2026-11-28

### Adicionado
- **Lançador de Aplicativos estilo macOS 26 Tahoe (Liquid Glass):**
  - Novo ícone nativo Tahoe Apps (`tahoe-apps.svg`) posicionado na posição #2 da dock (logo após o gerenciador de arquivos) tanto no modo horizontal quanto vertical, com suporte completo à onda e reordenação por arrasto.
  - Cabeçalho minimalista *Aplicativos* com busca integrada, menu `•••` (Grade/Lista/Ocultos/Redefinir Tamanho), as 7 pílulas de categoria do Tahoe com alternância por clique e grade fixa de **7 colunas** com faixa superior de 7 aplicativos sugeridos e divisor sutil.
  - Ancoragem centralizada no Wayland (`AnchorTop`) com largura fixa no padrão Tahoe, redimensionamento suave exclusivamente para baixo em 1:1 (sem oscilação lateral) e controle de tamanho dos ícones conectado em tempo real às Preferências (`liveAppMenuIconSize`).
- **Atalho rápido para o Agildo Monitor na Top Bar:** novo botão *Abrir Agildo Monitor* no popup de Monitor de Hardware da Barra Superior quando o `agildomonitor` está instalado.

### Otimizado & Refatorado
- **Eliminação completa de subprocessos auxiliares:** remoção do `kwin_dbus_helper`, lixeira 100% nativa (`QFile::moveToTrash()` + esvaziamento FreeDesktop por ponto de montagem), ações de sessão puramente via D-Bus (sem `loginctl`/`systemctl`), IPC direto no socket UNIX do Hyprland (sem `hyprctl`) e Luz Noturna via `KF6::ConfigCore` (sem `kwriteconfig6`).
- **Arranque instantâneo do Liquid Glass:** remoção de decodificações redundantes do wallpaper na inicialização e cache binário de faixa em disco (`~/.cache/AgildoSoft/AgildoDock/wallpaper_lens/`), reduzindo o pico de memória inicial de ~612 MB para ~107 MB e o tempo de CPU no arranque de 2,71 s para 0,79 s.

### Corrigido
- Troca dinâmica de borda da dock (quadrado de blur residual, remapeamento LayerShell, auto-ajuste vertical e áreas de clique).

## [2.0.1] — 2026-11-28

### Corrigido
- **Região de clique Wayland (`wl_surface.commit` imediato após `setMask`)**: no Qt 6 Wayland, `QWaylandWindow::setMask()` atualiza `wl_surface.set_input_region` sem enviar `wl_surface.commit()`, fazendo o KWin manter a faixa transparente superior da camada `LayerTop` (~223 px) bloqueando cliques em janelas atrás da doca (incluindo o rodapé *Aplicar & Fechar* das Preferências) sempre que a cena da doca estava parada. Agora o `commit` e o `wl_display_flush` são enviados imediatamente.
- **Máscara justa em repouso**: quando a doca não está sob o cursor, a área clicável cobre apenas a pílula visível da barra (expandindo para os ícones ampliados somente durante a onda), garantindo cliques livres nas barras inferiores de qualquer janela acima da doca.
- **Rodapé da janela de Preferências**: altura padrão ajustada para folga acima da doca, `Layout.preferredHeight`/`z` explícitos no cabeçalho e rodapé, gravação imediata do campo de cidade do clima ao salvar e fechamento limpo de `_closingByApply`.

## [2.0.0] — 2026-11-27

### Barra Superior Integrada (Liquid Glass Top Bar)
- **Top Bar Nativa estilo macOS**: modos Clássico e Flutuante com contraste adaptativo baseado na luminosidade do wallpaper, ocultação automática com borda de 1 px + dwell anti-overshoot, desvio de janelas maximizadas (Modo Foco) e ocultação confiável em tela cheia.
- **Host Unificado de Popups (`DockTopBarPopupHost`)**: todos os popups da barra superior compartilham uma única janela LayerShell leve e animada:
  - **Monitor de Hardware Nativo em C++**: temperaturas e uso de CPU/GPU/RAM/Rede na barra (com larguras fixas e algarismos tabulares sem trepidação), gráficos sparkline em tempo real, NVMe/Hotspot e lista retrátil de Top 3 processos por memória privada.
  - **Centro de Controle**: Wi-Fi/VPN (`nmcli`) e Bluetooth (`BlueZ`) expansíveis, brilho de tela, volume e seletores de saída de áudio, Modo Não Perturbe, Luz Noturna, Manter Tela Acesa e Perfis de Energia.
  - **Calendário, Clima & Timer Pomodoro**: previsão Open-Meteo (com suporte a cidade manual via geocodificação) e timer de foco integrado com contagem ao vivo na barra.
  - **Mídia (MPRIS2)**: capa com brilho ambiente estilo Apple Music, equalizador animado na barra quando em reprodução e ajuste de volume pela roda do mouse.
  - **Central de Notificações & Toasts**: histórico de notificações nativas, detecção automática de códigos **2FA/OTP** com botão de cópia em 1 clique e horários relativos.
  - **Busca Spotlight**: pesquisa rápida de aplicativos e ações do sistema.
  - **Menu Global nativo** (`org.kde.kappmenuview`), bandeja SNI com ícones pixmap, indicador de áreas de trabalho e diálogo de sessão nativo do KDE (`org.kde.LogoutPrompt` / `org.kde.Shutdown`).
- **Liquid Glass OSD**: indicadores flutuantes translúcidos para Volume, Brilho e Caps Lock (carregados sob demanda).

### Dock, Liquid Glass, Launchpad & Janelas Minimizadas
- **Vidro Líquido (Liquid Glass) e Temas**: lente de refração real do wallpaper, 13 presets de tema, cor de destaque dinâmica, sincronização automática com o tema claro/escuro do sistema e janela de Preferências redesenhada com barra lateral, busca, pré-visualização ao vivo e backup/restauração completa em 1 clique.
- **Janelas Minimizadas estilo macOS**: miniaturas reais via `KPipeWire` (`PipeWireSourceStream`) sob demanda com badge do aplicativo, abertura e fechamento sedosos do espaço na barra em 1:1 com o blur KWin sem redimensionamento da superfície Wayland (via `setPointerInputRect`) e sem saltos sob a onda do cursor.
- **Motor de Onda & Ícones**: ícones mipmapped na GPU sem jitter subpixel, ancoragem do cursor estilo macOS, divisórias participantes da onda, reordenação por arrasto com abertura de espaço em tempo real e badges (notificações automáticas via `org.freedesktop.Notifications` + SNI, lixeira e contagem de janelas) ancorados ao ícone escalado.
- **Launchpad (Menu de Aplicativos)**: atualização automática ao instalar apps, seção *Mais Usados*, selo de apps fixados e rolagem inercial VSync estilo trackpad/touch do macOS.
- **Pilhas de Pastas (Folder Stacks)**: modo Grade (3 colunas), miniaturas assíncronas de imagem e ações rápidas ao passar o mouse (copiar caminho, abrir pasta, mover para lixeira).
- **Multi-monitor & Desktop Virtual**: recuperação de hotplug LayerShell, filtro por área de trabalho virtual e autodetecção do logo da distro.

### Desempenho, Memória & Arquitetura
- **~47% menos RAM privada**: loop de renderização unificado (`QSG_RENDER_LOOP=basic`), limitação de arenas glibc (`M_ARENA_MAX=2`), carregamento preguiçoso (*lazy-load*) de todos os popups e janelas auxiliares, eliminação de polling D-Bus bloqueante e compilação C++20 com LTO.
- **Organização & Qualidade**: reorganização limpa em `src/` e `qml/`, remoção do fallback legado `kdotool`, traduções 100% completas (`en_US`, `pt_BR`, `pt_PT`) e suíte de testes unitários C++/QML passando integralmente.

## [1.6.4] — 2026-08-27

### Corrigido / Suporte Nativo ao Hyprland
- **Suporte Nativo a Detecção de Janelas no Hyprland (`DockHyprlandHelper`)**:
  - Implementado backend nativo para consulta de janelas e foco via IPC do Hyprland (`hyprctl clients -j` e `hyprctl activewindow -j`).
  - Corrigido bug em que `m_kdotoolAvailable` era ativado no Hyprland apenas pela presença do binário `kdotool` no sistema, impedindo a detecção de janelas do Dolphin e causando animação infinita de pulo na doca.
  - Suporte completo a ativação (`focuswindow`), fechamento (`closewindow`) e alternância de janelas (`cycleAppWindows`) sob o Hyprland.
- **Desfoque (Blur) Nativo no Menu de Aplicativos e Doca no Hyprland**:
  - Definição do escopo LayerShell explícito `agildodock` para a janela principal e `agildodock-appmenu` para o menu de aplicativos.
  - Injeção automática das regras de camada `blur` e `ignore_alpha` para os três escopos LayerShell da doca (`agildodock`, `agildodock-appmenu` e `agildodock-contextmenu`) via `hyprctl keyword layerrule`. A gramática correta é detetada uma vez por sondagem, para continuar a funcionar em versões do Hyprland anteriores às séries 0.5x, onde as regras se escreviam `blur,<escopo>` e `ignorezero,<escopo>`. Ao contrário do KWin, o Hyprland não desfoca superfícies Layer Shell por omissão e exige uma regra explícita por escopo. Aplicado em tempo de execução: não escreve no `~/.config/hypr/hyprland.conf` e não requer `hyprctl reload`.
- **Atalhos Globais Funcionais no Hyprland (`--open-settings` / `--toggle-dock`)**:
  - O `KGlobalAccel` falha com `ServiceUnknown` fora do Plasma, deixando `Meta+D` (Preferências) e `Ctrl+Alt+D` (Mostrar/Ocultar) sem resposta. Sob Hyprland os atalhos passam a ser registados com `hyprctl keyword bind` apontando para o próprio executável da doca (`SUPER, D` e `CTRL ALT, D`).
  - Novos argumentos de linha de comandos `--open-settings` e `--toggle-dock`, encaminhados para a instância já em execução por um canal de instância única (`QLocalServer`), sem abrir uma segunda doca.
  - Alterar um atalho nas Preferências remove o bind antigo (`hyprctl keyword unbind`) antes de registar o novo, evitando acumulação de binds no compositor.
  - Um listener no socket de eventos do Hyprland reaplica as `layerrule` e os binds no evento `configreloaded`, já que `hyprctl keyword` não persiste através de um `hyprctl reload`.
- **Alternância de Janelas ao Reclicar (substituto do Exposé do KWin)**:
  - O efeito Window View do KWin (DBus `/org/kde/KWin/Effect/WindowView1`) não existe no Hyprland, o que fazia a opção «mostrar janelas ao reclicar» (`windowOverviewOnRefocus`) ser ignorada em silêncio — reclicar minimizava. Agora, com a app em foco e duas ou mais janelas, reclicar no ícone passa para a janela seguinte da mesma app. Com uma só janela, mantém-se o minimizar.
- **Fim do Congelamento no Arranque e da Escrita no `kwinrc` sob Hyprland**:
  - `KWinDBusHelper::initialize()` era alcançado numa sessão sem KWin nenhum e, ao falhar o DBus, instalava um KPackage com duas chamadas `kpackagetool6` bloqueantes (3 s cada) na thread da GUI e gravava `Plugins/org.agildosoft.agildodock.kwinhelperEnabled=true` no `~/.config/kwinrc`. Origem do congelamento de vários segundos após o login e dos erros `Failed to initialize KWin DBus Helper` e `KPackageStructure` no journal. Agora a inicialização é abortada na raiz sob Hyprland.
  - `PlasmaWaylandManager` deixa de fazer o `wl_display_roundtrip` síncrono no arranque à procura de `org_kde_plasma_window_management`, protocolo que o Hyprland não implementa, e o aviso `plasma-window-management interface indisponivel no Wayland!` deixa de ser emitido.

### Corrigido / Comportamento da doca no Hyprland

- **Regras de camada rejeitadas em silêncio no Hyprland 0.56**: a sintaxe `blur,<escopo>` / `ignorezero,<escopo>` deixou de ser aceite nas séries 0.5x, que respondem `invalid field blur: missing a value`. O `hyprctl` devolve o erro mas ninguém o lê, por isso a falha passava despercebida. O efeito prático era a perda do `ignorezero`, que impede o desfoque de atravessar as zonas totalmente transparentes da superfície: ao recolher com o auto-ocultar, ficava uma faixa desfocada visível no fundo do ecrã.
- **Zona exclusiva reclamada com o auto-ocultar ligado**: revelar a doca reservava ~63 px e obrigava o compositor a reorganizar todas as janelas ladrilhadas — a janela saltava para cima só por aproximar o rato da borda, e essa reorganização corria a meio da animação de subida. Com o auto-ocultar ligado a doca passa a sobrepor-se às janelas, como no macOS; o espaço só é reservado quando a doca está permanentemente visível.
- **Perfil de animação ignorado no deslize**: o `Behavior` fixava `Easing.OutBack` com ultrapassagem, pelo que escolher «suave» nas Preferências dava exactamente o mesmo movimento elástico de quem escolhia «elástico».
- **Movimento aos solavancos ao revelar**: a altura da superfície LayerShell era animada, o que a redimensionava a cada fotograma — um buffer novo em 4K e um *round-trip* de `configure` com o compositor, 17 vezes em 280 ms. A altura passa a mudar de uma vez; só o conteúdo é animado, e a superfície apenas encolhe depois de a doca ter saído.
- **Entrada e saída partilhavam a mesma curva**: o que entra deve desacelerar, o que sai deve acelerar. Com `easeOutQuint` nos dois sentidos, a saída percorria 67 % da distância nos primeiros 56 ms e lia-se como um corte em vez de um movimento.
- **Duas docas em simultâneo**: a verificação de instância única só corria quando havia argumento (`--toggle-dock` / `--open-settings`). O arranque sem argumentos não verificava nada e subia uma segunda doca por cima da primeira. Além disso, o `listen()` removia incondicionalmente o socket existente — incluindo o de uma instância viva —, pelo que a segunda doca roubava o canal à primeira.

## [1.6.3] — 2026-08-24

### Corrigido / Downloads no Zen Browser e Gecko
- **Suporte Total a Downloads no Zen Browser / Firefox / Gecko**:
  - Adicionado monitoramento via `QFileSystemWatcher` para arquivos `downloads.json` de todos os perfis do Zen Browser (`~/.config/zen/*`), Firefox, LibreWolf e Waterfox.
  - Correção na detecção de arquivos parciais com hash aleatório no nome (`arquivo.<hash>.ext.part`), comum no Zen e Firefox modernos.
  - Varredura de arquivos `.part` em conjunto com `.crdownload` na pasta `~/Downloads`.
  - Fallback automático para a pasta de Downloads (`dolphin ~/Downloads`) na doca mesmo quando o comando do navegador não estiver pré-indexado.
  - Aliases para `zen`, `zen-browser` e `zen-bin` adicionados ao índice de executáveis.

## [1.6.2] — 2026-08-23

### Otimizações de Desempenho, Thread-Safety e I/O
- **Eliminação de Data Race e Ciclo Infinito de Renderização**:
  - Proteção com `QMutex` no cache de contagem de janelas (`s_windowCountCache`) em `taskbackend.cpp`.
  - Emissão condicional de `windowsUpdated` apenas quando a contagem real muda, quebrando ciclos infinitos de re-render do QML.
- **Leitura Direta de Downloads Chromium com Zero Cópia de Disco**:
  - Consulta do banco SQLite de downloads do Chrome/Chromium via conexão read-only direta com URI `immutable=1&mode=ro` em `dock_browser_downloads.cpp`, eliminando cópias recorrentes de 50-500 MB por ciclo de poll e preservando a vida útil do SSD.
- **Esvaziamento de Lixeira Assíncrono (`emptyTrash`)**:
  - Exclusão de arquivos da lixeira movida para thread secundária em segundo plano (`QtConcurrent::run`), eliminando congelamentos na interface e unificando fallback entre `kioclient6`, `gio` e `trash-empty`.
- **Otimização do Scanner de Processos `/proc`**:
  - Leitura de `/proc/[pid]/cmdline` reimplementada com POSIX `open()` e buffer de stack estático (`char[1024]`), cortando 900+ alocações de heap por ciclo de varredura.
  - Substituição da duplicação de vetores `knownApps.values()` por iteradores diretos `constBegin()`/`constEnd()`.
- **Otimizações no Grafo de Cena QML**:
  - Unificação de blocos `Connections` redundantes em `DockIconDelegate.qml`.
  - Dimensionamento estático do efeito `ripple` e ocultação de elementos invisíveis no grafo de cena.
  - Otimização do sincronismo de blur na animação de ocultação/revelação (`DockContainer.qml` e `DockBlurBackground.qml`).
- **Conectividade Total de Constantes e Atualização de Metadados**:
  - Todas as constantes de `DockConstants.qml` agora estão devidamente conectadas aos componentes.
  - Alinhamento de versão 1.6.2 em `CMakeLists.txt`, `PKGBUILD`, `metainfo.xml`, `README.md` e `README_PT.md`.

### Adicionado / Suíte de Testes Automatizados QML
- **Suíte de Testes Unitários QML (`QtQuickTest`)**:
  - Implementada suíte de testes unitários automatizados para a camada QML via `QtQuickTest` (`Qt6::QuickTest`), integrada nativamente ao `CTest`:
    - `tst_DockModelsStore.qml`: Validação do cálculo de `totalItemsCount`, povoamento de aplicativos (`populatePinnedAppsFromJson`), remoção (*unpinApp*) e checagem de fixação (`isCommandPinned`).
    - `tst_DockAppRules.qml`: Validação de normalização de executáveis (`normalizeAppCommandKey`) e regras customizadas de cliques por aplicativo (`customCommandsFor`).
    - `tst_DockTheme.qml`: Validação das paletas de cores de temas (Escuro, Claro, Noite Azul, Ametista) e perfis de duração de animações.
  - Testes executados em modo headless (`QT_QPA_PLATFORM=offscreen`) com 100% de cobertura nos módulos de dados e temas.
- **Conectividade Total de Constantes (`DockConstants.qml`)**:
  - Conexão de todas as constantes numéricas e z-index layers restantes ao singleton `DockConstants` (`zContextMenuOverlay`, `zTooltipLayer`, `zMinimizeSuckOverlay`, `zDropAreaLayer`, intervalos de timers de startup e agendamento de tema, e parâmetros visuais do overlay).

## [1.6.0] — 2026-08-06

### Refatoração de Arquitetura & Decomposição Completa do QML
- **Decomposição Modular Completa do `main.qml`**:
  - Monólito `main.qml` reduzido de 2.416 linhas para **1.128 linhas** (redução de mais de 53% da complexidade) através da extração de 6 componentes especialistas:
    - `DockTheme.qml`: Isolamento de paletas de cores, opacidades de fundo e durações de animação em componente especialista.
    - `DockAppRules.qml`: Regras de ação por aplicativo (comportamento de clique) e suporte a comandos customizados.
    - `DockOverlayLayer.qml`: Camada visual independente para tooltips informativos e animação de sucção de minimização.
    - `DockModelsStore.qml`: Gerenciamento unificado dos 4 `ListModel`s (launcher, app, dinâmico e sistema), persistência atômica de JSON e propriedade única `totalItemsCount`.
    - `DockPhysicsState.qml`: Cálculo do motor de onda magnética, inércia do cursor (macOS, Suave, Amanteigada), expansão dinâmica e temporizadores de auto-hide.
    - `DockContainer.qml`: Núcleo visual contendo a estrutura da barra (`dockBg`), linhas/colunas principais e 9 Repeaters de ícones.

## [1.5.0] — 2026-08-04

### Refatoração de Arquitetura & Eliminação de Dívida Técnica
- **Centralização de Constantes QML (`DockConstants.qml`)**:
  - Eliminação de mais de 70 números mágicos espalhados pelo QML em um singleton com constantes nomeadas para durações de animação, intervalos de timer, coeficientes de atenuação de onda, geometria e z-index layers.
- **Decomposição Modular do C++ (`TaskBackend`)**:
  - Divisão do `taskbackend.cpp` (2.559 linhas) com a extração de 3 helpers C++ dedicados mantendo a interface QML 100% retrocompatível:
    - `DockConfigManager` (`dock_config_manager.h/.cpp`): Persistência, I/O de arquivos JSON e snapshots de configuração.
    - `DockAppLauncher` (`dock_app_launcher.h/.cpp`): Lançamento, fechamento e alternância (*cycling*) de janelas.
    - `DockProcessScanner` (`dock_process_scanner.h/.cpp`): Leitura e parsing estático do `/proc`.
- **Sincronização da Documentação**:
  - `README.md` atualizado com novos comandos de build e inclusão de `test_taskbackend` na seção de testes unitários.

## [1.4.3] — 2026-08-04

### Corrigido / Melhorado
- **Eliminação Crítica de Data Races (Thread Safety)**:
  - Proteção atômica com `QMutex` na cache global `s_dolphinCache` em `taskbackend.cpp`, eliminando data races entre a thread principal de interface e workers em segundo plano.
  - Unificação de mutexes e caches locais desconectados em `dock_browser_downloads.cpp`, garantindo sincronização real entre consulta e gravação do histórico de falhas do Chromium.
  - Inicialização estritamente thread-safe (`std::call_once`) no `KWinDBusHelper`, evitando condições de corrida em consultas simultâneas.
  - Enfileiramento thread-safe (`QMetaObject::invokeMethod` com `Qt::QueuedConnection`) e proteção com `QPointer` no `DockUnityLauncherService` para emissão de sinais a partir de worker threads sem risco de use-after-free.
- **Consulta Assíncrona de Janela Ativa no KWin**:
  - Refatoração do `pollActiveForegroundHints` no `taskbackend.cpp`: a chamada DBus `getActiveWindowInfo()` (que podia bloquear a thread de interface por até 1000ms) agora executa fora da GUI thread via `QtConcurrent::run`, prevenindo engasgos e mantendo a rolagem da doca fluida.

## [1.4.2] — 2026-08-03

### Adicionado / Melhorado
- **Melhorias de Arquitetura e Compilação Rigorosa**:
  - Adicionadas flags estritas C++ (`-Wall -Wextra`) e opção de sanitizers (`-DENABLE_SANITIZERS=ON`) no CMake.
  - Criação da biblioteca estática `agildodock_core` e isolamento dos builds em `build/` (Release nativo) e `build-asan/` (Debug com ASan).
- **Testes Unitários Automatizados**:
  - Suite de testes unitários C++ (`test_taskbackend`, `dock_browser_utils`, `agildodock_version`) com 100% de cobertura nos métodos core e execução headless em CTest.
- **Correção da Ancoragem LayerShellQt em Bordas**:
  - Mapeamento dinâmico correto para ancoragem do LayerShellQt em todas as 4 posições de tela (`Bottom`, `Top`, `Left`, `Right`) com invalidação automática da região de blur do KWin.
- **Otimização de Desempenho e Coalescimento no Hover**:
  - Coalescimento de eventos de movimento no `HoverHandler` via `Qt.callLater`, limitando a avaliação da física a no máximo 1 vez por frame em mouses de alto polling rate (1000Hz+).

## [1.4.1] — 2026-08-03

### Corrigido / Melhorado
- **Fixação de Aplicativos via Drag & Drop**:
  - Resolução robusta de URLs `applications:` e esquema `file://` do Kickoff/Wayland no C++ (`taskbackend.cpp`).
  - Correção de exceção de tipo (`TypeError`) ao tratar objetos `DropEvent` em QML, garantindo conversão explícita de `String` e retenção de atalhos arrastados na doca (`saveApps()`).
- **Animações de Reordenação e Adição de Ícones**:
  - Transições suaves de movimento (`move`) e surgimento (`add`) de ícones ao reordenar ou fixar atalhos na doca.
- **Encolhimento das Pontas Estilo macOS**:
  - Ajuste na curva `edgeContractFactor` para encolhimento acentuado de até 15% nas extremidades da barra ao aproximar o ponteiro dos ícones da ponta.

## [1.4.0] — 2026-07-25

### Adicionado / Melhorado
- **Física da Onda 100% macOS (`Dock.app`)**:
  - Resposta instantânea 1:1 de hardware ($0\text{ms}$ de atraso) e curva **Cosseno Quadrado ($\cos^2$)** idêntica ao macOS original.
  - Resolução subpixel contínua (`float`) eliminando qualquer imperfeição ou micro-degrau em telas de 60Hz, 120Hz e 144Hz.
- **Fundo Estável de Vidro no Hover**:
  - A barra de vidro da doca expande suavemente apenas na aproximação do rato (`waveAmplitude`: $0 \to 1$) e permanece **100% estática, firme e imóvel** durante a navegação entre ícones, eliminando qualquer oscilação ou tremor nas pontas.
- **Nativização do Menu de Aplicativos (`DockAppMenuWindow.qml`)**:
  - Suporte a desfoque KWin nativo em hardware (`enableWindowBlur`), layout responsivo compacto em PT-BR, barra de busca instantânea e atalhos de categoria.
- **Pulo Elástico de Ícones (*Bounce*)**:
  - Pulo discreto de 20px com subida elástica macia (`Easing.OutBack`) e queda senoidal (`Easing.InSine`).
- **Suporte Multidirecional Completo**:
  - Suporte perfeito a todas as 4 posições da doca (*Inferior*, *Superior*, *Esquerda*, *Direita*).

## [1.3.16] — 2026-07-23

### Adicionado / Melhorado
- **Docklet de Lixeira Inteligente**: Monitorização em tempo real via `QFileSystemWatcher` (`setupTrashWatcher`, `updateTrashStatus`), ícone dinâmico (`user-trash`/`user-trash-full`), badge com contagem de itens, ação de esvaziar no menu de contexto (`emptyTrash`) e suporte a *Drag & Drop* de ficheiros (`moveToTrash`).
- **Janela de Configurações Estilo Latte Dock**: Layout de 3 abas (*Comportamento*, *Aparência*, *Efeitos & Ajustes*) 100% traduzido para PT-BR, com chaveador *Avançado* dinâmico e retenção de todas as opções de personalização.
- **Menu de Contexto Flutuante Estilo Vidro/Latte**: Redesign visual com acentos dinâmicos do tema, cabeçalho de aplicação, suporte a submenus nativos de ficheiros recentes e comandos customizados.
- **Seletores de Ficheiros Nativos**: Integração de `FileDialog`s no nível raiz do `main.qml` para a adição estável de aplicativos e atalhos do sistema.
- **Componente ActionBtn Customizado**: Substituição de botões padrão do QtQuick por botões com estilo de vidro, eliminando avisos do tema Breeze no Plasma 6.

## [1.3.15] — 2026-07-22

### Alterado
- Auditoria e validação final da correção de data race em `knownApps` e alinhamento da documentação.

## [1.3.14] — 2026-07-22

### Corrigido
- **Data race** em `knownApps` (`taskbackend.cpp`): resolvido clonando o hash para o escopo local antes de passar por valor para `QtConcurrent::run` (em `launchApp`, `closeApp` e outros).
- **Data race** em `chromiumHistoryFailUntil` (`dock_browser_downloads.cpp`): hash estático protegido com `QMutex`.
- **Use-after-free** nos timers de kill do `kdotool` (`taskbackend.cpp`): ponteiros brutos substituídos por `QPointer<QProcess>`.
- Eliminado aviso do CMake sobre módulo privado do Qt (`QT_NO_PRIVATE_MODULE_WARNING`).

### Removido
- Código morto: `updateActiveWindowCoversWorkAreaHint()`, o wrapper redundante `TaskBackend::execBasenameFromCommand()` (a função original continua ativa), `combinedWmLower()`, `stackingWindowBelongsToCommand()`, `activeDownloadProgress()`.
- Propriedades QML obsoletas: `dockAppearanceModel`, rectângulo desativado no blur, `ajustarAlturaAoConteudo()`.
- Ficheiros desnecessários da raiz do projeto (`test9*`, `fix_*.py`, `.SRCINFO`).

### Alterado
- `.gitignore` atualizado para cobrir ficheiros de teste e scripts antigos.
- Documentação atualizada para v1.3.14 (`CHANGELOG`, `README`, `README_PT`).

## [1.3.13] — 2026-07-21

### Alterado
- Bump de versão para resolver conflitos de tag no Git/AUR.

## [1.3.12] — 2026-07-21

### Alterado
- Refactors Sonnet 5: melhorias de performance com `QtConcurrent` e limpeza de gestão de janelas.

## [1.3.11] — 2026-07-20

### Adicionado
- Animação de minimizar nativa no Wayland via `org_kde_plasma_window_management`.
- `KWinDBusHelper`: fallback D-Bus para gestão de janelas quando `kdotool` não está disponível.
- `X-KDE-Wayland-Interfaces=org_kde_plasma_window_management` no ficheiro `.desktop` para autorização KDE Plasma 6.

### Corrigido
- Headers e dependências faltantes do `kwin_dbus_helper`.

## [1.3.7–1.3.10] — 2026-07-18 a 2026-07-20

### Adicionado
- Melhorias incrementais na integração Wayland e estabilidade geral.

## [1.3.6] — 2026-07-18

### Corrigido
- Removida a borda duplicada do modo Vidro (3D) no fundo da dock.
- Corrigida a espessura anormal da borda superior ao desativar a `dockTopLine`, garantindo 1px exato em todos os estilos.


## [1.3.5] — 2026-05-30

### Adicionado
- `DockBlurBackground.qml` — blur e fundo extraídos de `main.qml`.
- `commandMatchesWmClass` em `dock_browser_utils` + teste unitário.
- Auto-ocultar: faixa de revelação nas quatro bordas da dock.
- Definições: tema claro/escuro conforme preset da dock; margem dinâmica por borda.

### Corrigido
- Watcher de download: prioriza browser com progresso activo, depois janela activa.
- Deteção de navegadores unificada (`DockBrowserUtils`) em kdotool e `/proc`.
- Default `borderGlow` alinhado (0.24); borda respeita o slider.
- Descrição acessível correcta para dock vertical/superior.

### Alterado
- README actualizado (v1.3.5, funcionalidades, atalhos Meta+D).
- Atalhos KGlobalAccel traduzíveis; `nameFilters` deduplicados no menu de contexto.

## [1.3.4] — 2026-05-30

### Adicionado
- Utilitário `dock_browser_utils` com deteção unificada de navegadores (Chromium, Brave, Opera, Vivaldi, Gecko).
- `DockBrowserDownloadWatcher` (renomeado) cobre Chromium, Firefox, Zen, `.crdownload` e pastas XDG.
- Progresso estilo macOS na pasta Transferências com ícone do arquivo em download.
- Indicador de stack por app (pontos estilo macOS) e flash da pasta ao concluir download.
- Botões de preset para widgets nas definições; perfis rápidos já existentes mantidos.
- Testes unitários para `dock_browser_utils`; `LICENSE` e `CHANGELOG` na raiz.
- Instalação opcional do plasmoid de pré-visualização.

### Corrigido
- Unity DBus: não regista `com.canonical.Unity` se outra dock (Latte) já o possui.
- Padrão e Vidro usam blur KWin; Padrão adiciona fill opaco por cima.
- Progresso `.crdownload` deixa de usar valor fixo 0.08 até o SQL responder.
- Steam removido da blacklist de `.desktop` — jogos podem aparecer na área dinâmica.
- Logs de falha do `kdotool` em pesquisas de janela.
- Cópia do History SQLite com backoff quando o ficheiro está bloqueado.

### Alterado
- `CMakeLists.txt` alinhado com versão 1.3.4; dependência `kglobalaccel` no PKGBUILD AUR.

## [1.3.3] — anterior

- Progresso de download com suporte Chromium History, debounce SQL e modos de exibição.
