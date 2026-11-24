//
//  DeskLayouts.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit

/// Menubar fork: what a layout of the desktop widgets holds, and how it's
/// saved and brought back, apart from the displays so it can be tested.
///
/// A widget's place names its display, so on a set of displays without that
/// one it falls back to the main display; moving it there would lose its
/// place on the other set. So each set of displays keeps its own layout: at
/// a desk with a 24" monitor, and another with a 27" one, each has the
/// widgets where they were last left there.
enum DeskLayout {
    /// Every layout, by the set of displays it's for (setID).
    static let layoutsKey = "menubarDeskLayouts"
    /// The set of displays the widgets' settings are now for.
    static let displaysKey = "menubarDeskLayoutDisplays"
    /// In a layout, the frames of the Visualizer's desktop widgets, which
    /// its helper keeps in its own settings.
    static let visualizerEntry = "visualizerFrames"

    /// The settings that say where a widget is and how big: each card's
    /// place and size, and the Timeline's display, edge and width.
    static var keys: [String] {
        DeskCardKind.allCases.flatMap { [$0.placeKey, $0.sizeKey] }
            + [MenubarDesk.timelineDisplayKey, MenubarDesk.timelineEdgeKey, MenubarDesk.timelineWidthKey]
    }

    /// What a set of displays is saved under: their UUIDs, sorted, so the
    /// order macOS lists them in doesn't matter. Nil without displays.
    static func setID(of displayIDs: [String]) -> String? {
        let ids = Set(displayIDs).sorted()
        return ids.isEmpty ? nil : ids.joined(separator: ",")
    }

    /// layout, with the widgets' settings as defaults has them now. A
    /// setting that isn't there, such as a size that was reset, is left out.
    static func updating(_ layout: [String: Any], from defaults: UserDefaults) -> [String: Any] {
        var layout = layout
        for key in keys {
            layout[key] = defaults.object(forKey: key)
        }
        return layout
    }

    /// Puts layout's settings in defaults, and removes those it doesn't
    /// have. Only what differs is written, so nothing moves needlessly.
    static func apply(_ layout: [String: Any], to defaults: UserDefaults) {
        for key in keys {
            let value = layout[key]
            guard !same(value, defaults.object(forKey: key)) else { continue }
            if let value {
                defaults.set(value, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
    }

    /// The Visualizer's widgets in layout that a connected display shows
    /// part of, to ask the helper for. All of them, not only those that
    /// differ from what the helper saved, since macOS may have moved a
    /// widget off a display that was unplugged.
    static func visualizerFrames(_ layout: [String: Any], displays: [CGRect]) -> [String: String] {
        guard let frames = layout[visualizerEntry] as? [String: String] else { return [:] }
        return frames.filter { _, frame in
            let rect = NSRectFromString(frame)
            return rect.width > 0 && displays.contains { $0.intersects(rect) }
        }
    }

    static func same(_ first: Any?, _ second: Any?) -> Bool {
        switch (first, second) {
        case (nil, nil): true
        case let (first as NSObject, second as NSObject): first.isEqual(second)
        default: false
        }
    }
}

/// Menubar fork: keeps a layout of the desktop widgets for each set of
/// displays, and brings it back when that set is connected again (DeskLayout).
///
/// The widgets' own settings stay where they are and mean what they did, so
/// the widgets and Settings' map read them as before. This saves them into
/// the layout for the displays as they change, and puts a layout's back in
/// them when the displays change. Main app only.
@MainActor
final class DeskLayouts {
    /// Reads the Visualizer's widgets' frames, and asks its helper to move them.
    struct Visualizer {
        var frames: () -> [String: String]
        var request: ([String: String]) -> Void

        static let helper = Visualizer(
            frames: { DeskVisualizerPlaces.savedFrames() },
            request: { MenubarVisualizer.requestPlaces($0) }
        )
    }

    private let defaults: UserDefaults
    private let visualizer: Visualizer
    /// The set of displays the widgets' settings are now for.
    private(set) var displays: String?
    private var observers: [NSKeyValueObservation] = []

    init(defaults: UserDefaults = .standard, visualizer: Visualizer = .helper) {
        self.defaults = defaults
        self.visualizer = visualizer
    }

    /// Call before the widgets show, so a layout for displays that changed
    /// while Menubar wasn't running is back first.
    func start(displays current: [DeskDisplay]) {
        displays = defaults.string(forKey: DeskLayout.displaysKey)
        displaysChanged(to: current)
        save()
        observers = [
            observe(\.menubarDeskPlaceServiceStatus),
            observe(\.menubarDeskPlaceConnection),
            observe(\.menubarDeskPlaceEncore),
            observe(\.menubarDeskSizeServiceStatus),
            observe(\.menubarDeskSizeConnection),
            observe(\.menubarDeskEncoreSize),
            observe(\.menubarDeskTimelineDisplay),
            observe(\.menubarDeskTimelineEdge),
            observe(\.menubarDeskTimelineWidth),
        ]
    }

    /// Keeps the layout of the displays before, and brings back the one for
    /// these. A set of displays seen for the first time starts from the
    /// layout the widgets had.
    func displaysChanged(to current: [DeskDisplay]) {
        guard let set = DeskLayout.setID(of: current.map(\.id)), set != displays else { return }
        if displays != nil {
            save(includingVisualizer: true)
        }
        displays = set
        defaults.set(set, forKey: DeskLayout.displaysKey)
        guard let layout = layouts[set] else {
            save(includingVisualizer: true)
            return
        }
        DeskLayout.apply(layout, to: defaults)
        let frames = DeskLayout.visualizerFrames(layout, displays: current.map(\.frame))
        if !frames.isEmpty {
            visualizer.request(frames)
        }
    }

    /// Saves the widgets' settings as the layout for the current displays.
    /// The Visualizer's widgets are saved only as the displays change, since
    /// they're in their helper's settings, which this doesn't watch.
    func save(includingVisualizer: Bool = false) {
        guard let displays else { return }
        var all = layouts
        let old = all[displays] ?? [:]
        var layout = DeskLayout.updating(old, from: defaults)
        if includingVisualizer {
            layout[DeskLayout.visualizerEntry] = visualizer.frames()
        }
        guard !NSDictionary(dictionary: old).isEqual(to: layout) else { return }
        all[displays] = layout
        defaults.set(all, forKey: DeskLayout.layoutsKey)
    }

    var layouts: [String: [String: Any]] {
        defaults.dictionary(forKey: DeskLayout.layoutsKey) as? [String: [String: Any]] ?? [:]
    }

    private func observe(_ keyPath: KeyPath<UserDefaults, some Any>) -> NSKeyValueObservation {
        defaults.observe(keyPath) { [weak self] _, _ in
            Task { @MainActor in self?.save() }
        }
    }
}
