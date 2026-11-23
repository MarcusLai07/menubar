//
//  DeskPlacement.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation

/// Menubar's cards on the desktop.
nonisolated enum DeskCardKind: String, CaseIterable {
    case serviceStatus
    case connection
    case encore

    /// Where the card's place is saved. Named so the key can be observed
    /// across processes, which a key with a dot in it can't.
    var placeKey: String {
        switch self {
        case .serviceStatus: "menubarDeskPlaceServiceStatus"
        case .connection: "menubarDeskPlaceConnection"
        case .encore: "menubarDeskPlaceEncore"
        }
    }

    /// The key 0.4.2 saved the place under, as the top-left corner in global points.
    var legacyPlaceKey: String {
        "menubarDeskPlace.\(rawValue)"
    }

    /// Where the card's size is saved once it's resized, as "width|height".
    /// Encore keeps the key it has always used.
    var sizeKey: String {
        switch self {
        case .serviceStatus: "menubarDeskSizeServiceStatus"
        case .connection: "menubarDeskSizeConnection"
        case .encore: "menubarDeskEncoreSize"
        }
    }

    /// The smallest and largest the card can be resized to. The smallest
    /// still shows the card's title and its first line: Service Status one
    /// service, Connection its verdict, the player its header and controls.
    var minSize: CGSize {
        switch self {
        case .serviceStatus: CGSize(width: 260, height: 94)
        case .connection: CGSize(width: 300, height: 104)
        case .encore: CGSize(width: 380, height: 320)
        }
    }

    var maxSize: CGSize {
        switch self {
        case .serviceStatus: CGSize(width: 640, height: 720)
        case .connection: CGSize(width: 640, height: 400)
        case .encore: CGSize(width: 900, height: 1200)
        }
    }

    /// The card's size from what's saved, within its limits, or fallback
    /// when it was never resized.
    func size(saved: String?, fallback: CGSize) -> CGSize {
        guard let saved = DeskPlacement.size(from: saved) else { return fallback }
        return CGSize(
            width: min(max(saved.width, minSize.width), maxSize.width),
            height: min(max(saved.height, minSize.height), maxSize.height)
        )
    }
}

/// A display as the desktop widgets see it, in global points with the
/// origin at the main display's bottom left, as AppKit has it.
nonisolated struct DeskDisplay: Equatable, Identifiable {
    /// The display's UUID, which stays the same when it's unplugged and plugged back in.
    var id: String
    var name: String
    var frame: CGRect
    /// The frame without the menu bar and the Dock.
    var visibleFrame: CGRect
}

/// Where a card sits: on which display, and its top-left corner measured
/// from that display's top-left corner, downwards. Kept per display, so a
/// card stays put when displays are rearranged, and comes back to its
/// display when that's plugged in again.
nonisolated struct DeskPlace: Equatable {
    var display: String
    var offset: CGPoint

    init(display: String, offset: CGPoint) {
        self.display = display
        self.offset = offset
    }

    /// Reads "display|x|y".
    init?(stored: String?) {
        guard let parts = stored?.split(separator: "|", omittingEmptySubsequences: false), parts.count == 3,
              !parts[0].isEmpty, let x = Double(parts[1]), let y = Double(parts[2])
        else {
            return nil
        }
        self.init(display: String(parts[0]), offset: CGPoint(x: x, y: y))
    }

    var stored: String {
        "\(display)|\(Int(offset.x.rounded()))|\(Int(offset.y.rounded()))"
    }
}

