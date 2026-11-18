//
//  MenubarThemeTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CoreGraphics
import Foundation
import Testing
@testable import Thaw

@Suite("Menubar themes")
struct MenubarThemeTests {
    private func theme(named name: String) throws -> MenubarTheme {
        try #require(MenubarThemeGallery.themes.first { $0.name == name })
    }

    @Test("Hex colours read and write back, with alpha only when it isn't opaque")
    func hexColours() throws {
        let opaque = try #require(MenubarThemeColor.color("#5E81AC"))
        let faint = try #require(MenubarThemeColor.color("FFFFFF33"))

        #expect(MenubarThemeColor.hex(opaque) == "#5E81AC")
        #expect(MenubarThemeColor.hex(faint) == "#FFFFFF33")
        #expect(MenubarThemeColor.color("#12345") == nil)
        #expect(MenubarThemeColor.color("#GGGGGG") == nil)
    }

    @Test("Every gallery theme has a unique name and colours that all read")
    func galleryIsValid() {
        let themes = MenubarThemeGallery.themes
        #expect(Set(themes.map(\.name)).count == themes.count)
        for theme in themes {
            for tokens in [theme.light, theme.dark] {
                let colours = tokens.bar + [tokens.accent, tokens.tile] + [tokens.border, tokens.text].compactMap(\.self)
                #expect(colours.allSatisfy { MenubarThemeColor.color($0) != nil }, "\(theme.name)")
            }
            #expect(theme.glass == nil || MenubarThemeMapping.glassFinish(named: theme.glass) != nil)
        }
    }

    @Test("A theme file round-trips, and other JSON isn't taken for one")
    func files() throws {
        let nord = try theme(named: "Nord")
        #expect(MenubarTheme.decode(try nord.encoded()) == nord)
        #expect(MenubarTheme.decode(Data(#"{"name":"x"}"#.utf8)) == nil)
        #expect(MenubarTheme.decode(Data("not json".utf8)) == nil)
    }

    @Test("One bar colour is a solid tint, several a gradient, and glass wins over both")
    func tints() throws {
        let base = MenuBarAppearancePartialConfiguration.defaultConfiguration
        let nord = try theme(named: "Nord")
        let sunset = try theme(named: "Sunset")

        let solid = MenubarThemeMapping.applying(nord.dark, glass: nil, to: base)
        #expect(solid.tintKind == .solid)
        #expect(MenubarThemeColor.hex(solid.tintColor) == "#2E3440")
        #expect(solid.tintOpacity == 0.9)
        #expect(solid.hasBorder)

        let gradient = MenubarThemeMapping.applying(sunset.light, glass: nil, to: base)
        #expect(gradient.tintKind == .gradient)
        #expect(gradient.tintGradient.stops.map(\.location) == [0, 1])
        #expect(!gradient.hasBorder, "A theme without a border turns it off")

        let liquid = try #require(MenubarThemeMapping.glassFinish(named: "liquid"))
        let glass = MenubarThemeMapping.applying(nord.dark, glass: liquid, to: base)
        #expect(glass.tintKind == .glass)
        #expect(glass.tintGlassFinish == liquid)
        #expect(glass.hasShadow == base.hasShadow, "Settings a theme doesn't name are kept")
    }

    @Test("Theme files name glass finishes, read as Thaw reads its older styles")
    func glassNames() throws {
        let liquid = try #require(MenubarThemeMapping.glassFinish(named: "liquid"))
        #expect(liquid.style == .regular && liquid.isTinted, "Liquid Glass is tinted plain glass since Thaw beta 7")
        #expect(MenubarThemeMapping.glassFinish(named: "clear")?.usesTint == false, "Clear became plain glass")
        #expect(MenubarThemeMapping.glassName(of: liquid) == "liquid")
        for name in ["regular", "dynamic", "edge", "sheer", "dim", "invert"] {
            let finish = try #require(MenubarThemeMapping.glassFinish(named: name))
            #expect(MenubarThemeMapping.glassName(of: finish) == name)
        }
        #expect(MenubarThemeMapping.glassFinish(named: "frosted") == nil)
    }

    @Test("Saving the look gives back the theme that made it")
    func savingRoundTrips() throws {
        let gruvbox = try theme(named: "Gruvbox")
        var configuration = MenuBarAppearanceConfigurationV2.defaultConfiguration
        configuration.lightModeConfiguration = MenubarThemeMapping.applying(gruvbox.light, glass: nil, to: configuration.lightModeConfiguration)
        configuration.darkModeConfiguration = MenubarThemeMapping.applying(gruvbox.dark, glass: nil, to: configuration.darkModeConfiguration)

        let saved = MenubarThemeMapping.theme(
            named: "Mine",
            from: configuration,
            colors: MenubarThemeMapping.widgetColors(for: gruvbox)
        )

        #expect(saved.name == "Mine")
        #expect(saved.light == gruvbox.light)
        #expect(saved.dark == gruvbox.dark)
    }

    @MainActor
    @Test("The gallery recognises the theme the look came from, and not once a colour changes")
    func matching() throws {
        let nord = try theme(named: "Nord")
        let clear = try theme(named: "Clear Glass")
        var configuration = MenubarThemes.configuration(for: nord, from: .defaultConfiguration)
        #expect(MenubarThemes.matchingTheme(for: configuration)?.name == "Nord")
        #expect(MenubarThemes.matchingTheme(for: MenubarThemes.configuration(for: clear, from: .defaultConfiguration))?.name == "Clear Glass")
        #expect(MenubarThemes.matchingTheme(for: .defaultConfiguration)?.name == MenubarThemeGallery.defaultName)

        configuration.darkModeConfiguration.tintOpacity = 0.5
        #expect(MenubarThemes.matchingTheme(for: configuration) == nil, "Changed by hand: a custom look")
    }

    @Test("Shortcuts read as their symbols")
    func shortcutSymbols() {
        let ctrlOptCmd: UInt64 = 0x40000 | 0x80000 | 0x100000
        #expect(DesktopShortcuts.symbols(for: .init(keyCode: 18, modifiers: ctrlOptCmd)) == "⌃⌥⌘1")
        #expect(DesktopShortcuts.symbols(for: .init(keyCode: 29, modifiers: ctrlOptCmd | 0x20000)) == "⌃⌥⇧⌘0")
    }

    @Test("Tile colours come from the theme, with readable text on the accent; Default has none")
    func widgetColours() throws {
        let catppuccin = try theme(named: "Catppuccin")
        let colours = try #require(MenubarThemeMapping.widgetColors(for: catppuccin))

        #expect(colours.accent == ["#8839EF", "#CBA6F7"])
        #expect(colours.selectedText == ["#FFFFFF", "#000000"], "White on the deep purple, black on the pale one")
        // WCAG picks black on Nord's mid blue (5.2:1 against 4.0:1 for white).
        #expect(MenubarThemeMapping.contrasting("#5E81AC") == "#000000")
        #expect(MenubarThemeMapping.widgetColors(for: try theme(named: MenubarThemeGallery.defaultName)) == nil)
    }
}
