# AGENTS.md — Regras de engenharia da AgildoDock

Guia curto para manter arquitetura, desempenho e consistência em alterações no repositório.

## Escopo

- **O que é:** doca Liquid Glass e barra superior leve/nativa para KDE Plasma Wayland e Hyprland.
- **O que não é:** monitor completo de sistema (fica no `agildomonitor`) nem suíte de utilitários fora da doca e da barra.
- **Política de release:** a série `2.2.x` recebe apenas correções; melhorias e reorganizações vão para a `2.3.0+`, aguardando alguns dias de uso real antes de cada tag.

## Build, testes e verificação obrigatórios

- **Compilar com paralelismo seguro (máquina de 8 GB RAM):**
  ```bash
  cmake --build build -j4
  ```
- **Suíte de testes automatizados:**
  ```bash
  QT_QPA_PLATFORM=offscreen LANG=C.UTF-8 ctest --test-dir build --output-on-failure
  ```
- **Testes de integração em KWin Wayland real (`--virtual`):**
  ```bash
  ./tests/run-with-kwin.sh ./build/test_wayland_integration
  ```
- **Sincronia de versão antes de tags/releases:**
  ```bash
  python3 scripts/check_version_sync.py
  ```
- **Local único de instalação (igual ao AUR — `/usr/bin/agildodock`):**
  - Nunca criar cópia paralela em `~/.local/bin/agildodock` nem sobrescrita em `~/.config/systemd/user/agildodock.service` (o sistema deve usar sempre `/usr/bin/agildodock` e `/usr/lib/systemd/user/agildodock.service`).
  - Ao testar alterações locais, sobrescrever diretamente `/usr/bin/agildodock` (via `sudo cmake --install build` ou `sudo install -m 755 build/agildodock /usr/bin/agildodock`), reiniciar `agildodock.service` e checar logs ao vivo:
  ```bash
  systemctl --user is-active agildodock.service
  journalctl --user -u agildodock.service -n 40 --no-pager
  ```

## Disciplina arquitetural

1. **Manter `qml/main.qml` fino:** novo estado persistente vai em [`qml/dock/DockPersistenceController.qml`](qml/dock/DockPersistenceController.qml); temas e estilos de layout vão em [`qml/dock/DockTheme.qml`](qml/dock/DockTheme.qml); novos módulos visuais vão em arquivos dedicados em `qml/dock/`, `qml/topbar/` ou `qml/popups/`.
2. **Manter C++ separado por domínio:** não re-inchar `taskbackend.cpp`; colocar cada assunto no seu `.cpp` temático (`taskbackend_layershell.cpp`, `taskbackend_windows.cpp`, `dock_topbar_window_menu.cpp`, etc.).
3. **Sem polling de estado assíncrono:** usar sinais Qt/D-Bus/Wayland em vez de timers periódicos consultando estado.
4. **Streams PipeWire e bandeja SNI usam `ListModel`:** atualizar itens no lugar por chave (`uuid` ou `key`) em vez de substituir arrays JS em `Repeater`s — substituir arrays destrói delegates e recria streams PipeWire/pixmaps no compositor.
5. **Não refatorar o `MouseArea` de arrasto/onda do `DockIconDelegate.qml` sem bug comprovado:** é a parte mais sensível da doca; fazer apenas alterações cirúrgicas.
6. **Zero ciclos de binding em largura/escala:** componentes dentro da barra (como `DockTaskbarRightZone.qml`) nunca podem depender de `dock.axisFitFactor` ou `dock.effectiveBarThickness` no próprio `implicitWidth`.

## Higiene de Git e AUR

- Nunca commitar arquivos pessoais não rastreados nem tarballs baixados em `packaging/aur/*.tar.gz`.
- Nunca enviar `sha256sums=("SKIP")` ao AUR; sempre rodar `packaging/aur/prepare-for-aur.sh` após o push da tag no GitHub.
- Ao atualizar strings visíveis (`qsTr()`), rodar `cmake --build build --target agildodock_lupdate` e completar `i18n/agildodock_en_US.ts`, `pt_BR.ts` e `pt_PT.ts`.
