//
//  DesktopsStripModel.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CoreGraphics
import Foundation

/// What the desktops strip shows for the current desktops, kept apart from
/// the widget and the window server so it can be tested.
nonisolated enum DesktopsStripModel {
    /// Icons shown per desktop; more apps than this are left out of the tile.
    static let maxIcons = 4
    static let windowTitleLimit = 48
    /// Tile ids for full-screen spaces, which have no desktop number to switch by.
    static let fullscreenPrefix = "fullscreen:"

    /// One tile per desktop, display by display with a divider between
    /// displays. The desktop showing on each display is selected. A
    /// full-screen space is a tile with just its app's icon.
    static func segments(for desktops: [MacDesktop]) -> [MenubarWidgetSegment] {
        var segments: [MenubarWidgetSegment] = []
        var display: String?
        for desktop in desktops {
            if let display, display != desktop.displayIdentifier {
                segments.append(MenubarWidgetSegment(id: "divider-\(desktop.displayIdentifier)", isDivider: true))
            }
            display = desktop.displayIdentifier
            segments.append(MenubarWidgetSegment(
                id: tileID(for: desktop),
                title: desktop.number.map(String.init),
                icons: Array(desktop.apps.prefix(desktop.isFullscreen ? 1 : maxIcons)),
                isSelected: desktop.isCurrent
            ))
        }
        return segments
    }

    /// The desktops shown on one display. When displays share their Spaces
    /// ("Displays have separate Spaces" off), every desktop is on one shared
    /// list, which then shows on every display.
    static func desktops(_ desktops: [MacDesktop], onDisplay identifier: String?) -> [MacDesktop] {
        let own = desktops.filter { $0.displayIdentifier == identifier }
        return own.isEmpty ? desktops.filter { $0.displayIdentifier == "Main" } : own
    }

    /// The tiles without app icons, for a crowded menu bar.
    static func compact(_ segments: [MenubarWidgetSegment]) -> [MenubarWidgetSegment] {
        segments.map { segment in
            var segment = segment
            // A full-screen tile has no number, so it keeps its one icon.
            if segment.title != nil {
                segment.icons = nil
            }
            return segment
        }
    }

    /// About how wide the helper draws segments, by the same measures
    /// (MenubarWidgetSegmentLayout); titles are counted at 7 pt a character.
    static func estimatedWidth(of segments: [MenubarWidgetSegment]) -> CGFloat {
        let padding: CGFloat = 5, gap: CGFloat = 3, icon: CGFloat = 14, iconGap: CGFloat = 2, divider: CGFloat = 7
        let tiles = segments.map { segment -> CGFloat in
            if segment.isDivider == true {
                return divider
            }
            let title = CGFloat(segment.title?.count ?? 0) * 7
            let icons = CGFloat(segment.icons?.count ?? 0) * (icon + iconGap)
            return padding * 2 + title + icons
        }
        return tiles.reduce(0, +) + gap * CGFloat(max(segments.count - 1, 0))
    }

    /// Whether the full strip would fit the room the other items leave.
    /// Measured against the full width rather than the strip's current one,
    /// so folding the icons away doesn't make it look roomy and unfold again.
    static func fitsFull(fullWidth: CGFloat, availableWidth: CGFloat, otherItemsWidth: CGFloat) -> Bool {
        otherItemsWidth + fullWidth <= availableWidth
    }

    static func tileID(for desktop: MacDesktop) -> String {
        desktop.number.map(String.init) ?? fullscreenPrefix + String(desktop.spaceID)
    }

    /// What a click on a tile does.
    enum Action: Equatable {
        case switchTo(desktop: Int)
        case activate(bundleIdentifier: String)
        case none
    }

    /// A click anywhere on a desktop's tile, icons included, switches to that
    /// desktop; a single window is picked from the right-click menu instead.
    /// A full-screen space has no desktop number, so its tile brings its app forward.
    static func action(forTile id: String, in desktops: [MacDesktop]) -> Action {
        guard let desktop = desktops.first(where: { tileID(for: $0) == id }) else {
            return .none
        }
        if let number = desktop.number {
            return .switchTo(desktop: number)
        }
        return desktop.apps.first.map { .activate(bundleIdentifier: $0) } ?? .none
    }

    /// The right-click menu: each desktop's windows, then Mission Control,
    /// with a way to turn on the shortcuts when some desktops can't be reached.
    static func menu(for desktops: [MacDesktop], missingShortcuts: Bool) -> [MenubarWidgetMenuEntry] {
        var entries: [MenubarWidgetMenuEntry] = []
        for desktop in desktops where !desktop.windows.isEmpty {
            let heading = desktop.number.map { String(localized: "Desktop \($0)") }
                ?? desktop.windows.first?.appName
                ?? String(localized: "Full Screen")
            entries.append(MenubarWidgetMenuEntry(title: heading, isChecked: desktop.isCurrent))
            entries += desktop.windows.map { window in
                MenubarWidgetMenuEntry(id: "activate:\(window.bundleIdentifier)", title: "    " + windowTitle(window))
            }
        }
        if !entries.isEmpty {
            entries.append(.separator)
        }
        if missingShortcuts {
            entries.append(MenubarWidgetMenuEntry(id: "setupShortcuts", title: String(localized: "Set Up Desktop Shortcuts (⌃⌥⌘ Number)")))
            entries.append(MenubarWidgetMenuEntry(id: "keyboardSettings", title: String(localized: "Keyboard Shortcut Settings…")))
        }
        entries.append(MenubarWidgetMenuEntry(id: "missionControl", title: String(localized: "Open Mission Control")))
        return entries
    }

    /// Whether any numbered desktop lacks its "Switch to Desktop" shortcut.
    static func missingShortcuts(for desktops: [MacDesktop], enabled: Set<Int>) -> Bool {
        desktops.compactMap(\.number).contains { !enabled.contains($0) }
    }

    private static func windowTitle(_ window: MacDesktopWindow) -> String {
        let title = window.title.isEmpty || window.title == window.appName
            ? window.appName
            : "\(window.appName): \(window.title)"
        return title.count > windowTitleLimit ? String(title.prefix(windowTitleLimit - 1)) + "…" : title
    }
}

/// Paces the strip's reads after notifications. The first in a while reads at
/// once; the rest of a burst, such as an app activating as the desktop
/// switches, wait to share one read when the window has passed.
nonisolated struct DesktopsRefreshPacing {
    let window: Duration
    private var lastRead: ContinuousClock.Instant?
    private var isPending = false

    init(window: Duration) {
        self.window = window
    }

    /// How long to wait before reading, or nil when a read is already on its way.
    mutating func request(at now: ContinuousClock.Instant) -> Duration? {
        guard !isPending else { return nil }
        isPending = true
        guard let lastRead else { return .zero }
        return max(.zero, window - (now - lastRead))
    }

    /// Any read counts, asked for or not, and lets the next request through.
    mutating func didRead(at now: ContinuousClock.Instant) {
        lastRead = now
        isPending = false
    }
}
