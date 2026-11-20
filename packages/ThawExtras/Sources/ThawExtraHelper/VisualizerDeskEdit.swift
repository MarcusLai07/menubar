//
//  VisualizerDeskEdit.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit

/// Resizing a desktop widget by its edges and corners, in AppKit's
/// coordinates (y grows upwards). Must match the app's DeskResize.
enum DeskWidgetResize {
    /// How far in from the border a press still grabs an edge, in points.
    static let grip: CGFloat = 12

    struct Edges: OptionSet, Hashable {
        let rawValue: Int

        static let left = Edges(rawValue: 1 << 0)
        static let right = Edges(rawValue: 1 << 1)
        static let top = Edges(rawValue: 1 << 2)
        static let bottom = Edges(rawValue: 1 << 3)
    }

    /// The edges a press at point grabs: one near a side, two near a corner.
    static func edges(at point: CGPoint, in bounds: CGRect) -> Edges {
        var edges: Edges = []
        if point.x <= bounds.minX + grip { edges.insert(.left) }
        if point.x >= bounds.maxX - grip { edges.insert(.right) }
        if point.y <= bounds.minY + grip { edges.insert(.bottom) }
        if point.y >= bounds.maxY - grip { edges.insert(.top) }
        if edges.contains([.left, .right]) {
            edges.remove(point.x - bounds.minX < bounds.maxX - point.x ? .right : .left)
        }
        if edges.contains([.top, .bottom]) {
            edges.remove(point.y - bounds.minY < bounds.maxY - point.y ? .top : .bottom)
        }
        return edges
    }

    /// frame with the grabbed edges dragged by delta, its size kept between
    /// min and max; the edges opposite stay where they were.
    static func resized(_ frame: CGRect, edges: Edges, by delta: CGSize, min: CGSize, max: CGSize) -> CGRect {
        var width = frame.width
        var height = frame.height
        if edges.contains(.right) { width += delta.width }
        if edges.contains(.left) { width -= delta.width }
        if edges.contains(.top) { height += delta.height }
        if edges.contains(.bottom) { height -= delta.height }
        width = Swift.min(Swift.max(width, min.width), max.width)
        height = Swift.min(Swift.max(height, min.height), max.height)
        let x = edges.contains(.left) ? frame.maxX - width : frame.minX
        let y = edges.contains(.bottom) ? frame.maxY - height : frame.minY
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

/// Lies over a desktop widget while widgets are being edited: drags the
/// window from the middle, resizes it from the edges and corners, and draws a
/// dashed outline with handles.
@MainActor
final class DeskWidgetShield: NSView {
    var minSize = CGSize.zero
    var maxSize = CGSize(width: 10000, height: 10000)
    /// Called with the window's frame once a resize ends.
    var onResized: ((CGRect) -> Void)?

    private var resizing: (edges: DeskWidgetResize.Edges, start: CGRect, mouse: CGPoint)?

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let grabbed = DeskWidgetResize.edges(at: convert(event.locationInWindow, from: nil), in: bounds)
        if grabbed.isEmpty {
            window.performDrag(with: event)
        } else {
            resizing = (grabbed, window.frame, NSEvent.mouseLocation)
        }
    }

    override func mouseDragged(with _: NSEvent) {
        guard let resizing, let window else { return }
        let mouse = NSEvent.mouseLocation
        let delta = CGSize(width: mouse.x - resizing.mouse.x, height: mouse.y - resizing.mouse.y)
        window.setFrame(DeskWidgetResize.resized(resizing.start, edges: resizing.edges, by: delta, min: minSize, max: maxSize), display: true)
    }

    override func mouseUp(with _: NSEvent) {
        guard resizing != nil, let window else { return }
        resizing = nil
        onResized?(window.frame)
    }

    override func resetCursorRects() {
        let grip = DeskWidgetResize.grip
        addCursorRect(bounds.insetBy(dx: grip, dy: grip), cursor: .openHand)
        for (position, rect) in grips() {
            addCursorRect(rect, cursor: NSCursor.frameResize(position: position, directions: .all))
        }
    }

    /// Each side's strip and each corner's square, which don't overlap.
    private func grips() -> [(NSCursor.FrameResizePosition, CGRect)] {
        let grip = DeskWidgetResize.grip
        let width = bounds.width, height = bounds.height
        return [
            (.left, CGRect(x: 0, y: grip, width: grip, height: height - 2 * grip)),
            (.right, CGRect(x: width - grip, y: grip, width: grip, height: height - 2 * grip)),
            (.bottom, CGRect(x: grip, y: 0, width: width - 2 * grip, height: grip)),
            (.top, CGRect(x: grip, y: height - grip, width: width - 2 * grip, height: grip)),
            (.bottomLeft, CGRect(x: 0, y: 0, width: grip, height: grip)),
            (.bottomRight, CGRect(x: width - grip, y: 0, width: grip, height: grip)),
            (.topLeft, CGRect(x: 0, y: height - grip, width: grip, height: grip)),
            (.topRight, CGRect(x: width - grip, y: height - grip, width: grip, height: grip)),
        ]
    }

    override func draw(_: NSRect) {
        let accent = NSColor.controlAccentColor
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 14, yRadius: 14)
        outline.lineWidth = 2
        outline.setLineDash([6, 4], count: 2, phase: 0)
        accent.withAlphaComponent(0.9).setStroke()
        outline.stroke()
        accent.setFill()
        for (position, rect) in grips() {
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let size = switch position {
            case .left, .right: CGSize(width: 5, height: min(28, rect.height))
            case .top, .bottom: CGSize(width: min(28, rect.width), height: 5)
            default: CGSize(width: 8, height: 8)
            }
            let handle = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
            NSBezierPath(roundedRect: handle, xRadius: 3, yRadius: 3).fill()
        }
    }
}
