//
//  MakeRoomPlanTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CoreGraphics
import Testing
@testable import Thaw

@Suite("Make room plan")
struct MakeRoomPlanTests {
    private func item(_ bundle: String, _ title: String, width: CGFloat, x: CGFloat) -> MakeRoomCandidate {
        MakeRoomCandidate(bundle: bundle, identifier: "\(bundle):\(title)", width: width, minX: x)
    }

    private let keepNothing: (String) -> Bool = { _ in false }

    @Test("Nothing short, nothing concealed")
    func nothingShort() {
        let plan = MakeRoomPlan.identifiersToConceal(
            shortfall: 0, candidates: [item("a", "1", width: 30, x: 0)], keeping: keepNothing
        )
        #expect(plan == [])
    }

    @Test("Leftmost apps go first, until the shortfall and margin are covered")
    func leftmostFirst() {
        let candidates = [
            item("right", "1", width: 40, x: 300),
            item("left", "1", width: 30, x: 100),
            item("middle", "1", width: 30, x: 200),
        ]
        let plan = MakeRoomPlan.identifiersToConceal(shortfall: 40, candidates: candidates, keeping: keepNothing)
        #expect(plan == ["left:1", "middle:1"], "30 + 30 covers 40 + the 8 pt margin")
    }

    @Test("An app's items go together, and count together")
    func wholeApps() {
        let candidates = [
            item("a", "1", width: 20, x: 100),
            item("b", "1", width: 50, x: 150),
            item("a", "2", width: 20, x: 300),
        ]
        let plan = MakeRoomPlan.identifiersToConceal(shortfall: 30, candidates: candidates, keeping: keepNothing)
        #expect(plan == ["a:1", "a:2"])
    }

    @Test("When the apps allowed to go can't free enough, nothing is concealed")
    func notEnough() {
        let candidates = [item("a", "1", width: 20, x: 100), item("kept", "1", width: 200, x: 0)]
        let plan = MakeRoomPlan.identifiersToConceal(shortfall: 30, candidates: candidates) { $0 == "kept" }
        #expect(plan == nil)
    }

    @Test("Apple's items, this app and its parts, and apps being revealed always stay")
    func keptBundles() {
        let keeps = MakeRoomPlan.keptBundles(appBundle: "com.example.App", revealedBundles: ["com.other.Shown"])
        #expect(keeps("com.apple.MenuBarAgent"))
        #expect(keeps("com.example.App"))
        #expect(keeps("com.example.App.extra.widget1"))
        #expect(keeps("com.other.Shown"))
        #expect(!keeps("com.example.AppOther"))
        #expect(!keeps("com.third.Party"))
    }

    @Test("Revealed items count at least a nominal width, since concealed ones measure a sliver")
    func shortfall() {
        let short = MakeRoomPlan.shortfall(
            revealedWidths: [2, 40], shownWidths: [30, 30], availableWidth: 100, nominalItemWidth: 24
        )
        let expected: CGFloat = 24 + 40 + 60 - 100 // the 2 pt sliver counts as 24
        #expect(short == expected)
    }
}
