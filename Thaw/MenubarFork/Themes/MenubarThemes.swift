//
//  MenubarThemes.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import MenuBarModel
import UniformTypeIdentifiers

/// Applies, saves and opens themes. A theme sets the menu bar's look in
/// Thaw's appearance settings and the tile colours of Menubar's own items.
@MainActor
enum MenubarThemes {
    static let currentThemeKey = "menubarThemeName"
    static let widgetColorsKey = "menubarThemeWidgetColors"

    private static let log = DiagLog(category: "MenubarThemes")

    /// The tile colours of the current theme, or nil for the menu bar's own.
    static var widgetColors: MenubarWidgetColors? {
        guard let data = UserDefaults.standard.data(forKey: widgetColorsKey) else { return nil }
        return try? JSONDecoder().decode(MenubarWidgetColors.self, from: data)
    }

    /// Applies theme to the menu bar and Menubar's items.
    ///
    /// - Parameter desktopOnly: Gives just the desktop showing now this look,
    ///   through Thaw's per-desktop appearance, and leaves the others alone.
    ///   Tile colours are shared by every desktop.
    static func apply(_ theme: MenubarTheme, to manager: MenuBarAppearanceManager, desktopOnly: Bool = false) {
        let previous = manager.configuration
        manager.configuration = configuration(for: theme, from: previous)
        if desktopOnly {
            manager.saveOverrideForActiveSpace()
            manager.configuration = previous
        }
        if let colors = MenubarThemeMapping.widgetColors(for: theme), let data = try? JSONEncoder().encode(colors) {
            UserDefaults.standard.set(data, forKey: widgetColorsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: widgetColorsKey)
        }
        UserDefaults.standard.set(theme.name, forKey: currentThemeKey)
        MenubarFork.desktops.refresh()
        log.info("Applied theme \(theme.name)\(desktopOnly ? " to this desktop" : "")")
    }

    /// The person's configuration with theme's colours in both appearances,
    /// following light and dark mode.
    static func configuration(
        for theme: MenubarTheme,
        from base: MenuBarAppearanceConfigurationV2
    ) -> MenuBarAppearanceConfigurationV2 {
        var configuration = base
        if theme.name == MenubarThemeGallery.defaultName {
            let defaults = MenuBarAppearanceConfigurationV2.defaultConfiguration
            configuration.lightModeConfiguration = defaults.lightModeConfiguration
            configuration.darkModeConfiguration = defaults.darkModeConfiguration
            configuration.isDynamic = defaults.isDynamic
            return configuration
        }
        let glass = MenubarThemeMapping.glassFinish(named: theme.glass)
        configuration.lightModeConfiguration = MenubarThemeMapping.applying(
            theme.light, glass: glass, to: configuration.lightModeConfiguration
        )
        configuration.darkModeConfiguration = MenubarThemeMapping.applying(
            theme.dark, glass: glass, to: configuration.darkModeConfiguration
        )
        configuration.isDynamic = true
        return configuration
    }

    /// The gallery theme the look matches now, or nil when its colours were
    /// changed by hand since. Compared as the colours a saved theme would hold,
    /// so it also holds after a relaunch.
    static func matchingTheme(for configuration: MenuBarAppearanceConfigurationV2) -> MenubarTheme? {
        MenubarThemeGallery.themes.first { matches($0, configuration) }
    }

    static func matches(_ theme: MenubarTheme, _ configuration: MenuBarAppearanceConfigurationV2) -> Bool {
        if theme.name == MenubarThemeGallery.defaultName {
            let defaults = MenuBarAppearanceConfigurationV2.defaultConfiguration
            return configuration.lightModeConfiguration == defaults.lightModeConfiguration
                && configuration.darkModeConfiguration == defaults.darkModeConfiguration
        }
        // Only what the theme wrote into Thaw's look can drift: the bar and its border.
        let saved = MenubarThemeMapping.theme(named: theme.name, from: configuration, colors: nil)
        let same = { (a: MenubarThemeTokens, b: MenubarThemeTokens) in
            a.bar == b.bar && a.barOpacity == b.barOpacity && a.border == b.border
        }
        return configuration.isDynamic && same(saved.light, theme.light) && same(saved.dark, theme.dark) && saved.glass == theme.glass
    }

    // MARK: Files

    static var fileType: UTType {
        UTType(filenameExtension: MenubarTheme.fileExtension, conformingTo: .json) ?? .json
    }

    /// Saves the current look as a theme file the person picks a place for.
    static func saveCurrent(from manager: MenuBarAppearanceManager) {
        let panel = NSSavePanel()
        panel.title = String(localized: "Save Theme")
        panel.nameFieldStringValue = "My Theme.\(MenubarTheme.fileExtension)"
        panel.allowedContentTypes = [fileType]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let name = url.deletingPathExtension().lastPathComponent
        let theme = MenubarThemeMapping.theme(named: name, from: manager.configuration, colors: widgetColors)
        do {
            try theme.encoded().write(to: url, options: .atomic)
        } catch {
            log.error("Couldn't save theme: \(error.localizedDescription)")
            NSAlert(error: error).runModal()
        }
    }

    /// Opens a theme file and applies it.
    static func open(into manager: MenuBarAppearanceManager, desktopOnly: Bool) {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Open Theme")
        panel.allowedContentTypes = [fileType, .json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), let theme = MenubarTheme.decode(data) else {
            let alert = NSAlert()
            alert.messageText = String(localized: "That file isn’t a Menubar theme")
            alert.informativeText = String(localized: "Theme files end in .\(MenubarTheme.fileExtension) and are made with Save Theme.")
            alert.runModal()
            return
        }
        apply(theme, to: manager, desktopOnly: desktopOnly)
    }
}
