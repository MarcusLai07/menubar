//
//  MenubarLeftBarPlacementTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import CoreGraphics
import Testing
@testable import Thaw

@Suite("Left-side widgets placement")
struct MenubarLeftBarPlacementTests {
    private typealias Placement = MenubarLeftBarPlacement
    private let laptop = CGRect(x: 0, y: 0, width: 1470, height: 956)

    @Test("The panel stays at its distance from the left whatever the app menus' length")
    func fixedSpot() throws {
        let monitor = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        for menus: CGFloat in [150, 300, 600] {
            let placed = try #require(Placement.place(
                screenFrame: monitor, menuBarHeight: 30, appMenusMaxX: menus, notchMinX: nil, distance: 640, fullWidth: 110, compactWidth: 40
            ))
            #expect(placed.frame == CGRect(x: 640, y: 1440 - 30, width: 110, height: 30))
            #expect(!placed.compact)
        }
    }

    @Test("It counts from the display's own left edge")
    func secondaryDisplay() throws {
        let left = CGRect(x: -2560, y: 0, width: 2560, height: 1440)
        let placed = try #require(Placement.place(
            screenFrame: left, menuBarHeight: 30, appMenusMaxX: -2200, notchMinX: nil, distance: 640, fullWidth: 110, compactWidth: 40
        ))
        let expected: CGFloat = -1920
        #expect(placed.frame.minX == expected)
    }

    @Test("On a notched display it rests against the notch")
    func againstNotch() throws {
        let placed = try #require(Placement.place(
            screenFrame: laptop, menuBarHeight: 33, appMenusMaxX: 300, notchMinX: 650, distance: 640, fullWidth: 200, compactWidth: 80
        ))
        #expect(placed.frame == CGRect(x: 650 - Placement.notchClearance - 200, y: 956 - 33, width: 200, height: 33))
    }

    @Test("App menus that reach it fold it if that clears them, else hide it")
    func foldsThenHides() throws {
        let folded = try #require(Placement.place(
            screenFrame: laptop, menuBarHeight: 33, appMenusMaxX: 500, notchMinX: 650, distance: 640, fullWidth: 200, compactWidth: 80
        ))
        #expect(folded.compact)
        #expect(folded.frame.maxX == 650 - Placement.notchClearance)

        #expect(Placement.place(
            screenFrame: laptop, menuBarHeight: 33, appMenusMaxX: 600, notchMinX: 650, distance: 640, fullWidth: 200, compactWidth: 80
        ) == nil)
        let monitor = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        #expect(Placement.place(
            screenFrame: monitor, menuBarHeight: 30, appMenusMaxX: 700, notchMinX: nil, distance: 640, fullWidth: 110, compactWidth: 40
        ) == nil, "Folding doesn't move it right of its spot")
    }

    @Test("Without a notch it keeps to the left half")
    func noNotch() throws {
        let monitor = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let placed = try #require(Placement.place(
            screenFrame: monitor, menuBarHeight: 30, appMenusMaxX: 300, notchMinX: nil, distance: 1400, fullWidth: 200, compactWidth: 80
        ))
        #expect(placed.frame.maxX == 1280, "Past the middle would reach the right side's items")
    }

    @Test("Each display keeps its own distance, and one not set yet uses the shared one")
    func distancePerDisplay() {
        let saved = ["WORK-24": 520.0, "HOME-27": 760.0]
        #expect(Placement.distance(forDisplay: "WORK-24", saved: saved, shared: 620) == 520)
        #expect(Placement.distance(forDisplay: "HOME-27", saved: saved, shared: 620) == 760)
        #expect(Placement.distance(forDisplay: "LAPTOP", saved: saved, shared: 620) == 620)
        #expect(Placement.distance(forDisplay: nil, saved: saved, shared: 620) == 620, "A display without a UUID")
        #expect(Placement.distance(forDisplay: "LAPTOP", saved: [:], shared: nil) == Placement.defaultDistance)
    }

    @Test("The panel answers an Accessibility hit test off the main thread, by itself")
    @MainActor
    func hitTestOffMainThread() async {
        let panel = MenubarLeftBarPanel(contentRect: CGRect(x: 0, y: 0, width: 100, height: 30), styleMask: [.borderless], backing: .buffered, defer: true)
        let id = ObjectIdentifier(panel)
        let answeredItself = await Task.detached {
            (panel.accessibilityHitTest(NSPoint(x: 10, y: 10)) as AnyObject?).map(ObjectIdentifier.init) == id
        }.value
        #expect(answeredItself)
    }
}
