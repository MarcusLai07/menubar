//
//  MenubarVisualizerModel.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation

/// Bars rising from the bottom, or growing both ways from the middle.
nonisolated enum MenubarVisualizerStyle: String, CaseIterable, Identifiable {
    case spectrum
    case mirrored

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .spectrum: String(localized: "Spectrum")
        case .mirrored: String(localized: "Mirrored")
        }
    }
}

nonisolated enum MenubarVisualizerSize: String, CaseIterable, Identifiable {
    case compact
    case wide

    var id: String {
        rawValue
    }

    var bars: Int {
        switch self {
        case .compact: 7
        case .wide: 12
        }
    }

    var title: String {
        switch self {
        case .compact: String(localized: "Compact (7 bars)")
        case .wide: String(localized: "Wide (12 bars)")
        }
    }
}

nonisolated enum MenubarVisualizerColour: String, CaseIterable, Identifiable {
    /// The menu bar's own text colour, light or dark with it.
    case menuBar = "menubar"
    /// The theme's accent, or the system's without a theme.
    case accent

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .menuBar: String(localized: "Menu bar colour")
        case .accent: String(localized: "Accent colour")
        }
    }
}

/// The widgets the helper can put on the desktop. The raw values are the
/// helper's (DeskWidgetKind).
nonisolated enum MenubarVisualizerDeskWidget: String, CaseIterable, Identifiable {
    case bars
    case ring
    case wave

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .bars: String(localized: "Bars")
        case .ring: String(localized: "Ring")
        case .wave: String(localized: "Waveform")
        }
    }

    /// Stored as a comma-separated list, in a fixed order.
    static func set(from text: String?) -> Set<Self> {
        Set((text ?? "").split(separator: ",").compactMap { Self(rawValue: String($0)) })
    }

    static func string(from widgets: Set<Self>) -> String {
        allCases.filter(widgets.contains).map(\.rawValue).joined(separator: ",")
    }
}

/// The desktop widgets' gradients, each swept from one hue.
nonisolated enum MenubarVisualizerDeskColours: String, CaseIterable, Identifiable {
    case violet
    case ocean
    case mint
    case sunset
    /// Around the theme's accent, or the system's without a theme.
    case accent

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .violet: String(localized: "Violet")
        case .ocean: String(localized: "Ocean")
        case .mint: String(localized: "Mint")
        case .sunset: String(localized: "Sunset")
        case .accent: String(localized: "Accent colour")
        }
    }
}

