//
//  MenubarThemeMapping.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CoreGraphics
import ThawUI

/// Between themes and Thaw's own appearance settings, which store literal
/// colours. A theme is written into them as a copy, and read back out of
/// them to save the look as a theme.
nonisolated enum MenubarThemeMapping {
    /// A theme file's glass names and the finishes they stand for. The first
    /// name for a finish is the one a saved theme gets. "clear" is read as plain
    /// glass, as Thaw reads the Clear style it dropped in beta 7.
    private static let glassFinishes: [(name: String, finish: MenuBarGlassFinish)] = [
        ("regular", MenuBarGlassFinish(style: .regular, isTinted: false)),
        ("liquid", MenuBarGlassFinish(style: .regular, isTinted: true)),
        ("dynamic", MenuBarGlassFinish(style: .dynamic, isTinted: true)),
        ("edge", MenuBarGlassFinish(style: .edge, isTinted: false)),
        ("sheer", MenuBarGlassFinish(style: .sheer, isTinted: false)),
        ("dim", MenuBarGlassFinish(style: .dim, isTinted: false)),
        ("invert", MenuBarGlassFinish(style: .solid, isTinted: false)),
        ("clear", MenuBarGlassFinish(style: .regular, isTinted: false)),
    ]

    static func glassFinish(named name: String?) -> MenuBarGlassFinish? {
        glassFinishes.first { $0.name == name }?.finish
    }

    static func glassName(of finish: MenuBarGlassFinish) -> String? {
        glassFinishes.first { $0.finish.style == finish.style && $0.finish.usesTint == finish.usesTint }?.name
    }

    /// partial with the theme's bar tint and border. Everything else, such as
    /// the shape and shadow, stays as the person set it.
    static func applying(
        _ tokens: MenubarThemeTokens,
        glass: MenuBarGlassFinish?,
        to partial: MenuBarAppearancePartialConfiguration
    ) -> MenuBarAppearancePartialConfiguration {
        var result = partial
        let colors = tokens.bar.compactMap(MenubarThemeColor.color)
        if let glass {
            result.tintKind = .glass
            result.tintGlassFinish = glass
            result.tintGlassIsColored = true
        } else if colors.count > 1 {
            result.tintKind = .gradient
            result.tintGradient = ThawGradient(
                stops: colors.enumerated().map { index, color in
                    .stop(color, location: CGFloat(index) / CGFloat(colors.count - 1))
                },
                angle: ThawGradient.horizontalAngle
            )
        } else {
            result.tintKind = .solid
        }
        if let first = colors.first {
            result.tintColor = first
        }
        result.tintOpacity = tokens.barOpacity ?? result.tintOpacity
        result.tintUsesAccentColor = false
        if let border = tokens.border.flatMap(MenubarThemeColor.color) {
            result.hasBorder = true
            result.borderColor = border
        } else {
            result.hasBorder = false
        }
        return result
    }

    /// The bar's colours in partial, as a theme's tokens, with tile colours
    /// taken from colors when given.
    static func tokens(
        from partial: MenuBarAppearancePartialConfiguration,
        colors: MenubarWidgetColors?,
        isDark: Bool
    ) -> MenubarThemeTokens {
        let side = isDark ? 1 : 0
        let fallback = isDark ? MenubarThemeGallery.themes[0].dark : MenubarThemeGallery.themes[0].light
        let bar = partial.tintKind == .gradient
            ? partial.tintGradient.stops.compactMap { MenubarThemeColor.hex($0.color) }
            : [MenubarThemeColor.hex(partial.tintColor)].compactMap(\.self)
        return MenubarThemeTokens(
            bar: bar.isEmpty ? fallback.bar : bar,
            barOpacity: partial.tintOpacity,
            border: partial.hasBorder ? MenubarThemeColor.hex(partial.borderColor) : nil,
            accent: colors?.accent[safe: side] ?? fallback.accent,
            tile: colors?.tile[safe: side] ?? fallback.tile,
            text: colors?.text[safe: side]
        )
    }

    /// The look as a theme named name, ready to save.
    static func theme(
        named name: String,
        from configuration: MenuBarAppearanceConfigurationV2,
        colors: MenubarWidgetColors?
    ) -> MenubarTheme {
        let light = configuration.lightModeConfiguration
        return MenubarTheme(
            name: name,
            glass: light.tintKind == .glass ? glassName(of: light.tintGlassFinish) : nil,
            light: tokens(from: light, colors: colors, isDark: false),
            dark: tokens(from: configuration.darkModeConfiguration, colors: colors, isDark: true)
        )
    }

    /// The tile colours a theme gives Menubar's own items, or nil for the
    /// default look, which draws them in the menu bar's own colours.
    static func widgetColors(for theme: MenubarTheme) -> MenubarWidgetColors? {
        guard theme.name != MenubarThemeGallery.defaultName else {
            return nil
        }
        return MenubarWidgetColors(
            accent: [theme.light.accent, theme.dark.accent],
            tile: [theme.light.tile, theme.dark.tile],
            text: [theme.light.text ?? "#000000", theme.dark.text ?? "#FFFFFF"],
            selectedText: [contrasting(theme.light.accent), contrasting(theme.dark.accent)]
        )
    }

    /// Black or white, whichever reads better on hex.
    static func contrasting(_ hex: String) -> String {
        guard let color = MenubarThemeColor.color(hex),
              let luminance = ForegroundContrast.relativeLuminance(of: color)
        else {
            return "#FFFFFF"
        }
        return ForegroundContrast.prefersDarkContent(onLuminance: luminance) ? "#000000" : "#FFFFFF"
    }
}

private nonisolated extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
