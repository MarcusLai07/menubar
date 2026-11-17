//
//  MenubarWidgetSegmentLayoutTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CoreGraphics
import Foundation
import Testing
@testable import ThawExtraHelper

@Suite("Menubar widget tiles")
struct MenubarWidgetSegmentLayoutTests {
    private typealias Layout = MenubarWidgetSegmentLayout

    @Test("Tiles sit side by side, sized by title and icons, with dividers between")
    func layout() {
        let layout = Layout([
            MenubarWidgetSegment(id: "1", title: "1", icons: ["a", "b"]),
            MenubarWidgetSegment(id: "d", isDivider: true),
            MenubarWidgetSegment(id: "2", title: "2"),
        ]) { _ in 10 }

        let firstWidth = Layout.padding + 10 + 2 * (Layout.iconGap + Layout.iconSize) + Layout.padding
        #expect(layout.tiles[0].frame.width == firstWidth)
        #expect(layout.tiles[1].frame.minX == firstWidth + Layout.gap)
        #expect(layout.tiles[2].frame.minX == firstWidth + Layout.gap + Layout.dividerWidth + Layout.gap)
        #expect(layout.width == layout.tiles[2].frame.maxX)
    }

    @Test("A click finds its tile and icon; dividers and gaps aren't hits")
    func hits() {
        let layout = Layout([
            MenubarWidgetSegment(id: "1", title: "1", icons: ["a"]),
            MenubarWidgetSegment(id: "d", isDivider: true),
            MenubarWidgetSegment(id: "2", title: "2"),
        ]) { _ in 10 }
        let icon = layout.tiles[0].iconFrames[0]

        #expect(layout.hit(Layout.padding + 2)?.id == "1")
        #expect(layout.hit(Layout.padding + 2)?.icon == nil, "The title isn't an icon")
        #expect(layout.hit(icon.midX)?.icon == 0)
        #expect(layout.hit(layout.tiles[1].frame.midX) == nil)
        #expect(layout.hit(layout.tiles[2].frame.midX)?.id == "2")
        #expect(layout.hit(layout.width + 5) == nil)
    }

    @Test("A click is placed by the pointer, also on a display mirroring the item")
    func clickPosition() {
        let main = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let laptop = CGRect(x: 2560, y: 0, width: 1470, height: 956)
        let button = CGRect(x: 2005, y: 1415, width: 201, height: 22)

        #expect(Layout.clickX(mouse: CGPoint(x: 2129, y: 1421), buttonFrame: button, buttonScreen: main, mouseScreen: main) == 124)
        #expect(Layout.clickX(mouse: CGPoint(x: 1990, y: 1421), buttonFrame: button, buttonScreen: main, mouseScreen: main) == nil)
        // The laptop shows the item 555 pt from its right edge too: 2560 + 1470 - 555 = 3475.
        #expect(Layout.clickX(mouse: CGPoint(x: 3500, y: 940), buttonFrame: button, buttonScreen: main, mouseScreen: laptop) == 25)
    }

    @Test("The app's tile JSON decodes")
    func decodes() throws {
        let json = #"{"segments":[{"id":"1","title":"1","icons":["com.a"],"selected":true},{"id":"d","divider":true}]}"#
        let snapshot = try JSONDecoder().decode(MenubarWidgetSnapshot.self, from: Data(json.utf8))
        #expect(snapshot.segments?.first?.isSelected == true)
        #expect(snapshot.segments?.last?.isDivider == true)
    }
}