/// The widget's snapshot and menu, kept apart so they can be tested.
nonisolated enum MenubarVisualizerModel {
    struct Settings: Equatable {
        var inMenuBar: Bool
        var style: MenubarVisualizerStyle
        var size: MenubarVisualizerSize
        var colour: MenubarVisualizerColour
        var desktop: Set<MenubarVisualizerDeskWidget>
        var desktopColours: MenubarVisualizerDeskColours
        var isMoving: Bool
        /// The latest places chosen in Settings' map, if any.
        var places: MenubarVisualizerPlaces?
        /// Each desktop widget's opacity, from its look in Desktop Widgets.
        var desktopOpacity: [MenubarVisualizerDeskWidget: Double] = [:]
        /// Minutes without a touch before the Aurora fills the screen
        /// while something plays; nil while that's off.
        var awayMinutes: Int?
        /// The Aurora on the lock screen.
        var onLockScreen = false
        /// The Aurora behind the windows.
        var auroraOnDesktop = false
        /// The displays the Aurora fills; empty for the main one.
        var auroraDisplays: [String] = []

        /// Something is drawn off the menu bar, in the desktop widgets' colours.
        var drawsDesktopColours: Bool {
            !desktop.isEmpty || awayMinutes != nil || onLockScreen || auroraOnDesktop
        }

        /// The helper is needed for the menu bar bars, any desktop widget, or
        /// the Aurora.
        var isActive: Bool {
            inMenuBar || drawsDesktopColours
        }
    }

    /// The choices for how long the Mac sits untouched before the Aurora
    /// fills the screen, in minutes.
    static let awayMinuteChoices = [1, 2, 5, 10, 15, 30]
    static let defaultAwayMinutes = 5

    /// A stored number of minutes, or the default for one that isn't a choice.
    static func awayMinutes(stored: Int) -> Int {
        awayMinuteChoices.contains(stored) ? stored : defaultAwayMinutes
    }

    enum Choice: Equatable {
        case style(MenubarVisualizerStyle)
        case size(MenubarVisualizerSize)
        case colour(MenubarVisualizerColour)
        case desktop(MenubarVisualizerDeskWidget)
        case moving
        case audioSettings
        case turnOff
    }

    /// The item hides itself when only the desktop widgets are on.
    static func snapshot(_ settings: Settings, themeColors: MenubarWidgetColors?) -> MenubarWidgetSnapshot {
        let usesAccent = settings.colour == .accent || (settings.drawsDesktopColours && settings.desktopColours == .accent)
        return MenubarWidgetSnapshot(
            toolTip: String(localized: "Visualizer"),
            menu: menu(settings),
            colors: usesAccent ? themeColors : nil,
            isHidden: !settings.inMenuBar,
            visualizer: MenubarVisualizerOptions(
                style: settings.style.rawValue,
                bars: settings.size.bars,
                colour: settings.colour.rawValue,
                desktop: MenubarVisualizerDeskWidget.allCases.filter(settings.desktop.contains).map(\.rawValue),
                desktopColours: settings.desktopColours.rawValue,
                moving: settings.isMoving,
                places: settings.places,
                desktopOpacity: desktopOpacity(settings),
                awayMinutes: settings.awayMinutes,
                // Nil while off, so the snapshot stays as it was for someone who never switched it on.
                lockScreen: settings.onLockScreen ? true : nil,
                auroraDesktop: settings.auroraOnDesktop ? true : nil,
                auroraDisplays: settings.auroraDisplays.isEmpty ? nil : settings.auroraDisplays
            )
        )
    }

    /// Only the widgets that aren't fully opaque, and nil when none, so the
    /// snapshot stays as it was for someone who never changed a look.
    private static func desktopOpacity(_ settings: Settings) -> [String: Double]? {
        let faded = settings.desktopOpacity.filter { $0.value < 1 }
        guard !faded.isEmpty else { return nil }
        return Dictionary(uniqueKeysWithValues: faded.map { ($0.key.rawValue, $0.value) })
    }

    private static func menu(_ settings: Settings) -> [MenubarWidgetMenuEntry] {
        var menu = MenubarVisualizerStyle.allCases.map {
            MenubarWidgetMenuEntry(id: "style.\($0.rawValue)", title: $0.title, isChecked: $0 == settings.style)
        }
        menu.append(.separator)
        menu += MenubarVisualizerSize.allCases.map {
            MenubarWidgetMenuEntry(id: "size.\($0.rawValue)", title: $0.title, isChecked: $0 == settings.size)
        }
        menu.append(.separator)
        menu += MenubarVisualizerColour.allCases.map {
            MenubarWidgetMenuEntry(id: "colour.\($0.rawValue)", title: $0.title, isChecked: $0 == settings.colour)
        }
        menu.append(.separator)
        menu.append(MenubarWidgetMenuEntry(title: String(localized: "On the Desktop")))
        menu += MenubarVisualizerDeskWidget.allCases.map {
            MenubarWidgetMenuEntry(id: "desktop.\($0.rawValue)", title: $0.title, isChecked: settings.desktop.contains($0))
        }
        menu.append(MenubarWidgetMenuEntry(
            id: "moving",
            title: String(localized: "Edit Desktop Widgets"),
            isChecked: settings.isMoving,
            isEnabled: !settings.desktop.isEmpty
        ))
        menu.append(.separator)
        menu.append(MenubarWidgetMenuEntry(id: "audio", title: String(localized: "System Audio Recording Settings…")))
        menu.append(MenubarWidgetMenuEntry(id: "off", title: String(localized: "Remove From Menu Bar")))
        return menu
    }

    /// What a menu entry's id asks for, or nil for one it doesn't know.
    static func choice(_ id: String) -> Choice? {
        let parts = id.split(separator: ".", maxSplits: 1).map(String.init)
        switch (parts.first, parts.count > 1 ? parts[1] : nil) {
        case let ("style", value?): return MenubarVisualizerStyle(rawValue: value).map(Choice.style)
        case let ("size", value?): return MenubarVisualizerSize(rawValue: value).map(Choice.size)
        case let ("colour", value?): return MenubarVisualizerColour(rawValue: value).map(Choice.colour)
        case let ("desktop", value?): return MenubarVisualizerDeskWidget(rawValue: value).map(Choice.desktop)
        case ("moving", nil): return .moving
        case ("audio", nil): return .audioSettings
        case ("off", nil): return .turnOff
        default: return nil
        }
    }
}

/// The displays the Aurora fills, as stored: display UUIDs separated by
/// commas. An empty list stands for the main display.
nonisolated enum MenubarAuroraDisplays {
    /// The saved list, or the one display Menubar 0.8.0 saved under its
    /// older key.
    static func read(list: String?, legacy: String?) -> [String] {
        if let list {
            return list.split(separator: ",").map(String.init)
        }
        return legacy.map { [$0] } ?? []
    }

    static func string(_ ids: [String]) -> String {
        ids.joined(separator: ",")
    }

    /// Adds or removes a display. The last one stays: the Aurora always
    /// fills at least one.
    static func setting(_ id: String, on: Bool, in ids: [String], main: String?) -> [String] {
        var current = explicit(ids, main: main)
        if on {
            if !current.contains(id) {
                current.append(id)
            }
        } else if current.count > 1 {
            current.removeAll { $0 == id }
        }
        return current
    }

    /// The Aurora dragged on the map from one display to another. Dropped on
    /// a display it already fills, nothing changes.
    static func moving(from source: String, to target: String, in ids: [String], main: String?) -> [String] {
        let current = explicit(ids, main: main)
        guard source != target, !current.contains(target) else { return current }
        return current.contains(source) ? current.map { $0 == source ? target : $0 } : current + [target]
    }

    /// The list with "the main display" written out, so it can be changed.
    private static func explicit(_ ids: [String], main: String?) -> [String] {
        ids.isEmpty ? (main.map { [$0] } ?? []) : ids
    }
}
