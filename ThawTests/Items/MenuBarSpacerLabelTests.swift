//
//  MenuBarSpacerLabelTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import Thaw

/// Labels are part of the saved spacer format, so these pin the stored shape
/// and the width rule. They test the model only: the manager creates real
/// status items in the tester's menu bar.
@Suite("Spacer labels")
struct MenuBarSpacerLabelTests {
    @Test("A spacer saved before labels existed loads with no label")
    func legacySpacerDecodes() throws {
        let id = UUID()
        let json = Data(#"[{"id":"\#(id.uuidString)","width":24}]"#.utf8)

        let decoded = try JSONDecoder().decode([MenuBarSpacer].self, from: json)

        #expect(decoded == [MenuBarSpacer(id: id, width: 24)])
        #expect(decoded.first?.label == nil)
    }

    @Test("A label round-trips and is stored as kind and value")
    func labelRoundTrips() throws {
        let label = try #require(MenuBarSpacerLabel(kind: .symbol, value: "moon"))
        let spacer = MenuBarSpacer(width: 24, label: label)

        let data = try JSONEncoder().encode(spacer)
        let decoded = try JSONDecoder().decode(MenuBarSpacer.self, from: data)
        let stored = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let storedLabel = try #require(stored["label"] as? [String: String])

        #expect(decoded == spacer)
        #expect(storedLabel == ["kind": "symbol", "value": "moon"])
    }

    @Test("A blank label is no label, and text is trimmed")
    func blankLabelIsNil() {
        #expect(MenuBarSpacerLabel(kind: .text, value: "") == nil)
        #expect(MenuBarSpacerLabel(kind: .text, value: "   \n") == nil)
        #expect(MenuBarSpacerLabel(kind: .text, value: " Work ")?.value == "Work")
    }

    @Test("The spacer keeps its width unless the label needs more, up to the maximum")
    func displayWidth() throws {
        let label = try #require(MenuBarSpacerLabel(kind: .text, value: "Work"))
        let padding = MenuBarSpacer.labelPadding

        #expect(MenuBarSpacer(width: 40).displayWidth(labelWidth: 100) == 40, "No label, no change")
        #expect(MenuBarSpacer(width: 40, label: label).displayWidth(labelWidth: 20) == 40)
        #expect(MenuBarSpacer(width: 40, label: label).displayWidth(labelWidth: 50) == 50 + 2 * padding)
        #expect(MenuBarSpacer(width: 40, label: label).displayWidth(labelWidth: 0) == 40, "A label that didn't draw")
        #expect(
            MenuBarSpacer(width: 40, label: label).displayWidth(labelWidth: 1000) == MenuBarSpacer.maxWidth
        )
    }
}
