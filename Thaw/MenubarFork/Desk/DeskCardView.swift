//
//  DeskCardView.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import Observation
import SwiftUI

/// A desktop widget's look: the theme's accent, or the system's without a
/// theme, for light and dark, and the widget's own opacity, glass and accent
/// from its settings.
@MainActor
@Observable
final class DeskLook {
    static let cornerRadius: CGFloat = 20

    var accentLight: Color?
    var accentDark: Color?
    var opacity: Double = 1
    var blur = true
    /// The widget's own accent, over the theme's.
    var customAccent: Color?

    func accent(_ scheme: ColorScheme) -> Color {
        customAccent ?? (scheme == .dark ? accentDark : accentLight) ?? .accentColor
    }

    /// The widget look customAccent was last taken from.
    @ObservationIgnored private var appliedAccent: String?

    /// Takes the widget's own look. Unchanged values change nothing, so the
    /// widget isn't redrawn for every setting.
    func apply(_ widget: DeskWidgetLook) {
        if opacity != widget.opacity { opacity = widget.opacity }
        if blur != widget.blur { blur = widget.blur }
        if appliedAccent != widget.accent {
            appliedAccent = widget.accent
            customAccent = widget.accent.flatMap(MenubarThemeColor.color).map { Color(cgColor: $0) }
        }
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
    var look: DeskLook
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var scheme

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
            // The title takes the card's own accent, when it has one.
            .foregroundStyle(look.customAccent ?? Color.secondary)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            if look.blur {
                DeskGlass(cornerRadius: DeskLook.cornerRadius)
            } else {
                // Without the glass, a plain tint keeps the text readable on any wallpaper.
                RoundedRectangle(cornerRadius: DeskLook.cornerRadius, style: .continuous)
                    .fill(Color.black.opacity(scheme == .dark ? 0.35 : 0.12))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: DeskLook.cornerRadius, style: .continuous)
                .strokeBorder(.primary.opacity(0.1), lineWidth: 1)
        )
        .opacity(look.opacity)
    }
}

/// Fades a widget that has no card frame of its own, such as the player, to its look's opacity.
struct DeskLookOpacity<Content: View>: View {
    var look: DeskLook
    @ViewBuilder var content: () -> Content

    var body: some View {
        content().opacity(look.opacity)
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
