//
//  DeskMoveShield.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit

/// Lies over a widget while widgets are being edited: takes every click,
/// drags the window from the middle and resizes it from the edges it allows,
/// and draws a dashed outline with handles so it's clear what each does.
final class DeskMoveShield: NSView {
    var isMovable = true
    var edges: DeskEdges = [] {
        didSet {
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
    }

    var minSize = CGSize.zero
    var maxSize = CGSize(width: 10000, height: 10000)
    /// Draws the dashed outline round the whole widget; without it, only the
    /// grip on each edge it allows (the Timeline, whose strip is mostly clear).
    var showsOutline = true
    /// Called with the window's frame once a resize ends.
    var onResized: ((CGRect) -> Void)?

    /// The grabbed edges, the window's frame and the pointer when the press began.
    private var resizing: (edges: DeskEdges, start: CGRect, mouse: CGPoint)?

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let grabbed = DeskResize.edges(at: convert(event.locationInWindow, from: nil), in: bounds, allowed: edges)
        if !grabbed.isEmpty {
            resizing = (grabbed, window.frame, NSEvent.mouseLocation)
        } else if isMovable {
            window.performDrag(with: event)
        }
    }

    override func mouseDragged(with _: NSEvent) {
        guard let resizing, let window else { return }
        let mouse = NSEvent.mouseLocation
        let delta = CGSize(width: mouse.x - resizing.mouse.x, height: mouse.y - resizing.mouse.y)
        let frame = DeskResize.resized(resizing.start, edges: resizing.edges, by: delta, min: minSize, max: maxSize)
        window.setFrame(frame, display: true)
    }

    override func mouseUp(with _: NSEvent) {
        guard resizing != nil, let window else { return }
        resizing = nil
        onResized?(window.frame)
    }

    override func resetCursorRects() {
        let grip = DeskResize.grip
        var middle = bounds
        if edges.contains(.left) { middle.origin.x += grip; middle.size.width -= grip }
        if edges.contains(.right) { middle.size.width -= grip }
        if edges.contains(.bottom) { middle.origin.y += grip; middle.size.height -= grip }
        if edges.contains(.top) { middle.size.height -= grip }
        if isMovable, !middle.isEmpty {
            addCursorRect(middle, cursor: .openHand)
        }
        for (edge, rect) in gripRects() {
            addCursorRect(rect, cursor: Self.cursor(edge))
        }
    }

    /// The strip along each allowed edge and the square at each allowed
    /// corner, which don't overlap, so each shows one cursor.
    private func gripRects() -> [(DeskEdges, CGRect)] {
        let grip = DeskResize.grip
        let width = bounds.width, height = bounds.height
        let candidates: [(DeskEdges, CGRect)] = [
            (.left, CGRect(x: 0, y: grip, width: grip, height: height - 2 * grip)),
            (.right, CGRect(x: width - grip, y: grip, width: grip, height: height - 2 * grip)),
            (.bottom, CGRect(x: grip, y: 0, width: width - 2 * grip, height: grip)),
            (.top, CGRect(x: grip, y: height - grip, width: width - 2 * grip, height: grip)),
            ([.left, .bottom], CGRect(x: 0, y: 0, width: grip, height: grip)),
            ([.right, .bottom], CGRect(x: width - grip, y: 0, width: grip, height: grip)),
            ([.left, .top], CGRect(x: 0, y: height - grip, width: grip, height: grip)),
            ([.right, .top], CGRect(x: width - grip, y: height - grip, width: grip, height: grip)),
        ]
        return candidates.filter { edges.isSuperset(of: $0.0) && !$0.1.isEmpty }
    }

    private static func cursor(_ edge: DeskEdges) -> NSCursor {
        let position: NSCursor.FrameResizePosition = switch edge {
        case .left: .left
        case .right: .right
        case .top: .top
        case .bottom: .bottom
        case [.left, .top]: .topLeft
        case [.right, .top]: .topRight
        case [.left, .bottom]: .bottomLeft
        default: .bottomRight
        }
        return NSCursor.frameResize(position: position, directions: .all)
    }

    override func draw(_: NSRect) {
        let accent = NSColor.controlAccentColor
        if showsOutline {
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: DeskLook.cornerRadius, yRadius: DeskLook.cornerRadius)
            path.lineWidth = 2
            path.setLineDash([6, 4], count: 2, phase: 0)
            accent.withAlphaComponent(0.9).setStroke()
            path.stroke()
        }
        for (edge, rect) in gripRects() {
            if !showsOutline {
                // A tinted strip: drawn pixels take clicks, clear ones pass to the desktop.
                accent.withAlphaComponent(0.25).setFill()
                rect.fill()
            }
            accent.setFill()
            NSBezierPath(roundedRect: Self.handle(edge, in: rect), xRadius: 3, yRadius: 3).fill()
        }
    }

    /// The handle drawn in a grip: a dot at a corner, a short bar mid-edge.
    private static func handle(_ edge: DeskEdges, in rect: CGRect) -> CGRect {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let size = switch edge {
        case .left, .right: CGSize(width: 5, height: min(28, rect.height))
        case .top, .bottom: CGSize(width: min(28, rect.width), height: 5)
        default: CGSize(width: 8, height: 8)
        }
        return CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }
}
