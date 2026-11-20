//
//  DeskResize.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation

/// The edges of a widget that a drag can move while widgets are being edited.
nonisolated struct DeskEdges: OptionSet, Hashable {
    let rawValue: Int

    static let left = DeskEdges(rawValue: 1 << 0)
    static let right = DeskEdges(rawValue: 1 << 1)
    static let top = DeskEdges(rawValue: 1 << 2)
    static let bottom = DeskEdges(rawValue: 1 << 3)
    static let all: DeskEdges = [.left, .right, .top, .bottom]
}

/// Resizing a widget by dragging its edges and corners, in AppKit's
/// coordinates: y grows upwards, so the top edge is a frame's maxY.
nonisolated enum DeskResize {
    /// How far in from the border a press still grabs an edge, in points.
    static let grip: CGFloat = 12

    /// The edges a press at point grabs, of those allowed: one edge near a
    /// side, two near a corner, none in the middle.
    static func edges(at point: CGPoint, in bounds: CGRect, allowed: DeskEdges, grip: CGFloat = grip) -> DeskEdges {
        var edges: DeskEdges = []
        if point.x <= bounds.minX + grip { edges.insert(.left) }
        if point.x >= bounds.maxX - grip { edges.insert(.right) }
        if point.y <= bounds.minY + grip { edges.insert(.bottom) }
        if point.y >= bounds.maxY - grip { edges.insert(.top) }
        // A box narrower than two grips would grab both sides; the nearer one wins.
        if edges.contains([.left, .right]) {
            edges.remove(point.x - bounds.minX < bounds.maxX - point.x ? .right : .left)
        }
        if edges.contains([.top, .bottom]) {
            edges.remove(point.y - bounds.minY < bounds.maxY - point.y ? .top : .bottom)
        }
        return edges.intersection(allowed)
    }

    /// frame with the grabbed edges dragged by delta, its size kept between
    /// min and max; the edges opposite stay where they were.
    static func resized(_ frame: CGRect, edges: DeskEdges, by delta: CGSize, min: CGSize, max: CGSize) -> CGRect {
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
