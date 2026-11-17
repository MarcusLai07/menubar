//
//  MenubarLeftBarView.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import SwiftUI

/// The left-side widgets of one display, side by side.
struct MenubarLeftBarView: View {
    struct Item: Identifiable {
        var kind: MenubarWidgetKind
        var content: MenubarLeftBarContent
        var onEvent: (MenubarWidgetEvent) -> Void

        var id: MenubarWidgetKind {
            kind
        }
    }

    let items: [Item]

    var body: some View {
        HStack(spacing: 10) {
            ForEach(items) { item in
                switch item.content {
                case let .tiles(segments, colors, menu):
                    MenubarLeftBarTiles(segments: segments, colors: colors, onEvent: item.onEvent)
                        .contextMenu { MenubarLeftBarMenu(entries: menu, onEvent: item.onEvent) }
                case let .image(image, menu):
                    Image(nsImage: image)
                        .contextMenu { MenubarLeftBarMenu(entries: menu, onEvent: item.onEvent) }
                        .onTapGesture { item.onEvent(.click(x: 0.5, isRightClick: false)) }
                }
            }
        }
        .padding(.horizontal, 2)
        .frame(maxHeight: .infinity)
        .fixedSize()
    }
}

/// Tiles drawn as the helper draws them, in the theme's colours or the menu bar's own.
private struct MenubarLeftBarTiles: View {
    let segments: [MenubarWidgetSegment]
    let colors: MenubarWidgetColors?
    let onEvent: (MenubarWidgetEvent) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 3) {
            ForEach(segments, id: \.id) { segment in
                if segment.isDivider == true {
                    Rectangle()
                        .fill(palette.text.opacity(0.3))
                        .frame(width: 1, height: 12)
                        .padding(.horizontal, 3)
                } else {
                    tile(segment)
                }
            }
        }
    }

    private func tile(_ segment: MenubarWidgetSegment) -> some View {
        let selected = segment.isSelected == true
        return HStack(spacing: 2) {
            if let title = segment.title {
                Text(verbatim: title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(selected ? palette.selectedText : palette.text)
            }
            ForEach(Array((segment.icons ?? []).enumerated()), id: \.offset) { _, bundle in
                MenubarAppIcon(bundleIdentifier: bundle)
            }
        }
        .padding(.horizontal, 5)
        .frame(height: 18)
        .background(RoundedRectangle(cornerRadius: 5).fill(selected ? palette.accent : palette.tile))
        .contentShape(Rectangle())
        .onTapGesture { onEvent(.segment(id: segment.id, icon: nil)) }
    }

    private var palette: (accent: Color, tile: Color, text: Color, selectedText: Color) {
        let dark = colorScheme == .dark
        let pick = { (pair: [String]) -> Color? in
            (pair.count > 1 && dark ? pair[1] : pair.first).flatMap(MenubarThemeColor.color).map { Color(cgColor: $0) }
        }
        return (
            colors.flatMap { pick($0.accent) } ?? Color.primary.opacity(0.85),
            colors.flatMap { pick($0.tile) } ?? Color.primary.opacity(0.12),
            colors.flatMap { pick($0.text) } ?? Color.primary,
            colors.flatMap { pick($0.selectedText) } ?? Color(nsColor: .windowBackgroundColor)
        )
    }
}

private struct MenubarAppIcon: View {
    let bundleIdentifier: String

    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 14, height: 14)
        }
    }
}

/// A widget's menu as a context menu.
private struct MenubarLeftBarMenu: View {
    let entries: [MenubarWidgetMenuEntry]
    let onEvent: (MenubarWidgetEvent) -> Void

    var body: some View {
        ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
            if entry.isSeparator == true {
                Divider()
            } else if let id = entry.id {
                Button(entry.title ?? "") { onEvent(.menu(id: id)) }
                    .disabled(entry.isEnabled == false)
            } else {
                Text(entry.title ?? "")
            }
        }
    }
}
