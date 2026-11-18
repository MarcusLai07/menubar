//
//  MenuBarSpacerLabel.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import ThawUI

/// Text, an emoji or an SF Symbol drawn in the middle of a spacer.
///
/// Stored inside the spacer's JSON as `{"kind": "text" | "symbol", "value": …}`,
/// so the raw values of `Kind` are a saved format.
nonisolated struct MenuBarSpacerLabel: Codable, Equatable {
    enum Kind: String, Codable {
        /// Plain text or emoji, drawn in the menu bar font.
        case text
        /// The name of an SF Symbol.
        case symbol
    }

    var kind: Kind
    var value: String

    /// Symbols offered in the spacer's symbol menu.
    static let suggestedSymbols = [
        "circle.fill", "minus", "line.3.horizontal", "chevron.left", "chevron.right",
        "sparkle", "star", "heart", "bolt", "flag", "tag", "bookmark", "bell",
        "moon", "sun.max", "cloud", "leaf", "laptopcomputer", "music.note", "gamecontroller",
    ]

    /// Returns nil for an empty or blank value, so clearing the field removes the label.
    init?(kind: Kind, value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        self.kind = kind
        self.value = trimmed
    }
}

nonisolated extension MenuBarSpacer {
    /// The room kept free on each side of a label.
    static let labelPadding: CGFloat = 6

    /// The length the spacer takes in the menu bar: its chosen width, or
    /// wider when its label needs the room, never past `maxWidth`.
    ///
    /// - Parameter labelWidth: The drawn width of the label, measured by the caller.
    func displayWidth(labelWidth: CGFloat) -> CGFloat {
        guard label != nil, labelWidth > 0 else {
            return width
        }
        return max(width, labelWidth + 2 * Self.labelPadding)
            .clamped(to: Self.minWidth ... Self.maxWidth)
    }
}

/// Draws a labelled spacer for MenuBarSpacerManager, which draws the plain ones itself.
enum MenuBarSpacerLabelDrawing {
    /// The spacer's length and button image with its label, or nil when it has
    /// none (or a symbol name macOS doesn't know), for Thaw's own drawing.
    static func drawn(_ spacer: MenuBarSpacer) -> (width: CGFloat, image: NSImage)? {
        guard let content = spacer.label, let label = labelImage(content, ink: labelInk(on: spacer.color)) else {
            return nil
        }
        let width = spacer.displayWidth(labelWidth: label.size.width)
        let color = spacer.color.flatMap { NSColor(cgColor: $0.cgColor) }
        let image = NSImage(size: NSSize(width: width, height: max(16, label.size.height)), flipped: false) { rect in
            // The same fill as Thaw's plain spacers.
            if let color {
                color.setFill()
                NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 4, yRadius: 4).fill()
            }
            label.draw(in: NSRect(origin: NSPoint(x: rect.midX - label.size.width / 2, y: rect.midY - label.size.height / 2), size: label.size))
            return true
        }
        // A template draws in the menu bar's own colour, which only suits a
        // symbol on a clear spacer; text keeps emoji colours, so it stays as drawn.
        image.isTemplate = spacer.color == nil && content.kind == .symbol
        return (width, image)
    }

    /// The colour a label is drawn in: nil on a clear or faint spacer, which
    /// leaves it to the menu bar, or black or white, whichever reads better on the fill.
    private static func labelInk(on color: ThawColor?) -> NSColor? {
        guard let cgColor = color?.cgColor, cgColor.alpha >= 0.5, let luminance = ForegroundContrast.relativeLuminance(of: cgColor)
        else {
            return nil
        }
        return ForegroundContrast.prefersDarkContent(onLuminance: luminance) ? .black : .white
    }

    /// The label at its natural size, or nil for a symbol name macOS doesn't know.
    private static func labelImage(_ label: MenuBarSpacerLabel, ink: NSColor?) -> NSImage? {
        switch label.kind {
        case .symbol:
            let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
            guard let symbol = NSImage(systemSymbolName: label.value, accessibilityDescription: label.value)?
                .withSymbolConfiguration(configuration)
            else {
                return nil
            }
            guard let ink else {
                return symbol
            }
            return symbol.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [ink])) ?? symbol
        case .text:
            let text = NSAttributedString(string: label.value, attributes: [
                .font: NSFont.menuBarFont(ofSize: 0),
                .foregroundColor: ink ?? NSColor.labelColor,
            ])
            let size = text.size()
            return NSImage(size: NSSize(width: ceil(size.width), height: ceil(size.height)), flipped: false) { rect in
                text.draw(in: rect)
                return true
            }
        }
    }
}
