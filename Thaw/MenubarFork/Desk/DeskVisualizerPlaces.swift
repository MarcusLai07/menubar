//
//  DeskVisualizerPlaces.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit

nonisolated extension MenubarVisualizerDeskWidget {
    /// The widget's size on the desktop. Must match the helper's DeskWidgetKind (VisualizerDesk.swift).
    var deskSize: CGSize {
        switch self {
        case .bars: CGSize(width: 520, height: 220)
        case .ring: CGSize(width: 320, height: 320)
        case .wave: CGSize(width: 480, height: 170)
        }
    }

    /// Where the helper first puts it. Must match the helper's DeskWidgetKind.
    func defaultFrame(in area: CGRect) -> CGRect {
        let size = deskSize
        let origin = switch self {
        case .bars: CGPoint(x: area.maxX - size.width - 60, y: area.minY + 60)
        case .ring: CGPoint(x: area.maxX - size.width - 80, y: area.midY - size.height / 2 + 40)
        case .wave: CGPoint(x: area.minX + 60, y: area.minY + 60)
        }
        return CGRect(origin: origin, size: size)
    }
}

/// Where the Visualizer's desktop widgets are, for Settings' map. The
/// helper saves each one's frame in its own settings; a place just chosen
/// in the map counts until the helper has taken it.
@MainActor
enum DeskVisualizerPlaces {
    private static var helperDefaults: UserDefaults? {
        UserDefaults(suiteName: MenubarWidgetChannel.bundleIdentifier(.visualizer))
    }

    static func frame(_ widget: MenubarVisualizerDeskWidget, displays: [DeskDisplay]) -> CGRect {
        let helper = helperDefaults
        if let pending = MenubarVisualizer.places, pending.serial != helper?.integer(forKey: "deskPlacesSerial"),
           let frame = pending.frames[widget.rawValue].map(NSRectFromString), frame.width > 0
        {
            return frame
        }
        // The helper keeps a saved frame only while some display shows part of it.
        if let saved = helper?.string(forKey: "deskFrame.\(widget.rawValue)").map(NSRectFromString),
           saved.width > 0, displays.contains(where: { $0.frame.intersects(saved) })
        {
            return saved
        }
        return widget.defaultFrame(in: displays.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900))
    }

    /// Each widget's frame as the helper has it saved, or as last asked of
    /// it when the helper hasn't taken that yet, as NSStringFromRect writes it.
    static func savedFrames() -> [String: String] {
        let helper = helperDefaults
        var frames: [String: String] = [:]
        for widget in MenubarVisualizerDeskWidget.allCases {
            frames[widget.rawValue] = helper?.string(forKey: "deskFrame.\(widget.rawValue)")
        }
        if let pending = MenubarVisualizer.places, pending.serial != helper?.integer(forKey: "deskPlacesSerial") {
            frames.merge(pending.frames) { $1 }
        }
        return frames
    }
}
