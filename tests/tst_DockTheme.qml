import QtQuick 2.15
import QtTest 1.15

TestCase {
    name: "DockThemeTests"

    property var theme: null

    function initTestCase() {
        var comp = Qt.createComponent("../qml/dock/DockTheme.qml")
        theme = comp.createObject()
    }

    function test_themePaletteDark() {
        var colors = theme.themePalette(0) // Dark
        verify(colors !== undefined)
        verify(colors.dockR !== undefined)
    }

    function test_themePaletteLight() {
        var colors = theme.themePalette(1) // Light
        verify(colors !== undefined)
        verify(colors.dockR !== undefined)
    }

    function test_animationDuration() {
        var durInstant = theme.animationDuration(300, 3)
        compare(durInstant, 0)
        var durNormal = theme.animationDuration(300, 0)
        compare(durNormal, 300)
    }

    function test_appearancePresetsCatalog() {
        var presets = theme.appearancePresets()
        compare(presets.length, 16)
        var seen = {}
        for (var i = 0; i < presets.length; ++i) {
            var p = presets[i]
            verify(p.id && p.id.length > 0)
            verify(p.nome && p.nome.length > 0)
            verify(!seen[p.id])
            seen[p.id] = true
            verify(theme.presetById(p.id) !== null)
        }
        verify(seen["Dark Glass"] === true)
        verify(seen["Liquid Glass"] === true)
        verify(seen["Frost"] === true)
        verify(seen["Everforest"] === true)
        verify(seen["Obsidian"] === true)
    }

    function test_layoutPresetsCatalog() {
        var layouts = theme.layoutPresets()
        compare(layouts.length, 6)
        var seen = {}
        for (var i = 0; i < layouts.length; ++i) {
            var l = layouts[i]
            verify(l.id && l.id.length > 0)
            verify(!seen[l.id])
            seen[l.id] = true
            verify(theme.presetById(l.preset) !== null)
            verify(theme.layoutPresetById(l.id) !== null)
        }
        var win11 = theme.layoutPresetById("windows-11")
        compare(win11.taskbarMode, true)
        compare(win11.minimizedPos, 0)
        compare(win11.showWindowPreviews, true)
        compare(win11.thickness, 50)
        compare(win11.minIconSize, 32)
        compare(win11.zoomPercent, 0)

        var island = theme.layoutPresetById("floating-island")
        compare(island.topBarEnabled, true)
        compare(island.topBarStyle, 1)
        compare(island.topBarClockPos, 1)

        var classic3d = theme.layoutPresetById("macos-classic-3d")
        verify(classic3d !== null)
        compare(classic3d.bg3dStyle, 4)
        compare(classic3d.preset, "Frost")
        compare(classic3d.thickness, 36)
        compare(classic3d.edge, 0)
        compare(classic3d.margin, 0)

        var compact = theme.layoutPresetById("compact-minimal")
        verify(compact !== null)
        compare(compact.thickness, 52)
        compare(compact.topBarEnabled, true)
        compare(compact.autoHide, true)
        compare(compact.dodgeWindows, true)
    }
}
