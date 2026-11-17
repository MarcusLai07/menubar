//
//  MenubarWidgetSegments.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit

/// One tile in a widget drawn as a row of tiles, such as a desktop with its
/// apps. Must match MenubarWidgetSegment in the app.
struct MenubarWidgetSegment: Codable, Equatable {
    /// Reported back when the tile is clicked.
    var id: String
    var title: String?
    /// Bundle identifiers whose app icons follow the title.
    var icons: [String]?
    var isSelected: Bool?
    /// A thin divider instead of a tile, such as between monitors.
    var isDivider: Bool?

    enum CodingKeys: String, CodingKey {
        case id, title, icons
        case isSelected = "selected"
        case isDivider = "divider"
    }
}

/// Theme colours for the tiles, each as [light, dark] hex. Must match the app's copy.
struct MenubarWidgetColors: Codable, Equatable {
    var accent: [String]
    var tile: [String]
    var text: [String]
    var selectedText: [String]

    /// The colour for the appearance being drawn, or nil when it can't be read.
    func resolve(_ pair: [String], isDark: Bool) -> NSColor? {
        let hex = pair.count > 1 && isDark ? pair[1] : pair.first
        return hex.flatMap(Self.color)
    }

    static func color(_ hex: String) -> NSColor? {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") {
            text.removeFirst()
        }
        guard text.count == 6 || text.count == 8, let value = UInt64(text, radix: 16) else {
            return nil
        }
        let hasAlpha = text.count == 8
        let component = { (shift: UInt64) in CGFloat((value >> shift) & 0xFF) / 255 }
        return NSColor(
            srgbRed: component(hasAlpha ? 24 : 16),
            green: component(hasAlpha ? 16 : 8),
            blue: component(hasAlpha ? 8 : 0),
            alpha: hasAlpha ? component(0) : 1
        )
    }
}

/// Where each tile and icon sits, so a click can be matched to them.
struct MenubarWidgetSegmentLayout: Equatable {
    struct Tile: Equatable {
        var id: String
        var frame: CGRect
        var titleFrame: CGRect?
        var iconFrames: [CGRect]
        var isDivider: Bool
    }

    static let height: CGFloat = 18
    static let padding: CGFloat = 5
    static let gap: CGFloat = 3
    static let iconSize: CGFloat = 14
    static let iconGap: CGFloat = 2
    static let dividerWidth: CGFloat = 7

    var tiles: [Tile]
    var width: CGFloat

    init(_ segments: [MenubarWidgetSegment], titleWidth: (String) -> CGFloat) {
        var tiles: [Tile] = []
        var x: CGFloat = 0
        for segment in segments {
            if !tiles.isEmpty {
                x += Self.gap
            }
            if segment.isDivider == true {
                tiles.append(Tile(id: segment.id, frame: CGRect(x: x, y: 0, width: Self.dividerWidth, height: Self.height), iconFrames: [], isDivider: true))
                x += Self.dividerWidth
                continue
            }
            let start = x
            x += Self.padding
            var titleFrame: CGRect?
            if let title = segment.title, !title.isEmpty {
                let width = ceil(titleWidth(title))
                titleFrame = CGRect(x: x, y: 0, width: width, height: Self.height)
                x += width
            }
            var iconFrames: [CGRect] = []
            for _ in segment.icons ?? [] {
                if titleFrame != nil || !iconFrames.isEmpty {
                    x += Self.iconGap
                }
                iconFrames.append(CGRect(x: x, y: (Self.height - Self.iconSize) / 2, width: Self.iconSize, height: Self.iconSize))
                x += Self.iconSize
            }
            x += Self.padding
            tiles.append(Tile(id: segment.id, frame: CGRect(x: start, y: 0, width: x - start, height: Self.height), titleFrame: titleFrame, iconFrames: iconFrames, isDivider: false))
        }
        self.tiles = tiles
        width = x
    }

    /// The click's distance from the button's left edge, from the pointer.
    ///
    /// The button's frame is where it sits on one display. Every other
    /// display's menu bar shows a copy laid out from that display's right
    /// edge, so a click there is measured from the same distance to the right.
    /// Returns nil when the pointer is off the button.
    static func clickX(mouse: CGPoint, buttonFrame: CGRect, buttonScreen: CGRect?, mouseScreen: CGRect?) -> CGFloat? {
        var left = buttonFrame.minX
        if let buttonScreen, let mouseScreen, buttonScreen != mouseScreen {
            left = mouseScreen.maxX - (buttonScreen.maxX - buttonFrame.minX)
        }
        let x = mouse.x - left
        return (0 ... buttonFrame.width).contains(x) ? x : nil
    }

