# AgildoDock 🎯

[![Build & Test](https://github.com/juglesbass/AgildoDockCpp_Wayland/actions/workflows/build.yml/badge.svg)](https://github.com/juglesbass/AgildoDockCpp_Wayland/actions)
[![Code Quality](https://github.com/juglesbass/AgildoDockCpp_Wayland/actions/workflows/lint.yml/badge.svg)](https://github.com/juglesbass/AgildoDockCpp_Wayland/actions)
[![License: GPL-3.0](https://img.shields.io/badge/License-GPL%203.0-blue.svg)](LICENSE)
[![Version](https://img.shields.io/badge/Version-2.2.3-green.svg)](#)

Doca Liquid Glass e Barra Superior integrada para **Plasma (KDE) em Wayland** e **Hyprland**, com Layer Shell, blur KWin, efeito de onda magnética, Monitor de Hardware nativo e integração completa com janelas.

## 📋 Características Principais

- 🧩 **6 Estilos de Layout em 1 Clique** — *macOS Tahoe*, *Windows 11* (barra inferior completa com ícones ao centro, bandeja colapsável e relógio/calendário à direita), *macOS Clássico 3D* (prateleira trapezoidal em vidro cristalino), *Ubuntu Lateral*, *Compacta* e *Ilha Flutuante*
- 🖥️ **Barra Superior Integrada** — Monitor de Hardware (CPU/GPU/RAM/Rede), Centro de Controle (Wi-Fi/VPN, Bluetooth, Áudio, Brilho, Luz Noturna), Clima & Pomodoro, Mídia MPRIS2, Notificações com cópia de 2FA/OTP, Spotlight, Menu Global e Liquid Glass OSD
- 🎨 **Quatro Bordas & Liquid Glass** — Inferior, superior, esquerda ou direita via Layer Shell, lente de refração real do wallpaper e 16 presets de tema em grade 4×4
- ✨ **Animações estilo macOS** — Onda magnética na GPU, miniaturas de janelas minimizadas (PipeWire) com abertura/fechamento sedosos, Launchpad com rolagem inercial e Folder Stacks em grade
- 🎯 **Inteligente & Leve** — Auto-ocultar, desviar janelas maximizadas, badges automáticos de notificação, progresso de downloads e ~105 MB de RAM privada
- 🌐 **i18n Completo** — Português (PT/BR), Inglês (US)
- ⚙️ **Configurável** — Presets, perfis, regras JSON, widgets personalizados e backup/restauração completa em 1 clique
- 🔐 **Temas Agendados** — Dia/noite automático ou sincronizado com o tema do sistema
- 📱 **Acessibilidade** — Papéis ARIA, contraste reforçado

## 🚀 Quick Start

### Requisitos

- **Qt 6** (Quick, Sql, Wayland, ShaderTools)
- **KF6** (KWindowSystem, Kirigami, KGlobalAccel)
- **KPipeWire** e **LayerShellQt**
- Testado em **Plasma 6 + Wayland** (gestão nativa via `org_kde_plasma_window_management`, `org_kde_plasma_virtual_desktop_management` e `zkde_screencast_unstable_v1`) e **Hyprland**

### Instalação Rápida (Arch/CachyOS)

```bash
git clone https://github.com/juglesbass/AgildoDockCpp_Wayland.git
cd AgildoDockCpp_Wayland

# Build
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr
cmake --build build
sudo cmake --install build

# Limpar cache de ícones
sudo gtk-update-icon-cache -f /usr/share/icons/hicolor 2>/dev/null || true
```

### Instalação via AUR

```bash
# Com paru
paru -S agildodock

# Ou com yay
yay -S agildodock

# Ou manual
git clone https://aur.archlinux.org/agildodock.git
cd agildodock
makepkg -sic
```

## 🛠️ Build Detalhado

### 1. Instalar Dependências

**Arch Linux / CachyOS:**
```bash
sudo pacman -S --needed \
  base-devel cmake ninja extra-cmake-modules \
  kglobalaccel kirigami kpipewire kwindowsystem layer-shell-qt \
  qt6-base qt6-declarative qt6-shadertools qt6-tools qt6-wayland \
  plasma-wayland-protocols wayland
```

**Fedora/RHEL:**
```bash
sudo dnf install gcc-c++ cmake ninja-build \
  kf6-kglobalshortcuts kf6-ki18n kf6-kwindowsystem \
  kf6-kirigami kirigami-devel layer-shell-qt-devel \
  qt6-qtbase-devel qt6-qtdeclarative-devel qt6-qtwayland-devel
```

**Debian/Ubuntu:**
```bash
sudo apt install build-essential cmake ninja-build \
  libkf6globalaccel-dev libkf6kirigami-dev libkf6windowsystem-dev \
  liblayershellqt-dev qt6-base-dev qt6-declarative-dev qt6-wayland-dev
```

### 2. Compilar

```bash
mkdir -p build && cd build
cmake -S .. -B . -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr
cmake --build . --parallel $(nproc)
```

### 3. Testar

```bash
ctest --test-dir . --output-on-failure
```

### 4. Instalar

```bash
sudo cmake --install .
```

## ⚙️ Configuração

### Atalhos Globais

| Atalho | Ação | Personalizável |
|--------|------|---|
| **Meta+D** | Abrir Preferências | ✅ Sim |
| **Ctrl+Alt+D** | Mostrar/Ocultar Dock | ✅ Sim |
| **Ctrl+,** | Abrir Configurações | Local |

### Variáveis de Ambiente

```bash
# Força idioma específico
export AGILDO_DOCK_LOCALE=pt_BR

# Ativa logs de debug
export AGILDO_DOCK_DEBUG=1

# Filtra categorias de debug
export AGILDO_DOCK_DEBUG_CATS=ui,window
```

## 📖 Documentação Avançada

### Regras de Apps (JSON)

Customize o comportamento de aplicações específicas em `~/.config/agildodock/app_rules.json`:

```json
{
  "firefox": {
    "leftClickAction": 0,
    "badgeText": "2"
  },
  "telegram": {
    "middleClickAction": 3
  }
}
```

### Presets de Temas

Disponíveis:
- **Dark Glass** — Vidro escuro com blur
- **Light Glass** — Vidro claro e minimalista
- **Neon** — Tema blue neon (monocromático)
- **Minimal** — Padrão flat sem efeitos

### Privacidade e Clima

O widget de **Clima** na barra superior vem **desligado por padrão** na primeira execução. Ao ativá-lo nas definições:

- Sem cidade manual informada, o AgildoDock consulta **`get.geojs.io`** uma única vez para estimar a localização aproximada por IP e salva as coordenadas em cache (`QSettings`).
- A previsão do tempo é consultada em **`api.open-meteo.com`**.
- Você pode informar uma **cidade manual** nas definições (via geocoding do Open-Meteo), evitando qualquer consulta por IP ao `get.geojs.io`.

### Plasmoid Preview (Plasma 6)

```bash
kpackagetool6 -t Plasma/Applet -i plasmoid/agildodock-preview
kpackagetool6 -t Plasma/Applet -u plasmoid/agildodock-preview   # Atualizar
kpackagetool6 -t Plasma/Applet -r org.agildosoft.agildodock.preview
```

## 🔄 Atualizações e Versionamento

### Versão Atual

**2.2.3** — Ver [CHANGELOG.md](CHANGELOG.md) para detalhes completos.

### Atualizar do GitHub

```bash
cd ~/.local/share/agildodock  # ou aonde clonou
git pull origin main
cmake --build build
sudo cmake --install build
```

### Restaurar Versão Anterior

```bash
git checkout v2.2.3    # ou qualquer tag: git tag -l
```

## 🐛 Troubleshooting

### A dock não aparece

```bash
# Verificar sessão Wayland ativa
echo "$WAYLAND_DISPLAY"

# Forçar modo debug
AGILDO_DOCK_DEBUG=1 agildodock
```

### Blur não funciona

- Certifique-se de usar **Wayland** (não X11)
- Verifique se KWin está com blur habilitado
- Reinicie a sessão do Plasma

### Performance baixa

1. Desabilite "Auto-Ocultar" se não usar
2. Reduza "Intensidade da Onda" nas preferências
3. Mude para tema "Minimal" (sem efeitos)

## 📦 Publicar no AUR

### Pré-requisitos

1. Conta registada em https://aur.archlinux.org
2. Chave SSH configurada ([guia](packaging/aur/README.txt))
3. Tag Git criada: `git tag v2.2.3`

### Publicar

```bash
cd packaging/aur

# 1. Atualizar PKGBUILD com nova versão
# 2. Gerar checksums
./prepare-for-aur.sh

# 3. Enviar ao AUR
./enviar-para-aur.sh
```

## 📝 Traduções

### Atualizar strings para tradução

```bash
cmake --build build --target agildodock_lupdate
# Edite os ficheiros .ts em i18n/
cmake --build build
```

### Adicionar novo idioma

1. Copie `i18n/agildodock_en_US.ts` para `i18n/agildodock_xx_YY.ts`
2. Traduza as strings
3. Adicione em `CMakeLists.txt`:
   ```cmake
   "${CMAKE_CURRENT_SOURCE_DIR}/i18n/agildodock_xx_YY.ts"
   ```
4. Rebuild

## 🤝 Contribuições

Contribuições são bem-vindas! Por favor:

1. Faça fork do repositório
2. Crie uma branch (`git checkout -b feature/minha-feature`)
3. Commit suas mudanças (`git commit -m 'Add feature'`)
4. Push para a branch (`git push origin feature/minha-feature`)
5. Abra um Pull Request

Ver [CONTRIBUTING.md](CONTRIBUTING.md) para mais detalhes.

## 📄 Licença

**GPL-3.0-or-later** — Ver [LICENSE](LICENSE)

## 👤 Autor

**Agildo Gomes da Silva** — [@juglesbass](https://github.com/juglesbass)

## 🔗 Links Úteis

- [KDE Plasma Documentation](https://docs.kde.org/stable/)
- [Qt 6 Documentation](https://doc.qt.io/qt-6/)
- [Layer Shell Protocol](https://github.com/emersion/wlr-layer-shell)
- [Arch Linux AUR](https://aur.archlinux.org/)

---

**Aproveita a dock!** Se encontrar bugs ou tiver sugestões, abre uma [issue](https://github.com/juglesbass/AgildoDockCpp_Wayland/issues) 🎉
