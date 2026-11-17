//
//  MenubarLeftBarPlacementTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CoreGraphics
import Testing
@testable import Thaw

@Suite("Left-side widgets placement")
struct MenubarLeftBarPlacementTests {
    private typealias Placement = MenubarLeftBarPlacement
    private let laptop = CGRect(x: 0, y: 0, width: 1470, height: 956)

    @Test("The panel sits just after the app menus, full height of the bar")
    func afterMenus() throws {
        let placed = try #require(Placement.place(
            screenFrame: laptop, menuBarHeight: 33, appMenusMaxX: 300, notchMinX: 650, fullWidth: 200, compactWidth: 80
        ))
        #expect(placed.frame == CGRect(x: 300 + Placement.gapAfterMenus, y: 956 - 33, width: 200, height: 33))
        #expect(!placed.compact)
    }

    @Test("Long app menus fold it, then hide it, short of the notch")
    func foldsThenHides() throws {
        let folded = try #require(Placement.place(
            screenFrame: laptop, menuBarHeight: 33, appMenusMaxX: 500, notchMinX: 650, fullWidth: 200, compactWidth: 80
        ))
        #expect(folded.compact)
        #expect(folded.frame.maxX <= 650 - Placement.notchClearance)

        #expect(Placement.place(
            screenFrame: laptop, menuBarHeight: 33, appMenusMaxX: 600, notchMinX: 650, fullWidth: 200, compactWidth: 80
        ) == nil)
    }

    @Test("Without a notch the panel keeps to the left half")
    func noNotch() {
        let monitor = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        #expect(Placement.place(
            screenFrame: monitor, menuBarHeight: 24, appMenusMaxX: 1200, notchMinX: nil, fullWidth: 200, compactWidth: 80
        ) == nil, "Past the middle would reach the right side's items")
        #expect(Placement.place(
            screenFrame: monitor, menuBarHeight: 24, appMenusMaxX: 400, notchMinX: nil, fullWidth: 200, compactWidth: 80
        )?.compact == false)
    }
}