    /// The tile under x, and the icon under it if any. Dividers aren't hits.
    func hit(_ x: CGFloat) -> (id: String, icon: Int?)? {
        guard let tile = tiles.first(where: { !$0.isDivider && $0.frame.minX <= x && x <= $0.frame.maxX }) else {
            return nil
        }
        let icon = tile.iconFrames.firstIndex { $0.minX - Self.iconGap / 2 <= x && x <= $0.maxX + Self.iconGap / 2 }
        return (tile.id, icon)
    }
}

/// Draws a row of tiles in the menu bar's own colours.
@MainActor
enum MenubarWidgetSegmentRenderer {
    private static var iconCache: [String: NSImage] = [:]

    static var titleFont: NSFont {
        .systemFont(ofSize: 11, weight: .semibold)
    }

    static func layout(_ segments: [MenubarWidgetSegment]) -> MenubarWidgetSegmentLayout {
        MenubarWidgetSegmentLayout(segments) { title in
            (title as NSString).size(withAttributes: [.font: titleFont]).width
        }
    }

    /// The colours resolve when AppKit draws the image, against the button's
    /// appearance, so the tiles follow a light or dark menu bar.
    static func image(
        _ segments: [MenubarWidgetSegment],
        layout: MenubarWidgetSegmentLayout,
        colors: MenubarWidgetColors? = nil
    ) -> NSImage {
        let icons = segments.map { ($0.icons ?? []).map(icon(for:)) }
        let image = NSImage(size: NSSize(width: max(layout.width, 1), height: MenubarWidgetSegmentLayout.height), flipped: false) { _ in
            let isDark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let palette = Palette(colors: colors, isDark: isDark)
            for (segment, (tile, tileIcons)) in zip(segments, zip(layout.tiles, icons)) {
                draw(segment, tile: tile, icons: tileIcons, palette: palette)
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    /// The tile colours: the theme's when there is one, else the menu bar's own.
    private struct Palette {
        var accent = NSColor.labelColor.withAlphaComponent(0.85)
        var tile = NSColor.labelColor.withAlphaComponent(0.12)
        var text = NSColor.labelColor
        var selectedText = NSColor.windowBackgroundColor

        init(colors: MenubarWidgetColors?, isDark: Bool) {
            guard let colors else { return }
            accent = colors.resolve(colors.accent, isDark: isDark) ?? accent
            tile = colors.resolve(colors.tile, isDark: isDark) ?? tile
            text = colors.resolve(colors.text, isDark: isDark) ?? text
            selectedText = colors.resolve(colors.selectedText, isDark: isDark) ?? selectedText
        }
    }

    private static func draw(_ segment: MenubarWidgetSegment, tile: MenubarWidgetSegmentLayout.Tile, icons: [NSImage?], palette: Palette) {
        if tile.isDivider {
            palette.text.withAlphaComponent(0.3).setFill()
            NSRect(x: tile.frame.midX - 0.5, y: 3, width: 1, height: tile.frame.height - 6).fill()
            return
        }
        let selected = segment.isSelected == true
        (selected ? palette.accent : palette.tile).setFill()
        NSBezierPath(roundedRect: tile.frame, xRadius: 5, yRadius: 5).fill()
        if let title = segment.title, let frame = tile.titleFrame {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: titleFont,
                .foregroundColor: selected ? palette.selectedText : palette.text,
            ]
            let size = (title as NSString).size(withAttributes: attributes)
            (title as NSString).draw(at: NSPoint(x: frame.minX, y: frame.midY - size.height / 2), withAttributes: attributes)
        }
        for (frame, icon) in zip(tile.iconFrames, icons) {
            icon?.draw(in: frame)
        }
    }

    private static func icon(for bundleIdentifier: String) -> NSImage? {
        if let cached = iconCache[bundleIdentifier] {
            return cached
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        iconCache[bundleIdentifier] = icon
        return icon
    }
}
