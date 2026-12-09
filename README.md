# AgildoDock

Doca de aplicações para **Plasma (KDE) em Wayland** e **Hyprland**, com Layer Shell, blur KWin, efeito de onda e gestão nativa de janelas via protocolo **`org_kde_plasma_window_management`** (Plasma/Wayland), **IPC nativo** (Hyprland) ou **KX11Extras/KWindowInfo** em sessões **X11**.

Versão actual: **2.2.6** (ver `CHANGELOG.md`). Languages: **English (`en_US`)**, **Português (`pt_BR`, `pt_PT`)** — detected automatically from system locale (or override via `AGILDO_DOCK_LOCALE=en_US`).

## Requisitos

- Qt 6 (Quick, Sql, WaylandClient, ShaderTools, LinguistTools), KF6 (KConfig, KGuiAddons, KWindowSystem, Kirigami, KGlobalAccel), KPipeWire, LayerShellQt, libpulse (`libpulse-mainloop-glib`), Wayland  
- Protocolos Wayland `plasma-window-management`, `org-kde-plasma-virtual-desktop` e `zkde-screencast-unstable-v1` (nativos no KDE Plasma 6) ou Hyprland  
- Testado em **Plasma 6 + Wayland** (CachyOS / Arch Linux); outros compositores podem diferir em blur, região de input e layer-shell  

## Funcionalidades principais

- **6 Estilos de Layout em 1 clique** (*macOS Tahoe*, *Windows 11* com bandeja colapsável/relógio integrados, *macOS Clássico 3D*, *Ubuntu Lateral*, *Compacta* e *Ilha Flutuante*)  
- **Barra Superior Liquid Glass integrada** (Clássica ou Flutuante) com Monitor de Hardware nativo (CPU/GPU/RAM/Rede + sparklines + Top Processos), Centro de Controle (Wi-Fi/VPN, Bluetooth, Áudio, Brilho, Luz Noturna, Perfis de Energia), Calendário com Clima e Timer Pomodoro, Mídia MPRIS2, Central de Notificações com cópia de **2FA/OTP**, Busca Spotlight, Menu Global e OSD translúcido  
- Dock em **quatro bordas** (inferior, superior, esquerda, direita) e **multi-monitor** com recuperação automática de hotplug via Layer Shell  
- Estilos **Padrão** (fill opaco + blur), **Vidro Líquido** (lente de refração do wallpaper + destaque dinâmico + 16 presets de tema em grade 4×4 + blur KWin) e **Prateleira 3D** (trapézio cristalino em perspectiva com blur KWin)  
- Sincronização automática com o **tema Claro/Escuro do sistema** (`QStyleHints::colorScheme`), tema agendado dia/noite e backup/restauração completa em 1 clique  
- Onda magnética fluida na GPU, reordenação com abertura de espaço em tempo real, auto-ocultar, desviar janelas maximizadas e Launchpad com rolagem inercial estilo touch do macOS  
- **Janelas minimizadas estilo macOS** (miniaturas reais via PipeWire sob demanda com abertura/fechamento suaves), previews opcionais ao passar o mouse e **filtro opcional por área de trabalho virtual**  
- **Pilhas de pastas (Folder Stacks)** em lista ou grade com miniaturas assíncronas e ações rápidas, mais progresso de download estilo macOS  
- Badges automáticos de notificações (`org.freedesktop.Notifications` + SNI), Unity DBus, perfis/presets, regras JSON, widgets leves e unidade systemd de usuário (`agildodock.service`)  
- i18n: **en_US**, **pt_PT**, **pt_BR**  

## Comportamento de processos

No Plasma/Wayland a lista de janelas, foco, minimizar, fechar e geometria são orientados a eventos via protocolo nativo **`org_kde_plasma_window_management`** (zero processos externos no gerenciamento de janelas). Áudio (`libpulse` + GLib mainloop), Wi-Fi/VPN (NetworkManager D-Bus), bateria (UPower D-Bus), indicador de Caps Lock (`KModifierKeyInfo`) e lançamento `.desktop` (XDG Activation Token + D-Bus Activation) também operam de forma nativa em memória. Em fallback/complemento, o estado «em execução» também verifica **`/proc/*/cmdline`** numa thread de trabalho. O sinal `windowsUpdated` é coalescido após cada atualização.

## Privacidade e Clima

O widget de **Clima** na barra superior vem **desligado por padrão** na primeira execução (`false`). Ao ativá-lo nas definições:

- Sem cidade manual configurada, o AgildoDock consulta **`get.geojs.io`** uma única vez para estimar a localização aproximada por IP e grava as coordenadas em cache via `QSettings`.
- A previsão meteorológica é obtida em **`api.open-meteo.com`**.
- É possível informar uma **cidade manual** nas definições (usando o geocoding do Open-Meteo), dispensando a consulta por IP ao `get.geojs.io`.

## Atalhos

- **Meta+D** (global, KGlobalAccel): abre preferências — configurável nas definições  
- **Ctrl+Alt+D** (global): mostrar/ocultar dock  
- **Ctrl+,** ou **Preferências** (StandardKey): abre definições quando a doca tem foco  

## Linha de comandos

```bash
agildodock --version   # ou -v
```

Variáveis úteis: **`AGILDO_DOCK_LOCALE`** (ex. `pt_BR`), **`AGILDO_DOCK_DEBUG`**, **`AGILDO_DOCK_DEBUG_CATS`**.

## Instalação no sistema

Instala **`agildodock`**, `.desktop`, unidade **`agildodock.service`** (`/usr/lib/systemd/user/`), ícones hicolor, metainfo AppStream e plasmoid de preview opcional.

Para ativar automaticamente com systemd do usuário:

```bash
systemctl --user enable --now agildodock.service
```

### CMake (manual)

```bash
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr
cmake --build build
sudo cmake --install build
sudo gtk-update-icon-cache -f /usr/share/icons/hicolor 2>/dev/null || true
```

### Pacote Arch / CachyOS

```bash
cd packaging/aur
updpkgsums
makepkg -sic
```

Ver **`packaging/aur/README.txt`** para AUR.

## Testes (CTest)

```bash
cmake -S . -B build && cmake --build build && ctest --test-dir build
```

Inclui smoke `--version`, **`test_dock_browser_utils`**, **`test_taskbackend`** e **`test_qml_components`**.

## Plasmoid preview (Plasma 6)

```bash
kpackagetool6 -t Plasma/Applet -i plasmoid/agildodock-preview
kpackagetool6 -t Plasma/Applet -u plasmoid/agildodock-preview   # actualizar
kpackagetool6 -t Plasma/Applet -r org.agildosoft.agildodock.preview  # remover
```

## Traduções (i18n)

```bash
cmake --build build --target agildodock_lupdate   # actualizar .ts
cmake --build build                                # gera .qm
```

## Restaurar versão anterior (git)

Para reverter a uma release anterior:

```bash
git checkout v2.2.4    # ou qualquer tag: git tag -l
```

## Acessibilidade

Papéis **Accessible** em `dockContainer` e ícones. Tooltip com contraste reforçado. Recomenda-se **≥ 44 px** para toque; o slider mínimo mantém 30 px por compatibilidade.

## Limitações conhecidas

- **X11**: `setMask` no ponteiro não é aplicado (evita recorte visual)  
- Atalhos globais dependem do Plasma/KGlobalAccel  

## Licença

**GPL-3.0-or-later** — ver `LICENSE`.
