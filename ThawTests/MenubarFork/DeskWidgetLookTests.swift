//
//  DeskWidgetLookTests.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import Thaw

@Suite("Desktop widget looks")
struct DeskWidgetLookTests {
    @Test("A look reads back the way it was written")
    func storedForm() {
        let look = DeskWidgetLook(opacity: 0.75, blur: false, accent: "#FF8800")
        #expect(look.stored == "0.75|0|#FF8800")
        #expect(DeskWidgetLook(stored: look.stored) == look)
        #expect(DeskWidgetLook(stored: "1.0|1|") == DeskWidgetLook())
    }

    @Test("Nothing saved, or anything unreadable, is the default look")
    func defaults() {
        #expect(DeskWidgetLook(stored: nil) == DeskWidgetLook(opacity: 1, blur: true, accent: nil))
        #expect(DeskWidgetLook(stored: "garbage") == DeskWidgetLook())
        #expect(DeskWidgetLook(stored: "0.5|1|red").accent == nil, "Only #RRGGBB is a colour")
    }

    @Test("Opacity stays between 30% and fully opaque")
    func opacityRange() {
        #expect(DeskWidgetLook(opacity: 0.05).opacity == 0.3)
        #expect(DeskWidgetLook(stored: "4|1|").opacity == 1)
    }

    @Test("Each widget saves its look under its own key, and offers only what it can show")
    func widgets() {
        #expect(DeskWidgetID.serviceStatus.lookKey == "menubarDeskLookServiceStatus")
        #expect(DeskWidgetID.wave.lookKey == "menubarDeskLookWave")
        #expect(Set(DeskWidgetID.allCases.map(\.lookKey)).count == DeskWidgetID.allCases.count)
        #expect(DeskWidgetID.allCases.filter(\.hasBlur) == [.serviceStatus, .connection])
        #expect(DeskWidgetID.allCases.filter(\.hasAccent) == [.serviceStatus, .connection, .timeline])
        #expect(DeskWidgetID.allCases.compactMap(\.visualizer) == [.bars, .ring, .wave])
    }

    @Test("The Aurora fills a display rather than sitting on the desktop, so it has no size or look")
    func aurora() {
        #expect(DeskWidgetID.allCases.filter { !$0.isOnDesktop } == [.aurora])
        #expect(DeskWidgetID.aurora.visualizer == nil, "Not one of the desktop widgets the helper places")
        #expect(!DeskWidgetID.aurora.hasBlur && !DeskWidgetID.aurora.hasAccent)
    }
}
