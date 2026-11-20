//
//  DeskResizeTests.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import Thaw

@Suite("Resizing desktop widgets")
struct DeskResizeTests {
    private let bounds = CGRect(x: 0, y: 0, width: 300, height: 200)

    @Test("A press near a side grabs that edge, near a corner both, in the middle none")
    func grabbedEdges() {
        #expect(DeskResize.edges(at: CGPoint(x: 4, y: 100), in: bounds, allowed: .all) == .left)
        #expect(DeskResize.edges(at: CGPoint(x: 296, y: 100), in: bounds, allowed: .all) == .right)
        #expect(DeskResize.edges(at: CGPoint(x: 150, y: 196), in: bounds, allowed: .all) == .top, "y grows upwards")
        #expect(DeskResize.edges(at: CGPoint(x: 296, y: 4), in: bounds, allowed: .all) == [.right, .bottom])
        #expect(DeskResize.edges(at: CGPoint(x: 150, y: 100), in: bounds, allowed: .all).isEmpty)
        #expect(DeskResize.edges(at: CGPoint(x: 4, y: 4), in: bounds, allowed: .right).isEmpty, "Only allowed edges")
        #expect(DeskResize.edges(at: CGPoint(x: 296, y: 4), in: bounds, allowed: .right) == .right)
    }

    @Test("A box narrower than two grips gives the press to the nearer side")
    func narrowBox() {
        let narrow = CGRect(x: 0, y: 0, width: 16, height: 200)
        #expect(DeskResize.edges(at: CGPoint(x: 3, y: 100), in: narrow, allowed: .all) == .left)
        #expect(DeskResize.edges(at: CGPoint(x: 13, y: 100), in: narrow, allowed: .all) == .right)
    }

    @Test("Dragging an edge resizes from it, and the opposite edges stay put")
    func dragging() {
        let frame = CGRect(x: 100, y: 100, width: 300, height: 200)
        let big = CGSize(width: 1000, height: 1000)
        #expect(DeskResize.resized(frame, edges: .right, by: CGSize(width: 50, height: 0), min: .zero, max: big) == CGRect(x: 100, y: 100, width: 350, height: 200))
        #expect(DeskResize.resized(frame, edges: .left, by: CGSize(width: 50, height: 0), min: .zero, max: big) == CGRect(x: 150, y: 100, width: 250, height: 200))
        #expect(DeskResize.resized(frame, edges: .bottom, by: CGSize(width: 0, height: -40), min: .zero, max: big) == CGRect(x: 100, y: 60, width: 300, height: 240), "Dragging the bottom down makes it taller")
        #expect(DeskResize.resized(frame, edges: [.left, .top], by: CGSize(width: -20, height: 30), min: .zero, max: big) == CGRect(x: 80, y: 100, width: 320, height: 230))
    }

    @Test("A drag past the limits stops at them, still anchored on the far edge")
    func limits() {
        let frame = CGRect(x: 100, y: 100, width: 300, height: 200)
        let min = CGSize(width: 260, height: 94)
        let max = CGSize(width: 640, height: 720)
        let shrunk = DeskResize.resized(frame, edges: [.left, .bottom], by: CGSize(width: 500, height: 500), min: min, max: max)
        #expect(shrunk == CGRect(x: 140, y: 206, width: 260, height: 94))
        let grown = DeskResize.resized(frame, edges: .right, by: CGSize(width: 900, height: 0), min: min, max: max)
        #expect(grown.width == 640)
        #expect(grown.minX == 100)
    }
}
