//
//  MenubarWidgetChannel.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation
import MenuBarModel

/// One entry in a widget's menu. Must match the helper's copy.
nonisolated struct MenubarWidgetMenuEntry: Codable, Equatable {
    /// Reported back when the entry is chosen. Entries without one are inert.
    var id: String?
    var title: String?
    var isChecked: Bool?
    var isEnabled: Bool?
    var isSeparator: Bool?

    enum CodingKeys: String, CodingKey {
        case id, title
        case isChecked = "checked"
        case isEnabled = "enabled"
        case isSeparator = "separator"
    }

    static let separator = MenubarWidgetMenuEntry(isSeparator: true)
}

/// One tile in a widget drawn as a row of tiles, such as a desktop with its
/// apps. Must match the helper's copy (MenubarWidgetSegments.swift).
nonisolated struct MenubarWidgetSegment: Codable, Equatable {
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

/// Theme colours for a widget's tiles, each as [light, dark] hex. Must match
/// the helper's copy (MenubarWidgetSegments.swift).
nonisolated struct MenubarWidgetColors: Codable, Equatable {
    var accent: [String]
    var tile: [String]
    var text: [String]
    var selectedText: [String]
}

/// What the Menubar fork shows in one of its own items. Must match the
/// helper's copy in packages/ThawExtras (MenubarWidget.swift); the JSON keys
/// are a format shared between two processes, so keep them.
nonisolated struct MenubarWidgetSnapshot: Codable, Equatable {
    var title: String?
    var symbol: String?
    /// Whether widget<N>.png holds a picture to draw.
    var hasImage: Bool?
    var isTemplate: Bool?
    var toolTip: String?
    /// With entries, a click opens this menu; without, clicks come back as events.
    var menu: [MenubarWidgetMenuEntry]?
    /// With tiles, a click reports the tile and a right-click opens the menu.
    var segments: [MenubarWidgetSegment]?
    /// The theme's tile colours; nil draws tiles in the menu bar's own colours.
    var colors: MenubarWidgetColors?
    /// Takes the item out of the menu bar until a snapshot without it, for a
    /// widget with nothing to show right now.
    var isHidden: Bool?

    enum CodingKeys: String, CodingKey {
        case title, symbol, toolTip, menu, segments, colors
        case isHidden = "hidden"
        case hasImage = "image"
        case isTemplate = "template"
    }
}

/// A click on a widget, or a choice from its menu.
nonisolated enum MenubarWidgetEvent: Equatable {
    /// x runs from 0 at the item's left edge to 1 at its right.
    case click(x: Double, isRightClick: Bool)
    case menu(id: String)
    /// A tile, and the app icon in it when the click landed on one.
    case segment(id: String, icon: Int?)

    /// Reads a helper's notification. Returns nil for anything malformed.
    static func parse(_ userInfo: [AnyHashable: Any]?) -> (widget: Int, event: MenubarWidgetEvent)? {
        guard let userInfo, let widget = userInfo["widget"] as? Int, let kind = userInfo["kind"] as? String else {
            return nil
        }
        switch kind {
        case "click":
            let x = (userInfo["x"] as? Double) ?? 0.5
            return (widget, .click(x: min(max(x, 0), 1), isRightClick: userInfo["right"] as? Bool ?? false))
        case "menu":
            guard let id = userInfo["id"] as? String else { return nil }
            return (widget, .menu(id: id))
        case "segment":
            guard let id = userInfo["id"] as? String else { return nil }
            let icon = userInfo["icon"] as? Int
            return (widget, .segment(id: id, icon: icon.flatMap { $0 >= 0 ? $0 : nil }))
        default:
            return nil
        }
    }
}

/// Names, bundles and files shared with the widget helpers. Must match the helper's copy.
nonisolated enum MenubarWidgetChannel {
    /// How many widget bundles scripts/wrap-extra-helpers.sh builds.
    static let count = 8

    static func bundleIdentifier(widget: Int, parent: String = ThawMenuBarIdentity.bundleIdentifier) -> String {
        "\(parent).extra.widget\(widget)"
    }

    /// Permanent: the agent keys the item's position on it.
    static func autosaveName(widget: Int) -> String {
        "Menubar.Widget.\(widget)"
    }

    /// The identifier the layout knows the widget's item by.
    static func itemIdentifier(widget: Int) -> String {
        MenuBarItemTag.canonicalPersistentIdentifier("\(bundleIdentifier(widget: widget)):\(autosaveName(widget: widget))")
    }

    static func bundleURL(widget: Int, in app: URL = Bundle.main.bundleURL) -> URL {
        app.appending(path: "Contents/Library/Extras/Menubar Widget \(widget).app")
    }

    static var folder: URL {
        URL.applicationSupportDirectory.appending(path: ThawMenuBarIdentity.bundleIdentifier).appending(path: "StandIns")
    }

    static func snapshotFile(widget: Int) -> URL {
        folder.appending(path: "widget\(widget).json")
    }

    static func imageFile(widget: Int) -> URL {
        folder.appending(path: "widget\(widget).png")
    }

    static func updateName(widget: Int) -> Notification.Name {
        Notification.Name("\(ThawMenuBarIdentity.bundleIdentifier).extra.widget\(widget).update")
    }

    static var eventName: Notification.Name {
        Notification.Name("\(ThawMenuBarIdentity.bundleIdentifier).extra.widget.event")
    }
}

/// Which feature owns which widget bundle. A feature keeps its number for good,
/// because the item's place in the menu bar is saved per bundle.
nonisolated enum MenubarWidgetAssignments {
    /// The widget for feature: its own number if it has one, else the lowest
    /// free number. Returns nil when every widget is taken.
    static func assign(
        _ feature: String,
        in assignments: [String: Int],
        count: Int = MenubarWidgetChannel.count
    ) -> (widget: Int, assignments: [String: Int])? {
        if let widget = assignments[feature] {
            return (widget, assignments)
        }
        let taken = Set(assignments.values)
        guard let free = (1 ... count).first(where: { !taken.contains($0) }) else {
            return nil
        }
        return (free, assignments.merging([feature: free]) { current, _ in current })
    }

    /// The section order with item right after anchor (Menubar's own icon),
    /// or first when the anchor isn't in it. An item already there moves.
    static func order(placing item: String, after anchor: String, in order: [String]) -> [String] {
        var placed = order.filter { $0 != item }
        let index = placed.firstIndex(of: anchor).map { $0 + 1 } ?? 0
        placed.insert(item, at: index)
        return placed
    }
}
