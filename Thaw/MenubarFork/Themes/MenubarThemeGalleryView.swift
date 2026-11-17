//
//  MenubarThemeGalleryView.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import SwiftUI

/// The theme gallery at the top of Appearance: ready-made themes to click,
/// and saving or opening a theme file.
struct MenubarThemeGalleryView: View {
    let appearanceManager: MenuBarAppearanceManager

    @State private var desktopOnly = false

    /// The theme the look matches, or nil once it's been changed by hand.
    private var matchedTheme: String? {
        MenubarThemes.matchingTheme(for: appearanceManager.configuration)?.name
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("Themes")
                    .font(.headline)
                if matchedTheme == nil {
                    Text("Custom look")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .help("The colours were changed by hand since the last theme. Save Theme… keeps them.")
                }
                Spacer()
                Toggle("Only this desktop", isOn: $desktopOnly)
                    .help("Give just the desktop you're on this look. Tile colours are shared by every desktop.")
                Button("Open Theme…") {
                    MenubarThemes.open(into: appearanceManager, desktopOnly: desktopOnly)
                }
                Button("Save Theme…") {
                    MenubarThemes.saveCurrent(from: appearanceManager)
                }
                .help("Save the current look as a .\(MenubarTheme.fileExtension) file you can reuse or send.")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(MenubarThemeGallery.themes) { theme in
                        Button {
                            MenubarThemes.apply(theme, to: appearanceManager, desktopOnly: desktopOnly)
                        } label: {
                            MenubarThemeSwatch(theme: theme, isCurrent: theme.name == matchedTheme)
                        }
                        .buttonStyle(.plain)
                        .help(theme.name == MenubarThemeGallery.defaultName
                            ? "Thaw's own look"
                            : "Apply \(theme.name), with its light and dark colours")
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
    }
}

/// A theme's light and dark bars side by side, each with a selected and a plain tile.
private struct MenubarThemeSwatch: View {
    let theme: MenubarTheme
    let isCurrent: Bool

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                half(theme.light, isDark: false)
                half(theme.dark, isDark: true)
            }
            .frame(width: 104, height: 34)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(isCurrent ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: isCurrent ? 2 : 1)
            )
            Text(theme.name)
                .font(.caption)
                .foregroundStyle(isCurrent ? .primary : .secondary)
        }
    }

    private func half(_ tokens: MenubarThemeTokens, isDark: Bool) -> some View {
        ZStack {
            Rectangle().fill(bar(tokens, isDark: isDark))
            HStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 3).fill(color(tokens.accent)).frame(width: 14, height: 12)
                RoundedRectangle(cornerRadius: 3).fill(color(tokens.tile)).frame(width: 14, height: 12)
            }
        }
    }

    /// The bar over a light or dark backdrop, so its opacity shows as it would.
    private func bar(_ tokens: MenubarThemeTokens, isDark: Bool) -> some ShapeStyle {
        let colors = tokens.bar.map(color)
        let backdrop = isDark ? Color(white: 0.12) : Color(white: 0.92)
        let opacity = tokens.barOpacity ?? 1
        let stops = colors.isEmpty ? [backdrop] : colors.map { backdrop.mix(with: $0, by: opacity) }
        return LinearGradient(colors: stops.count == 1 ? stops + stops : stops, startPoint: .leading, endPoint: .trailing)
    }

    private func color(_ hex: String) -> Color {
        MenubarThemeColor.color(hex).map { Color(cgColor: $0) } ?? .clear
    }
}
