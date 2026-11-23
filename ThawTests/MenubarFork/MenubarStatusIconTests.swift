//
//  MenubarStatusIconTests.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import Testing
@testable import Thaw

@MainActor
@Suite("Menubar status icon")
struct MenubarStatusIconTests {
    private typealias Drawing = MenubarStatusIconDrawing
    private let scale: CGFloat = 2

    /// The icon drawn into pixels at twice its size, top row first.
    private func pixels(lit: Set<Drawing.Wedge>, opening: CGFloat) throws -> NSBitmapImageRep {
        let image = Drawing.image(lit: lit, opening: opening)
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(Drawing.size.width * scale),
            pixelsHigh: Int(Drawing.size.height * scale),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        rep.size = Drawing.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: Drawing.size))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private func color(_ rep: NSBitmapImageRep, at point: CGPoint) throws -> NSColor {
        try #require(rep.colorAt(x: Int(point.x * scale), y: Int(point.y * scale))?.usingColorSpace(.sRGB))
    }

    /// The middle of a wedge, away from the gaps and the centre.
    private func middle(of wedge: Drawing.Wedge) -> CGPoint {
        let (center, _, points) = Drawing.corners()
        let first = points[wedge.rawValue]
        let second = points[(wedge.rawValue + 1) % 5]
        return CGPoint(x: (center.x + first.x + second.x) / 3, y: (center.y + first.y + second.y) / 3)
    }

    @Test("The pentagon fills the icon without leaving it")
    func fitsIcon() {
        let (_, _, points) = Drawing.corners()
        let size = Drawing.size
        let slack = 0.01
        #expect(points.allSatisfy { $0.x >= -slack && $0.x <= size.width + slack && $0.y >= -slack && $0.y <= size.height + slack })
        // It meets the sides or the top and bottom, whichever is tighter, and sits in the middle.
        #expect(abs(points[1].x - size.width) < slack || abs(points[0].y) < slack)
        #expect(abs(points[0].x - size.width / 2) < slack)
        #expect(abs(points[0].y - (size.height - points[2].y)) < slack)
    }

    @Test("The Visualizer's wedge is violet and YouTube Music's red while lit, grey while off")
    func wedgeColours() throws {
        let lit = try pixels(lit: [.visualizer, .encore], opening: 0)
        let violet = try color(lit, at: middle(of: .visualizer))
        #expect(violet.blueComponent > violet.redComponent && violet.redComponent > violet.greenComponent)
        #expect(violet.alphaComponent > 0.9)
        let red = try color(lit, at: middle(of: .encore))
        #expect(red.redComponent > 0.75 && red.greenComponent < 0.45 && red.alphaComponent > 0.9)

        let off = try pixels(lit: [], opening: 0)
        let grey = try color(off, at: middle(of: .visualizer))
        #expect(abs(grey.redComponent - grey.blueComponent) < 0.05)
        #expect(grey.alphaComponent > 0.3 && grey.alphaComponent < 0.6)
        let free = try color(lit, at: middle(of: .third))
        #expect(free.alphaComponent < 0.6)
    }

    @Test("The centre is solid while closed and open while the hidden items show")
    func centreOpens() throws {
        let (center, radius, _) = Drawing.corners()
        // Inside the open centre, midway between two gaps.
        let point = CGPoint(x: center.x, y: center.y + radius * 0.2)
        #expect(try color(pixels(lit: [], opening: 0), at: point).alphaComponent > 0.3)
        #expect(try color(pixels(lit: [], opening: 1), at: point).alphaComponent < 0.05)
    }

    @Test("The opening eases out from start to end")
    func easing() {
        #expect(MenubarStatusIcon.easeOut(0) == 0)
        #expect(MenubarStatusIcon.easeOut(1) == 1)
        #expect(MenubarStatusIcon.easeOut(0.5) > 0.5)
    }

    @Test("Tests keep Thaw's own icon")
    func testsKeepThawIcon() {
        #expect(MenubarStatusIcon.shared.image(revealed: false, showFrame: { _ in }) == nil)
    }
}