/// Where the desktop widgets go.
nonisolated enum DeskPlacement {
    /// Room left at the right for the desktop icons' column.
    static let iconColumn: CGFloat = 120
    static let margin: CGFloat = 40

    /// A card of size at place. On a display that's no longer connected it
    /// goes to the main one, the first in displays, at the same distance from
    /// the corner. A card that wouldn't fit wholly on its display is pulled
    /// inside it. Nil without displays.
    static func frame(for place: DeskPlace, size: CGSize, displays: [DeskDisplay]) -> CGRect? {
        guard let display = displays.first(where: { $0.id == place.display }) ?? displays.first else { return nil }
        let frame = CGRect(
            x: display.frame.minX + place.offset.x,
            y: display.frame.maxY - place.offset.y - size.height,
            width: size.width,
            height: size.height
        )
        if display.id == place.display, display.frame.contains(frame) {
            return frame
        }
        return clamp(frame, into: display.visibleFrame)
    }

    /// The place of a card at frame: on the display that shows most of it,
    /// or the nearest one when none does.
    static func place(of frame: CGRect, displays: [DeskDisplay]) -> DeskPlace? {
        guard let display = display(for: frame, in: displays) else { return nil }
        return DeskPlace(display: display.id, offset: CGPoint(x: frame.minX - display.frame.minX, y: display.frame.maxY - frame.maxY))
    }

    static func display(for frame: CGRect, in displays: [DeskDisplay]) -> DeskDisplay? {
        let area = { (display: DeskDisplay) -> CGFloat in
            let overlap = display.frame.intersection(frame)
            return overlap.isNull ? 0 : overlap.width * overlap.height
        }
        if let best = displays.max(by: { area($0) < area($1) }), area(best) > 0 {
            return best
        }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        return displays.min { distance(center, to: $0.frame) < distance(center, to: $1.frame) }
    }

    private static func distance(_ point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return (dx * dx + dy * dy).squareRoot()
    }

    /// frame moved the least distance to lie inside area, or pinned to its
    /// top left when it's bigger.
    static func clamp(_ frame: CGRect, into area: CGRect) -> CGRect {
        var result = frame
        result.origin.x = min(max(frame.minX, area.minX), max(area.maxX - frame.width, area.minX))
        result.origin.y = max(min(frame.minY, area.maxY - frame.height), min(area.minY, area.maxY - frame.height))
        return result
    }

    /// Where each card first appears: the top right of the main display, clear
    /// of the desktop icons, with Connection below Service Status.
    static func defaultFrame(_ kind: DeskCardKind, size: CGSize, in area: CGRect) -> CGRect {
        let x = area.maxX - size.width - iconColumn
        let top = switch kind {
        case .serviceStatus: area.maxY - margin
        case .connection: area.maxY - margin - 260
        case .encore: area.maxY - margin
        }
        return CGRect(x: x, y: top - size.height, width: size.width, height: size.height)
    }

    /// A card's frame from what's saved: its place, else the top-left corner
    /// 0.4.2 saved in global points, else the default.
    static func cardFrame(_ kind: DeskCardKind, place: String?, legacy: String?, size: CGSize, displays: [DeskDisplay]) -> CGRect {
        if let place = DeskPlace(stored: place), let frame = frame(for: place, size: size, displays: displays) {
            return frame
        }
        if let topLeft = point(from: legacy) {
            let frame = CGRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height)
            if displays.contains(where: { $0.frame.intersects(frame) }) {
                return frame
            }
        }
        let area = displays.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        return defaultFrame(kind, size: size, in: area)
    }

    /// A strip down one edge of area, the full height of it.
    static func edgeFrame(_ edge: TimelineEdge, width: CGFloat, in area: CGRect) -> CGRect {
        let x = edge == .left ? area.minX : area.maxX - width
        return CGRect(x: x, y: area.minY, width: width, height: area.height)
    }

    /// The display the timeline is set to, or the main display when it's
    /// not connected or none is set.
    static func timelineDisplay(_ id: String?, in displays: [DeskDisplay]) -> DeskDisplay? {
        displays.first { $0.id == id } ?? displays.first
    }

    /// The displays the Aurora fills, in the order macOS lists them: those
    /// chosen that are connected, or the main display when none is. The
    /// Visualizer's helper picks them by the same rule.
    static func auroraDisplays(_ ids: [String], in displays: [DeskDisplay]) -> [DeskDisplay] {
        let chosen = displays.filter { ids.contains($0.id) }
        return chosen.isEmpty ? Array(displays.prefix(1)) : chosen
    }

    /// The Aurora's marker on the map: a band across the top of the display
    /// it fills, under the menu bar, leaving the widgets below it in view.
    static func auroraFrame(in display: DeskDisplay) -> CGRect {
        let area = display.visibleFrame
        let size = CGSize(width: (area.width * 0.36).rounded(), height: (display.frame.height * 0.11).rounded())
        let gap = (display.frame.height * 0.03).rounded()
        return CGRect(x: (area.midX - size.width / 2).rounded(), y: area.maxY - gap - size.height, width: size.width, height: size.height)
    }

    /// Where a timeline dropped at point goes: the display under it (or the
    /// nearest), on whichever edge is closer.
    static func timelineDrop(at point: CGPoint, displays: [DeskDisplay]) -> (display: String, edge: TimelineEdge)? {
        guard let display = self.display(for: CGRect(origin: point, size: .zero).insetBy(dx: -0.5, dy: -0.5), in: displays) else { return nil }
        return (display.id, point.x < display.frame.midX ? .left : .right)
    }

    /// Reads a size saved as "width|height".
    static func size(from string: String?) -> CGSize? {
        guard let parts = string?.split(separator: "|"), parts.count == 2,
              let width = Double(parts[0]), let height = Double(parts[1]), width > 0, height > 0
        else {
            return nil
        }
        return CGSize(width: width, height: height)
    }

    /// A size as it's saved, in whole points.
    static func stored(_ size: CGSize) -> String {
        "\(Int(size.width.rounded()))|\(Int(size.height.rounded()))"
    }

    static func point(from string: String?) -> CGPoint? {
        guard let parts = string?.split(separator: ","), parts.count == 2,
              let x = Double(parts[0]), let y = Double(parts[1])
        else {
            return nil
        }
        return CGPoint(x: x, y: y)
    }
}

/// Fits the displays' arrangement into the Settings map and converts
/// between the map, with its origin at the top left, and global points.
nonisolated struct DeskMapLayout: Equatable {
    /// The displays' frames together.
    var union: CGRect
    var scale: CGFloat
    /// Space kept around the drawing, in map points.
    var inset: CGFloat

    init(displays: [CGRect], fitting size: CGSize, inset: CGFloat = 12) {
        let union = displays.reduce(CGRect.null) { $0.union($1) }
        self.union = union.isNull ? CGRect(x: 0, y: 0, width: 1, height: 1) : union
        self.inset = inset
        let room = CGSize(width: max(size.width - inset * 2, 1), height: max(size.height - inset * 2, 1))
        scale = min(room.width / self.union.width, room.height / self.union.height)
    }

    /// The map's own size, which may be shorter than the room given.
    var size: CGSize {
        CGSize(width: union.width * scale + inset * 2, height: union.height * scale + inset * 2)
    }

    func mapRect(_ global: CGRect) -> CGRect {
        CGRect(
            x: inset + (global.minX - union.minX) * scale,
            y: inset + (union.maxY - global.maxY) * scale,
            width: global.width * scale,
            height: global.height * scale
        )
    }

    func globalPoint(_ map: CGPoint) -> CGPoint {
        CGPoint(x: union.minX + (map.x - inset) / scale, y: union.maxY - (map.y - inset) / scale)
    }

    /// The global frame of something of globalSize whose top-left corner is at map.
    func globalRect(topLeft map: CGPoint, size globalSize: CGSize) -> CGRect {
        let topLeft = globalPoint(map)
        return CGRect(x: topLeft.x, y: topLeft.y - globalSize.height, width: globalSize.width, height: globalSize.height)
    }
}
