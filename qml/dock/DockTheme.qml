pragma Singleton
import QtQuick

// Funções puras de tema e perfil de animação para o AgildoDock.
QtObject {

    function themePalette(mode) {
        if (mode === 1) { // Claro
            return {
                dockR: 0.95, dockG: 0.95, dockB: 0.97,
                dockBorder: Qt.rgba(0.0, 0.0, 0.0, 0.18),
                dockTopLine: Qt.rgba(0.0, 0.0, 0.0, 0.10),
                divider: "#30000000",
                tipBg: "#E0F4F6FA",
                tipBorder: "#26000000",
                textPrimary: "#202020",
                textSecondary: "#4A4A4A",
                menuBg: Qt.rgba(0.95, 0.96, 0.98, 0.74),
                menuBorder: Qt.rgba(0.0, 0.0, 0.0, 0.12),
                menuHover: Qt.rgba(0.0, 0.0, 0.0, 0.08)
            }
        }
        if (mode === 2) { // Noite Azul
            return {
                dockR: 0.05, dockG: 0.09, dockB: 0.14,
                dockBorder: Qt.rgba(0.35, 0.60, 1.0, 0.28),
                dockTopLine: Qt.rgba(0.55, 0.75, 1.0, 0.25),
                divider: "#5090B8FF",
                tipBg: "#DC101824",
                tipBorder: "#4090B8FF",
                textPrimary: "#EAF2FF",
                textSecondary: "#BCD0EE",
                menuBg: Qt.rgba(0.06, 0.10, 0.17, 0.68),
                menuBorder: Qt.rgba(0.45, 0.68, 1.0, 0.22),
                menuHover: Qt.rgba(0.45, 0.68, 1.0, 0.18)
            }
        }
        if (mode === 3) { // Ametista
            return {
                dockR: 0.10, dockG: 0.06, dockB: 0.12,
                dockBorder: Qt.rgba(0.82, 0.62, 1.0, 0.26),
                dockTopLine: Qt.rgba(0.90, 0.74, 1.0, 0.20),
                divider: "#60D0A0FF",
                tipBg: "#DC181022",
                tipBorder: "#40C894FF",
                textPrimary: "#F7EAFF",
                textSecondary: "#D8C0E8",
                menuBg: Qt.rgba(0.11, 0.07, 0.15, 0.68),
                menuBorder: Qt.rgba(0.82, 0.62, 1.0, 0.22),
                menuHover: Qt.rgba(0.82, 0.62, 1.0, 0.18)
            }
        }
        // Escuro (padrão atual)
        return {
            dockR: 0.06, dockG: 0.06, dockB: 0.06,
            dockBorder: Qt.rgba(1.0, 1.0, 1.0, 0.15),
            dockTopLine: Qt.rgba(1.0, 1.0, 1.0, 0.12),
            divider: "#30FFFFFF",
            tipBg: "#DC16181F",
            tipBorder: "#30FFFFFF",
            textPrimary: "#FFFFFF",
            textSecondary: "#CCCCCC",
            menuBg: Qt.rgba(0.09, 0.10, 0.13, 0.68),
            menuBorder: Qt.rgba(1.0, 1.0, 1.0, 0.16),
            menuHover: Qt.rgba(1.0, 1.0, 1.0, 0.11)
        }
    }

    // Temas da doca, em tabela.
    //
    // Antes eram cinco ramos de um if/else no applyAppearancePreset() e cinco
    // botoes escritos a mao na janela de configuracoes -- acrescentar um tema
    // obrigava a mexer nos dois sitios e a linha de botoes ja' nao cabia. Aqui
    // um tema e' uma entrada; a interface desenha-se a partir desta lista.
    //
    // Campos: themeMode 0 Escuro 1 Claro 2 Noite Azul 3 Ametista
    //         accent    0 Ciano 1 Roxo 2 Verde 3 Laranja 4 Rosa
    //         bg3d      0 padrao 3 vidro
    //         indicator 0 ponto 1 linha 2 barra 3 sublinhado 4 pulso
    function appearancePresets() {
        return [
            { id: "Dark Glass",   nome: qsTr("Vidro Escuro"),
              themeMode: 0, accent: 0, bg3d: 3, indicator: 0, mono: false,
              opacity: 0.42, mix: 0.35, glow: 0.24, shadow: 0.34,
              a: "#14161A", b: "#1A1D22", c: "#121418" },

            { id: "Light Glass",  nome: qsTr("Vidro Claro"),
              themeMode: 1, accent: 2, bg3d: 3, indicator: 1, mono: false,
              opacity: 0.36, mix: 0.30, glow: 0.28, shadow: 0.18,
              a: "#EEF1F6", b: "#E4E9F0", c: "#F8FAFC" },

            { id: "Frost",        nome: qsTr("Gelo"),
              themeMode: 1, accent: 0, bg3d: 3, indicator: 0, mono: false,
              opacity: 0.28, mix: 0.22, glow: 0.36, shadow: 0.16,
              a: "#E6F1FC", b: "#D8E8F8", c: "#F2F8FF",
              pairedTopBarTheme: "frost_light" },

            // Os canais alfa no hex sao propositais: e' o unico preset em que o
            // proprio gradiente e' translucido, e nao so' a opacidade global.
            // Opacidade baixa e brilho de borda alto: no Tahoe o material quase
            // nao tem cor propria -- o que se ve' e' o fundo atenuado e a luz a
            // acumular-se na aresta. Um vidro mais opaco le'-se como plastico.
            { id: "Liquid Glass", nome: qsTr("Vidro Líquido"),
              themeMode: 0, accent: 0, bg3d: 3, indicator: 0, mono: false,
              opacity: 0.14, mix: 0.10, glow: 0.42, shadow: 0.30,
              a: "#24FFFFFF", b: "#0AFFFFFF", c: "#18000000",
              glassLensEnabled: true, pairedTopBarTheme: "tahoe_crystal" },

            { id: "Neon",         nome: qsTr("Neon"),
              themeMode: 2, accent: 0, bg3d: 3, indicator: 0, mono: false,
              opacity: 0.40, mix: 0.38, glow: 0.30, shadow: 0.45,
              a: "#0A1424", b: "#101C32", c: "#081018",
              pairedTopBarTheme: "cyber_neon" },

            { id: "Minimal",      nome: qsTr("Minimalista"),
              themeMode: 0, accent: 1, bg3d: 0, indicator: 3, mono: false,
              opacity: 0.46, mix: 0.35, glow: 0.12, shadow: 0.20,
              a: "#171717", b: "#171717", c: "#171717" },

            // ---- Paletas conhecidas -------------------------------------
            { id: "Catppuccin",   nome: qsTr("Catppuccin"),
              themeMode: 0, accent: 1, bg3d: 3, indicator: 0, mono: false,
              opacity: 0.46, mix: 0.40, glow: 0.22, shadow: 0.32,
              a: "#1E1E2E", b: "#181825", c: "#11111B",
              pairedTopBarTheme: "catppuccin_mocha" },

            { id: "Nord",         nome: qsTr("Nord"),
              themeMode: 0, accent: 0, bg3d: 3, indicator: 1, mono: false,
              opacity: 0.44, mix: 0.36, glow: 0.20, shadow: 0.30,
              a: "#2E3440", b: "#3B4252", c: "#242933" },

            { id: "Gruvbox",      nome: qsTr("Gruvbox"),
              themeMode: 0, accent: 3, bg3d: 3, indicator: 2, mono: false,
              opacity: 0.48, mix: 0.42, glow: 0.18, shadow: 0.36,
              a: "#282828", b: "#32302F", c: "#1D2021" },

            { id: "Dracula",      nome: qsTr("Drácula"),
              themeMode: 3, accent: 1, bg3d: 3, indicator: 0, mono: false,
              opacity: 0.45, mix: 0.38, glow: 0.26, shadow: 0.34,
              a: "#282A36", b: "#343746", c: "#21222C" },

            { id: "Tokyo Night",  nome: qsTr("Tokyo Night"),
              themeMode: 2, accent: 1, bg3d: 3, indicator: 0, mono: false,
              opacity: 0.46, mix: 0.34, glow: 0.28, shadow: 0.38,
              a: "#1A1B26", b: "#24283B", c: "#16161E",
              pairedTopBarTheme: "tokyo_night" },

            { id: "Solarized",    nome: qsTr("Solarizado"),
              themeMode: 0, accent: 2, bg3d: 3, indicator: 1, mono: false,
              opacity: 0.44, mix: 0.36, glow: 0.20, shadow: 0.30,
              a: "#002B36", b: "#073642", c: "#001F27" },

            { id: "Rose",         nome: qsTr("Rosé"),
              themeMode: 3, accent: 4, bg3d: 3, indicator: 0, mono: false,
              opacity: 0.42, mix: 0.35, glow: 0.30, shadow: 0.28,
              a: "#2B2028", b: "#3A2A34", c: "#221A20" },

            // Sem gradiente e sem brilho: para quem quer a doca a desaparecer
            // no fundo em vez de se afirmar.
            { id: "Graphite",     nome: qsTr("Grafite"),
              themeMode: 0, accent: 0, bg3d: 0, indicator: 3, mono: false,
              opacity: 0.55, mix: 0.50, glow: 0.10, shadow: 0.22,
              a: "#202020", b: "#242424", c: "#181818" },

            { id: "Everforest",   nome: qsTr("Everforest"),
              themeMode: 0, accent: 2, bg3d: 3, indicator: 1, mono: false,
              opacity: 0.48, mix: 0.38, glow: 0.22, shadow: 0.34,
              a: "#2D353B", b: "#343F44", c: "#232A2E" },

            { id: "Obsidian",     nome: qsTr("Obsidiana"),
              themeMode: 0, accent: 0, bg3d: 3, indicator: 0, mono: false,
              opacity: 0.72, mix: 0.18, glow: 0.16, shadow: 0.42,
              a: "#07080B", b: "#050608", c: "#020204",
              pairedTopBarTheme: "obsidian_oled" },

            // ---- Temas Premium (acabamento em vidro multicamada) --------
            { id: "Tahoe Crystal", nome: qsTr("Tahoe Cristal"),
              desc: qsTr("Vidro líquido ultra-límpido com lente refrativa e brilho azul-gelo"),
              premium: true,
              themeMode: 0, accent: 0, bg3d: 3, indicator: 0, mono: false,
              opacity: 0.18, mix: 0.18, glow: 0.32, shadow: 0.32,
              a: "#22B8E6FF", b: "#10101A2B", c: "#2408101C",
              borderTint: "#99DCFF", sheenColor: "#D8F2FF", sheenStrength: 1.05,
              innerRimAlpha: 0.11, spotlightColor: "#7DD3FC", spotlightStrength: 1.05,
              glassLensEnabled: true, ambientWash: true, pairedTopBarTheme: "tahoe_crystal" },

            { id: "VisionOS Prism", nome: qsTr("VisionOS Prisma"),
              desc: qsTr("Vidro translúcido estilo Vision Pro com reflexo prismático no cursor"),
              premium: true,
              themeMode: 0, accent: 1, bg3d: 3, indicator: 0, mono: false,
              opacity: 0.22, mix: 0.22, glow: 0.35, shadow: 0.28,
              a: "#24FFFFFF", b: "#14D6E4FF", c: "#26121628",
              borderTint: "#E8F0FF", sheenColor: "#FFFFFF", sheenStrength: 1.12,
              innerRimAlpha: 0.14, spotlightColor: "#E0E7FF", spotlightStrength: 1.12,
              prismatic: true, glassLensEnabled: true, ambientWash: false, pairedTopBarTheme: "tahoe_crystal" },

            { id: "Cyber Neon", nome: qsTr("Cyber Neon"),
              desc: qsTr("Azul meia-noite com borda luminosa ciano-neon e spotlight elétrico"),
              premium: true,
              themeMode: 2, accent: 0, bg3d: 3, indicator: 0, mono: false,
              opacity: 0.42, mix: 0.34, glow: 0.38, shadow: 0.46,
              a: "#0A1A30", b: "#081224", c: "#050A16",
              borderTint: "#00F5D4", sheenColor: "#5EFFE8", sheenStrength: 1.05,
              innerRimAlpha: 0.10, spotlightColor: "#00F5D4", spotlightStrength: 1.15,
              ambientWash: true, pairedTopBarTheme: "cyber_neon" },

            { id: "Aurora Borealis", nome: qsTr("Aurora Boreal"),
              desc: qsTr("Vidro esmeralda e índigo com aura nórdica e borda turquesa"),
              premium: true,
              themeMode: 2, accent: 2, bg3d: 3, indicator: 0, mono: false,
              opacity: 0.40, mix: 0.36, glow: 0.34, shadow: 0.38,
              a: "#0B292E", b: "#0E2034", c: "#131630",
              borderTint: "#34D399", sheenColor: "#6EE7B7", sheenStrength: 1.00,
              innerRimAlpha: 0.10, spotlightColor: "#34D399", spotlightStrength: 1.05,
              ambientWash: true, pairedTopBarTheme: "aurora_borealis" },

            { id: "Amber Gold", nome: qsTr("Âmbar & Ouro"),
              desc: qsTr("Carvão aveludado com filete dourado e brilho âmbar luxuoso"),
              premium: true,
              themeMode: 0, accent: 3, bg3d: 3, indicator: 1, mono: false,
              opacity: 0.48, mix: 0.32, glow: 0.32, shadow: 0.42,
              a: "#241911", b: "#1B130D", c: "#120C08",
              borderTint: "#F59E0B", sheenColor: "#FDE68A", sheenStrength: 1.00,
              innerRimAlpha: 0.09, spotlightColor: "#FBBF24", spotlightStrength: 1.05,
              ambientWash: true, pairedTopBarTheme: "sunset_amber" },

            { id: "Crimson Velvet", nome: qsTr("Rubi Noturno"),
              desc: qsTr("Grafite vinho acetinado com borda e spotlight carmesim"),
              premium: true,
              themeMode: 3, accent: 4, bg3d: 3, indicator: 0, mono: false,
              opacity: 0.46, mix: 0.34, glow: 0.34, shadow: 0.42,
              a: "#26101B", b: "#1B0B13", c: "#11070C",
              borderTint: "#FB7185", sheenColor: "#FDA4AF", sheenStrength: 1.00,
              innerRimAlpha: 0.09, spotlightColor: "#F43F5E", spotlightStrength: 1.08,
              ambientWash: true, pairedTopBarTheme: "crimson_velvet" },

            { id: "Brushed Titanium", nome: qsTr("Titânio Escovado"),
              desc: qsTr("Acabamento industrial metálico escuro com borda dupla platina"),
              premium: true,
              themeMode: 0, accent: 0, bg3d: 3, indicator: 1, mono: false,
              opacity: 0.56, mix: 0.28, glow: 0.26, shadow: 0.40,
              a: "#2A2E37", b: "#1E222A", c: "#15181E",
              borderTint: "#CBD5E1", sheenColor: "#F1F5F9", sheenStrength: 0.95,
              innerRimAlpha: 0.11, spotlightColor: "#E2E8F0", spotlightStrength: 0.98,
              metallic: true, ambientWash: false, pairedTopBarTheme: "obsidian_oled" },

            { id: "Obsidian OLED Pro", nome: qsTr("Obsidiana OLED Pro"),
              desc: qsTr("Preto abissal de alto contraste com anel platina e spotlight prata"),
              premium: true,
              themeMode: 0, accent: 0, bg3d: 3, indicator: 0, mono: false,
              opacity: 0.78, mix: 0.14, glow: 0.22, shadow: 0.48,
              a: "#090B10", b: "#050609", c: "#020204",
              borderTint: "#E2E8F0", sheenColor: "#FFFFFF", sheenStrength: 0.80,
              innerRimAlpha: 0.08, spotlightColor: "#F8FAFC", spotlightStrength: 0.90,
              ambientWash: false, pairedTopBarTheme: "obsidian_oled" },

            { id: "Hyprland", nome: qsTr("Hyprland"),
              desc: qsTr("Doca acoplada à borda com curvas côncavas suaves e acabamento grafite fosco"),
              premium: true,
              themeMode: 0, accent: 0, bg3d: 5, indicator: 0, mono: false,
              opacity: 0.88, mix: 0.18, glow: 0.14, shadow: 0.30,
              a: "#12141A", b: "#0B0C10", c: "#060709",
              borderTint: "#64748B", sheenColor: "#E2E8F0", sheenStrength: 0.60,
              innerRimAlpha: 0.0, spotlightColor: "#CBD5E1", spotlightStrength: 0.50,
              ambientWash: false, pairedTopBarTheme: "obsidian_oled" }
        ]
    }

    function premiumAppearancePresets() {
        return appearancePresets().filter((p) => p.premium === true)
    }

    function classicAppearancePresets() {
        return appearancePresets().filter((p) => p.premium !== true)
    }

    function presetMaterial(id) {
        const p = presetById(id)
        const isPremium = Boolean(p && p.premium === true)
        const isDefaultLiquid = id === "Liquid Glass"
        if (!isPremium) {
            return {
                isPremium: false,
                borderTint: "",
                sheenColor: "#FFFFFF",
                sheenStrength: isDefaultLiquid ? 1.0 : 0.0,
                innerRimAlpha: 0.0,
                spotlightColor: "#FFFFFF",
                spotlightStrength: isDefaultLiquid ? 1.0 : 0.0,
                prismatic: false,
                metallic: false,
                ambientWash: false,
                glassLensEnabled: isDefaultLiquid,
                pairedTopBarTheme: (p && p.pairedTopBarTheme) ? String(p.pairedTopBarTheme) : ""
            }
        }
        return {
            isPremium: true,
            borderTint: p.borderTint ? String(p.borderTint) : "",
            sheenColor: p.sheenColor ? String(p.sheenColor) : "#FFFFFF",
            sheenStrength: (p.sheenStrength !== undefined) ? Number(p.sheenStrength) : 1.0,
            innerRimAlpha: (p.innerRimAlpha !== undefined) ? Number(p.innerRimAlpha) : 0.10,
            spotlightColor: p.spotlightColor ? String(p.spotlightColor) : "#FFFFFF",
            spotlightStrength: (p.spotlightStrength !== undefined) ? Number(p.spotlightStrength) : 1.0,
            prismatic: Boolean(p.prismatic === true),
            metallic: Boolean(p.metallic === true),
            ambientWash: Boolean(p.ambientWash === true),
            glassLensEnabled: Boolean(p.glassLensEnabled === true),
            pairedTopBarTheme: p.pairedTopBarTheme ? String(p.pairedTopBarTheme) : ""
        }
    }

    function presetById(id) {
        const lista = appearancePresets()
        for (let i = 0; i < lista.length; i++)
            if (lista[i].id === id)
                return lista[i]
        return null
    }

    function layoutPresets() {
        return [
            {
                id: "macos-tahoe",
                nome: qsTr("macOS Tahoe"),
                desc: qsTr("Flutuante em Vidro Líquido com barra superior e onda"),
                preset: "Liquid Glass",
                edge: 0, margin: 6, thickness: 68, radius: 22,
                minIconSize: 45, zoomPercent: 50, iconSpacing: 6,
                indicator: 0, topBarEnabled: true, topBarStyle: 0,
                topBarClockPos: 0, taskbarMode: false, autoHide: true, dodgeWindows: true, topBarDodgeMaximized: true, minimizedPos: 2, showWindowPreviews: false, appMenuIconSize: 64
            },
            {
                id: "windows-11",
                nome: qsTr("Windows 11"),
                desc: qsTr("Barra inferior completa: ícones ao centro, bandeja e relógio à direita"),
                preset: "Dark Glass",
                edge: 0, margin: 0, thickness: 50, radius: 0,
                minIconSize: 32, zoomPercent: 0, iconSpacing: 4,
                indicator: 1, topBarEnabled: false, topBarStyle: 0,
                topBarClockPos: 0, taskbarMode: true, autoHide: false, dodgeWindows: false, topBarDodgeMaximized: false, minimizedPos: 0, showWindowPreviews: true, appMenuIconSize: 64
            },
            {
                id: "macos-classic-3d",
                nome: qsTr("macOS Clássico 3D"),
                desc: qsTr("Prateleira 3D em vidro fosco com perspectiva (estilo OS X)"),
                preset: "Frost",
                bg3dStyle: 4,
                bgOpacity: 0.62,
                borderGlow: 0.50,
                edge: 0, margin: 0, thickness: 36, radius: 0,
                minIconSize: 48, zoomPercent: 45, iconSpacing: 5,
                indicator: 0, topBarEnabled: true, topBarStyle: 0,
                topBarClockPos: 0, taskbarMode: false, autoHide: true, dodgeWindows: true, topBarDodgeMaximized: true, minimizedPos: 2, showWindowPreviews: false, appMenuIconSize: 64
            },
            {
                id: "ubuntu-side",
                nome: qsTr("Ubuntu Lateral"),
                desc: qsTr("Vertical à esquerda com barra superior"),
                preset: "Obsidian",
                edge: 2, margin: 0, thickness: 58, radius: 10,
                minIconSize: 42, zoomPercent: 25, iconSpacing: 6,
                indicator: 0, topBarEnabled: true, topBarStyle: 0,
                topBarClockPos: 0, taskbarMode: false, minimizedPos: 0, showWindowPreviews: false, appMenuIconSize: 64
            },
            {
                id: "compact-minimal",
                nome: qsTr("Compacta"),
                desc: qsTr("Fina, discreta e flutuante para telas menores"),
                preset: "Minimal",
                edge: 0, margin: 4, thickness: 52, radius: 16,
                minIconSize: 36, zoomPercent: 35, iconSpacing: 4,
                indicator: 3, topBarEnabled: true, topBarStyle: 0,
                topBarClockPos: 0, taskbarMode: false, autoHide: true, dodgeWindows: true, minimizedPos: 2, showWindowPreviews: false, appMenuIconSize: 56
            },
            {
                id: "floating-island",
                nome: qsTr("Ilha Flutuante"),
                desc: qsTr("Barra superior em ilha com relógio ao centro e doca flutuante"),
                preset: "Tokyo Night",
                edge: 0, margin: 10, thickness: 58, radius: 24,
                minIconSize: 40, zoomPercent: 35, iconSpacing: 6,
                indicator: 0, topBarEnabled: true, topBarStyle: 1,
                topBarClockPos: 1, taskbarMode: false, minimizedPos: 2, showWindowPreviews: false, appMenuIconSize: 64
            },
            {
                id: "hyprland-notch",
                nome: qsTr("Hyprland"),
                desc: qsTr("Doca e barra superior acopladas com cantos invertidos suaves e acabamento preto"),
                preset: "Hyprland",
                bg3dStyle: 5,
                bgOpacity: 0.88,
                borderGlow: 0.14,
                edge: 0, margin: 0, thickness: 64, radius: 18,
                minIconSize: 42, zoomPercent: 35, iconSpacing: 8,
                indicator: 0, topBarEnabled: true, topBarStyle: 3,
                topBarClockPos: 1, taskbarMode: false, autoHide: true, dodgeWindows: true, topBarDodgeMaximized: true, minimizedPos: 0, showWindowPreviews: false, appMenuIconSize: 64
            }
        ]
    }

    function layoutPresetById(id) {
        const lista = layoutPresets()
        for (let i = 0; i < lista.length; i++)
            if (lista[i].id === id)
                return lista[i]
        return null
    }

    function accentPalette(mode) {
        if (mode === 1) return { idle: "#B77BFF", focus: "#D4ACFF" } // Roxo
        if (mode === 2) return { idle: "#39D98A", focus: "#7CF0B5" } // Verde
        if (mode === 3) return { idle: "#FFB347", focus: "#FFD18A" } // Laranja
        if (mode === 4) return { idle: "#FF6FB5", focus: "#FF9CCB" } // Rosa
        return { idle: "#00E5FF", focus: "#00FFCC" } // Ciano
    }

    // Temas independentes da Barra Superior Liquid Glass (com fallback automático para Seguir Doca).
    function topBarThemes() {
        return [
            {
                id: "follow_dock",
                nome: qsTr("Seguir Doca"),
                desc: qsTr("Acompanha o tema e o contraste adaptativo da doca"),
                followDock: true,
                light: false,
                bgTop: "#14161A", bgBottom: "#0E1014", alphaOffset: 0.0,
                borderColor: "#FFFFFF", borderAlpha: 0.22,
                textPrimary: "#FFFFFF", textSecondary: "#CCCCCC",
                accent: "#00FFCC", accentInk: "#0D1117",
                sheenColor: "#FFFFFF", sheenStrength: 1.0, ambientWash: false,
                hwCool: "#38BDF8", hwNet: "#4ADE80",
                popupBg: "#0E1015", popupAlpha: 0.72
            },
            {
                id: "tahoe_crystal",
                nome: qsTr("Tahoe Cristal"),
                desc: qsTr("Vidro líquido ultra-límpido com brilho azul-gelo"),
                followDock: false,
                light: false,
                bgTop: "#131C2B", bgBottom: "#0A101A", alphaOffset: -0.04,
                borderColor: "#8FD3FF", borderAlpha: 0.34,
                textPrimary: "#F4F9FF", textSecondary: "#B4CBE6",
                accent: "#38BDF8", accentInk: "#09111A",
                sheenColor: "#C8EAFF", sheenStrength: 1.35, ambientWash: true,
                hwCool: "#38BDF8", hwNet: "#34D399",
                popupBg: "#0D1420", popupAlpha: 0.72
            },
            {
                id: "obsidian_oled",
                nome: qsTr("Obsidiana OLED"),
                desc: qsTr("Preto profundo com filete platina e alto contraste"),
                followDock: false,
                light: false,
                bgTop: "#090A0E", bgBottom: "#030406", alphaOffset: 0.36,
                borderColor: "#E2E8F0", borderAlpha: 0.24,
                textPrimary: "#F8FAFC", textSecondary: "#94A3B8",
                accent: "#E2E8F0", accentInk: "#090A0E",
                sheenColor: "#FFFFFF", sheenStrength: 0.85, ambientWash: false,
                hwCool: "#60A5FA", hwNet: "#4ADE80",
                popupBg: "#06070B", popupAlpha: 0.84
            },
            {
                id: "cyber_neon",
                nome: qsTr("Cyber Neon"),
                desc: qsTr("Azul meia-noite com borda luminosa ciano-neon"),
                followDock: false,
                light: false,
                bgTop: "#081426", bgBottom: "#050A16", alphaOffset: 0.14,
                borderColor: "#00F5D4", borderAlpha: 0.44,
                textPrimary: "#E6FFFA", textSecondary: "#8ED8D2",
                accent: "#00F5D4", accentInk: "#051218",
                sheenColor: "#4DFFE8", sheenStrength: 1.25, ambientWash: true,
                hwCool: "#00E5FF", hwNet: "#39FF88",
                popupBg: "#071020", popupAlpha: 0.78
            },
            {
                id: "aurora_borealis",
                nome: qsTr("Aurora Boreal"),
                desc: qsTr("Vidro esmeralda e índigo com aura nórdica"),
                followDock: false,
                light: false,
                bgTop: "#0A2428", bgBottom: "#131730", alphaOffset: 0.14,
                borderColor: "#34D399", borderAlpha: 0.36,
                textPrimary: "#ECFDF5", textSecondary: "#A7D8C9",
                accent: "#34D399", accentInk: "#062018",
                sheenColor: "#6EE7B7", sheenStrength: 1.15, ambientWash: true,
                hwCool: "#2DD4BF", hwNet: "#4ADE80",
                popupBg: "#0B1E24", popupAlpha: 0.78
            },
            {
                id: "catppuccin_mocha",
                nome: qsTr("Catppuccin Mocha"),
                desc: qsTr("Paleta pastel lavanda e malva sobre base Mocha"),
                followDock: false,
                light: false,
                bgTop: "#1E1E2E", bgBottom: "#11111B", alphaOffset: 0.28,
                borderColor: "#B4BEFE", borderAlpha: 0.30,
                textPrimary: "#CDD6F4", textSecondary: "#A6ADC8",
                accent: "#CBA6F7", accentInk: "#11111B",
                sheenColor: "#DDD6FE", sheenStrength: 1.0, ambientWash: true,
                hwCool: "#89DCEB", hwNet: "#A6E3A1",
                popupBg: "#181825", popupAlpha: 0.82
            },
            {
                id: "tokyo_night",
                nome: qsTr("Tokyo Night"),
                desc: qsTr("Azul noturno elétrico de alto equilíbrio visual"),
                followDock: false,
                light: false,
                bgTop: "#1A1B26", bgBottom: "#13141E", alphaOffset: 0.28,
                borderColor: "#7AA2F7", borderAlpha: 0.32,
                textPrimary: "#C0CAF5", textSecondary: "#8B9AD0",
                accent: "#7AA2F7", accentInk: "#101320",
                sheenColor: "#A9C4FF", sheenStrength: 1.05, ambientWash: true,
                hwCool: "#7DCFFF", hwNet: "#9ECE6A",
                popupBg: "#16161E", popupAlpha: 0.82
            },
            {
                id: "sunset_amber",
                nome: qsTr("Âmbar & Ouro"),
                desc: qsTr("Carvão quente com filete dourado e brilho âmbar"),
                followDock: false,
                light: false,
                bgTop: "#1F1610", bgBottom: "#130D09", alphaOffset: 0.24,
                borderColor: "#F59E0B", borderAlpha: 0.36,
                textPrimary: "#FFF7ED", textSecondary: "#D9C0A7",
                accent: "#FBBF24", accentInk: "#1B1208",
                sheenColor: "#FDE68A", sheenStrength: 1.1, ambientWash: true,
                hwCool: "#F59E0B", hwNet: "#84CC16",
                popupBg: "#19110C", popupAlpha: 0.80
            },
            {
                id: "crimson_velvet",
                nome: qsTr("Rubi Noturno"),
                desc: qsTr("Grafite vinho escuro com realce carmesim vibrante"),
                followDock: false,
                light: false,
                bgTop: "#200E16", bgBottom: "#12080D", alphaOffset: 0.24,
                borderColor: "#FB7185", borderAlpha: 0.36,
                textPrimary: "#FFF1F4", textSecondary: "#DCADB9",
                accent: "#F43F5E", accentInk: "#FFFFFF",
                sheenColor: "#FDA4AF", sheenStrength: 1.1, ambientWash: true,
                hwCool: "#FB7185", hwNet: "#34D399",
                popupBg: "#190B12", popupAlpha: 0.80
            },
            {
                id: "frost_light",
                nome: qsTr("Gelo Claro"),
                desc: qsTr("Vidro fosco luminoso com contraste nítido diurno"),
                followDock: false,
                light: true,
                bgTop: "#F2F6FC", bgBottom: "#E2ECF8", alphaOffset: 0.36,
                borderColor: "#0F172A", borderAlpha: 0.16,
                textPrimary: "#0F172A", textSecondary: "#475569",
                accent: "#0284C7", accentInk: "#FFFFFF",
                sheenColor: "#FFFFFF", sheenStrength: 1.2, ambientWash: false,
                hwCool: "#0284C7", hwNet: "#16A34A",
                popupBg: "#F1F5FA", popupAlpha: 0.82
            }
        ]
    }

    function topBarThemeById(id) {
        const lista = topBarThemes()
        for (let i = 0; i < lista.length; i++) {
            if (lista[i].id === id) {
                return lista[i]
            }
        }
        return lista[0]
    }

    // Paleta obsidiana escura tingida pelo papel de parede atual para o tema Hyprland
    // (doca e barra superior notch). Mantém luminância baixa para preservar contraste nítido.
    function hyprlandWallpaperPalette(accentIdle, accentFocus) {
        const idle = Qt.color(accentIdle || "#00E5FF")
        const focus = Qt.color(accentFocus || "#00FFCC")
        const hasHue = idle.hslHue >= 0.0 && idle.hslSaturation >= 0.08
        const h = hasHue ? idle.hslHue : 0.60
        const satSurf = hasHue ? Math.max(0.24, Math.min(0.62, idle.hslSaturation * 0.72)) : 0.06
        const satRim = hasHue ? Math.max(0.45, Math.min(0.88, focus.hslSaturation)) : 0.10
        const rimCol = Qt.hsla(h, satRim, hasHue ? 0.68 : 0.78, 1.0)
        const tileBase = Qt.hsla(h, satRim, hasHue ? 0.60 : 0.75, 1.0)

        return {
            dockA: Qt.hsla(h, satSurf, 0.12, 1.0),
            dockB: Qt.hsla(h, satSurf * 0.92, 0.08, 1.0),
            dockC: Qt.hsla(h, satSurf * 0.85, 0.05, 1.0),
            dockRim: rimCol,
            tileFill: Qt.rgba(tileBase.r, tileBase.g, tileBase.b, 0.08),
            tileHover: Qt.rgba(tileBase.r, tileBase.g, tileBase.b, 0.14),
            tileFocus: Qt.rgba(rimCol.r, rimCol.g, rimCol.b, 0.20),
            tileBorder: Qt.rgba(rimCol.r, rimCol.g, rimCol.b, 0.18),
            tileBorderFocus: Qt.rgba(rimCol.r, rimCol.g, rimCol.b, 0.42),
            topBarTop: Qt.hsla(h, satSurf * 0.95, 0.10, 1.0),
            topBarBottom: Qt.hsla(h, satSurf * 0.85, 0.055, 1.0),
            topBarRim: Qt.rgba(rimCol.r, rimCol.g, rimCol.b, 0.34),
            topBarChipBorder: Qt.rgba(rimCol.r, rimCol.g, rimCol.b, 0.22),
            topBarPillHover: Qt.rgba(rimCol.r, rimCol.g, rimCol.b, 0.16),
            topBarPillActive: Qt.rgba(rimCol.r, rimCol.g, rimCol.b, 0.26),
            topBarAccent: rimCol,
            topBarAccentInk: Qt.color("#0B0D12"),
            topBarTextPrimary: Qt.color("#F3F5F8"),
            topBarTextSecondary: Qt.color("#B8C0CC")
        }
    }

    // Easing do deslize de auto-ocultar, por perfil de animacao.
    //
    // Antes, o Behavior em DockContainer.qml fixava Easing.OutBack com overshoot
    // e ignorava por completo o animationProfile escolhido nas definicoes: quem
    // pedia "suave" recebia a mesma animacao elastica de quem pedia "elastico".
    //   0 suave / 1 rapido -> curva macOS, sem ultrapassagem
    //   2 elastico         -> mantem o OutBack de sempre
    //   3 sem animacao     -> duracao 0, o easing e' irrelevante
    function slideEasingType(profile) {
        if (profile === 3) return Easing.Linear
        return Easing.Bezier
    }

    // A entrada e a saida usam curvas diferentes de proposito -- ver o
    // comentario de dockSlideExitBezier. `retracting` = true quando a doca
    // esta' a recolher.
    function slideBezier(retracting) {
        return retracting ? DockConstants.dockSlideExitBezier
                          : DockConstants.dockSlideSmoothBezier
    }

    function slideDuration(profile, retracting) {
        var baseMs = retracting ? DockConstants.dockSlideExitDurationMs
                                : DockConstants.dockSlideAnimDurationMs
        if (profile === 3) return 0
        if (profile === 1) return Math.max(DockConstants.minAnimationDurationMs, Math.round(baseMs * DockConstants.fastProfileDurationFactor))
        // Perfil 0 (Suave) e 2 (Elástico) mantêm cadência sincronizada com o Hyprland (~300/280 ms).
        return baseMs
    }

    function slideEasingOvershoot(profile) {
        return profile === 2 ? DockConstants.dockSlideEasingOvershoot : 0
    }

    // Avaliacao analitica de curva Bezier cubica (0,0)-(x1,y1)-(x2,y2)-(1,1) para
    // deslizes guiados por FrameAnimation no VSync do Wayland (zero alocacoes).
    function evalCubicBezier(x, x1, y1, x2, y2) {
        if (x <= 0.0) return 0.0
        if (x >= 1.0) return 1.0
        var cx = 3.0 * x1
        var bx = 3.0 * (x2 - x1) - cx
        var ax = 1.0 - cx - bx
        var cy = 3.0 * y1
        var by = 3.0 * (y2 - y1) - cy
        var ay = 1.0 - cy - by
        var t = x
        for (var i = 0; i < 5; i++) {
            var curX = ((ax * t + bx) * t + cx) * t - x
            var dx = (3.0 * ax * t + 2.0 * bx) * t + cx
            if (Math.abs(curX) < 1e-5 || Math.abs(dx) < 1e-6) break
            t = Math.max(0.0, Math.min(1.0, t - (curX / dx)))
        }
        return ((ay * t + by) * t + cy) * t
    }

    function evalSlideCurve(progress, retracting) {
        if (retracting) {
            return evalCubicBezier(progress, 0.32, 0.0, 0.18, 1.0)
        }
        // Entrada sedosa sem salto violento no quadro 1 (inclinacao inicial controlada + desaceleracao longa).
        return evalCubicBezier(progress, 0.25, 0.90, 0.35, 1.0)
    }

    // Curva de revelacao inicial estilo macOS (desaceleracao longa e pousada aveludada).
    function evalStartupCurve(progress) {
        if (progress <= 0.0) return 0.0
        if (progress >= 1.0) return 1.0
        return evalCubicBezier(progress, 0.16, 1.0, 0.30, 1.0)
    }

    function startupDuration(profile) {
        if (profile === 3) return 0
        if (profile === 1) return 440
        return 640
    }

    function animationDuration(baseMs, profile) {
        if (profile === 3) return 0
        if (profile === 1) return Math.max(DockConstants.minAnimationDurationMs, Math.round(baseMs * DockConstants.fastProfileDurationFactor))
        if (profile === 2) return Math.round(baseMs * DockConstants.elasticProfileDurationFactor)
        return baseMs
    }
}
