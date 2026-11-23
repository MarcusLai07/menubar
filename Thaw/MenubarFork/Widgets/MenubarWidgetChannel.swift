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

/// The visualizer's settings. Must match the helper's copy (VisualizerItem.swift).
nonisolated struct MenubarVisualizerOptions: Codable, Equatable {
    /// "spectrum" or "mirrored".
    var style: String?
    /// How many bars.
    var bars: Int?
    /// "menubar" or "accent".
    var colour: String?
    /// The desktop widgets to show: "bars", "ring" and "wave".
    var desktop: [String]?
    /// Their colours: "violet", "ocean", "mint", "sunset" or "accent".
    var desktopColours: String?
    /// While true, the desktop widgets can be dragged.
    var moving: Bool?
    /// Places chosen in Settings; the helper moves the widgets once per serial.
    var places: MenubarVisualizerPlaces?
    /// Each desktop widget's opacity ("bars", "ring" or "wave"), when it isn't 1.
    var desktopOpacity: [String: Double]?
    /// Minutes without a touch before the Aurora fills the screen while
    /// something plays; nil while that's off.
    var awayMinutes: Int?
    /// While true, the Aurora shows on the lock screen too.
    var lockScreen: Bool?
    /// While true, the Aurora glows behind the windows.
    var auroraDesktop: Bool?
    /// The displays the Aurora fills, by their UUIDs; nil for the main one.
    var auroraDisplays: [String]?
}

/// Desktop widget places chosen in Settings. Must match the helper's copy (VisualizerItem.swift).
nonisolated struct MenubarVisualizerPlaces: Codable, Equatable {
    /// New for each request, so a request is applied once and a widget the
    /// person drags afterwards isn't put back.
    var serial: Int
    /// Each widget's frame ("bars", "ring" or "wave"), as NSStringFromRect writes it.
    var frames: [String: String]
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
    /// The visualizer's settings; only the visualizer helper reads them.
    var visualizer: MenubarVisualizerOptions?

    enum CodingKeys: String, CodingKey {
        case title, symbol, toolTip, menu, segments, colors, visualizer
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
    static func parse(_ userInfo: [AnyHashable: Any]?) -> (widget: MenubarWidgetKind, event: MenubarWidgetEvent)? {
        guard let userInfo,
              let widget = (userInfo["widget"] as? String).flatMap(MenubarWidgetKind.init(rawValue:)),
              let kind = userInfo["kind"] as? String
        else {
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

/// Menubar's own widgets. Each has a helper app of its own, named after it,
/// built by scripts/wrap-extra-helpers.sh; the raw value is the bundle's role.
nonisolated enum MenubarWidgetKind: String, CaseIterable, Identifiable {
    case workspaces
    case lights
    case visualizer

    var id: String {
        rawValue
    }

    /// The helper's name, which is also what Thaw's Layout and item lists show.
    /// Must match scripts/assemble-extra-helper.sh.
    var name: String {
        switch self {
        case .workspaces: "Workspaces"
        case .lights: "Mic & Camera"
        case .visualizer: "Visualizer"
        }
    }

    var symbol: String {
        switch self {
        case .workspaces: "rectangle.3.group"
        case .lights: "record.circle"
        case .visualizer: "waveform"
        }
    }
}

/// Names, bundles and files shared with the widget helpers. Must match the helper's copy.
nonisolated enum MenubarWidgetChannel {
    static func bundleIdentifier(_ kind: MenubarWidgetKind, parent: String = ThawMenuBarIdentity.bundleIdentifier) -> String {
        "\(parent).extra.\(kind.rawValue)"
    }

    /// Permanent: the agent keys the item's position on it.
    static func autosaveName(_ kind: MenubarWidgetKind) -> String {
        "Menubar.\(kind.rawValue.capitalized)"
    }

    /// The identifier the layout knows the widget's item by.
    static func itemIdentifier(_ kind: MenubarWidgetKind) -> String {
        MenuBarItemTag.canonicalPersistentIdentifier("\(bundleIdentifier(kind)):\(autosaveName(kind))")
    }

    static func bundleURL(_ kind: MenubarWidgetKind, in app: URL = Bundle.main.bundleURL) -> URL {
        app.appending(path: "Contents/Library/Extras/\(kind.name).app")
    }

    static var folder: URL {
        URL.applicationSupportDirectory.appending(path: ThawMenuBarIdentity.bundleIdentifier).appending(path: "StandIns")
    }

    static func snapshotFile(_ kind: MenubarWidgetKind) -> URL {
        folder.appending(path: "\(kind.rawValue).json")
    }

    static func imageFile(_ kind: MenubarWidgetKind) -> URL {
        folder.appending(path: "\(kind.rawValue).png")
    }

    static func updateName(_ kind: MenubarWidgetKind) -> Notification.Name {
        Notification.Name("\(ThawMenuBarIdentity.bundleIdentifier).extra.\(kind.rawValue).update")
    }

    static var eventName: Notification.Name {
        Notification.Name("\(ThawMenuBarIdentity.bundleIdentifier).extra.widget.event")
    }
}

/// Where a widget first goes in the menu bar.
nonisolated enum MenubarWidgetPlacement {
    /// The section order with item right after anchor (Menubar's own icon),
    /// or first when the anchor isn't in it. An item already there moves.
    static func order(placing item: String, after anchor: String, in order: [String]) -> [String] {
        var placed = order.filter { $0 != item }
        let index = placed.firstIndex(of: anchor).map { $0 + 1 } ?? 0
        placed.insert(item, at: index)
        return placed
    }
}
