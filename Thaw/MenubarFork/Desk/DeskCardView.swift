//
//  DeskCardView.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import Observation
import SwiftUI

/// The look every desktop widget shares: the theme's accent, or the
/// system's without a theme, for light and dark.
@MainActor
@Observable
final class DeskLook {
    static let cornerRadius: CGFloat = 20

    var accentLight: Color?
    var accentDark: Color?

    func accent(_ scheme: ColorScheme) -> Color {
        (scheme == .dark ? accentDark : accentLight) ?? .accentColor
    }

    /// The theme's widget colours ([light, dark] hex) the accent was last taken from.
    @ObservationIgnored private var appliedColors: MenubarWidgetColors?
    @ObservationIgnored private var hasApplied = false

    /// Takes the accent from the theme's widget colours. Unchanged colours
    /// change nothing, so the widgets aren't redrawn for every setting.
    func apply(_ colors: MenubarWidgetColors?) {
        guard !hasApplied || colors != appliedColors else { return }
        hasApplied = true
        appliedColors = colors
        let pick = { (index: Int) -> Color? in
            guard let accent = colors?.accent, accent.indices.contains(index),
                  let color = MenubarThemeColor.color(accent[index])
            else {
                return nil
            }
            return Color(cgColor: color)
        }
        accentLight = pick(0)
        accentDark = pick(1) ?? pick(0)
    }
}

/// A card's frame: frosted glass over the wallpaper, a small capitalised
/// title with a symbol, and a word in the corner for the overall state.
struct DeskCard<Content: View>: View {
    var title: String
    var symbol: String
    var badge: String?
    var badgeColor: Color = .secondary
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .textCase(.uppercase)
                    .kerning(1.1)
                Spacer(minLength: 8)
                if let badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .bold))
                        .textCase(.uppercase)
                        .kerning(0.8)
                        .foregroundStyle(badgeColor)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(.secondary)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DeskGlass(cornerRadius: DeskLook.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DeskLook.cornerRadius, style: .continuous)
                .strokeBorder(.primary.opacity(0.1), lineWidth: 1)
        )
    }
}

/// Frosted glass that blurs the wallpaper behind the window, rounded by a
/// mask so the blur itself has round corners.
struct DeskGlass: NSViewRepresentable {
    var cornerRadius: CGFloat

    func makeNSView(context _: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        // Menubar is never the active app; an inactive effect view turns flat grey.
        view.state = .active
        view.maskImage = Self.mask(cornerRadius: cornerRadius)
        return view
    }

    func updateNSView(_: NSVisualEffectView, context _: Context) {}

    static func mask(cornerRadius: CGFloat) -> NSImage {
        let edge = cornerRadius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)
        image.resizingMode = .stretch
        return image
    }
}

/// The colours states are shown in, the same in every widget.
enum DeskColors {
    static func color(_ state: ConnectionStepState) -> Color {
        switch state {
        case .good: .green
        case .slow: .orange
        case .failed: .red
        case .unknown: .secondary
        }
    }

    static func color(_ health: ServiceHealth) -> Color {
        switch health {
        case .operational: .green
        case .maintenance: .blue
        case .degraded: .orange
        case .outage: .red
        case .unknown: .secondary
        }
    }
}
