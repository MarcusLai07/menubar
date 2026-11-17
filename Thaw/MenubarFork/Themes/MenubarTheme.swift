//
//  MenubarTheme.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CoreGraphics
import Foundation

/// One appearance's colours in a theme. Colours are "#RRGGBB" or "#RRGGBBAA".
nonisolated struct MenubarThemeTokens: Codable, Equatable {
    /// The menu bar's tint: one colour, or a gradient's stops left to right.
    var bar: [String]
    var barOpacity: Double?
    /// A line around the menu bar; nil for none.
    var border: String?
    /// Selected tiles, such as the desktop showing now.
    var accent: String
    /// Other tiles.
    var tile: String
    /// Text on tiles; nil picks black or white for contrast.
    var text: String?
}

/// A theme: light and dark colours for the menu bar and Menubar's own items,
/// saved as a .menubartheme file (JSON) that can be shared.
nonisolated struct MenubarTheme: Codable, Equatable, Identifiable {
    static let format = "menubar-theme"
    static let fileExtension = "menubartheme"

    /// Marks the file as a theme, so a stray JSON file isn't mistaken for one.
    var format = Self.format
    var version = 1
    var name: String
    /// A Liquid Glass style for the bar ("regular", "clear", "liquid" or
    /// "dynamic"), tinted with the bar colour; nil for a plain tint.
    var glass: String?
    var light: MenubarThemeTokens
    var dark: MenubarThemeTokens

    var id: String {
        name
    }

    /// Reads a theme file. Returns nil for anything that isn't one.
    static func decode(_ data: Data) -> MenubarTheme? {
        guard let theme = try? JSONDecoder().decode(MenubarTheme.self, from: data), theme.format == format else {
            return nil
        }
        return theme
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

// MARK: - Colours

nonisolated enum MenubarThemeColor {
    /// "#RRGGBB" or "#RRGGBBAA" in sRGB, or nil.
    static func color(_ hex: String) -> CGColor? {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") {
            text.removeFirst()
        }
        guard text.count == 6 || text.count == 8, let value = UInt64(text, radix: 16) else {
            return nil
        }
        let hasAlpha = text.count == 8
        let component = { (shift: UInt64) in CGFloat((value >> shift) & 0xFF) / 255 }
        return CGColor(
            srgbRed: component(hasAlpha ? 24 : 16),
            green: component(hasAlpha ? 16 : 8),
            blue: component(hasAlpha ? 8 : 0),
            alpha: hasAlpha ? component(0) : 1
        )
    }

    /// The colour as "#RRGGBB", with alpha added when it isn't opaque.
    static func hex(_ color: CGColor) -> String? {
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = color.converted(to: srgb, intent: .defaultIntent, options: nil),
              let components = converted.components, components.count >= 3
        else {
            return nil
        }
        let byte = { (value: CGFloat) in Int((min(max(value, 0), 1) * 255).rounded()) }
        let rgb = String(format: "#%02X%02X%02X", byte(components[0]), byte(components[1]), byte(components[2]))
        let alpha = components.count > 3 ? components[3] : 1
        return alpha < 1 ? rgb + String(format: "%02X", byte(alpha)) : rgb
    }
}
