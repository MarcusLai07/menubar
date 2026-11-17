//
//  MenubarWidgetChannelTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import Thaw

/// The widget snapshot and events cross a process boundary, so their shapes
/// are pinned here; the helper package pins the same JSON from its side.
@Suite("Menubar widget channel")
struct MenubarWidgetChannelTests {
    @Test("A snapshot is stored with the short keys the helper reads")
    func snapshotKeys() throws {
        let snapshot = MenubarWidgetSnapshot(
            title: "Work",
            symbol: "moon",
            hasImage: true,
            isTemplate: false,
            toolTip: "Tip",
            menu: [.init(id: "a", title: "A", isChecked: true, isEnabled: false), .separator]
        )
        let data = try JSONEncoder().encode(snapshot)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let menu = try #require(object["menu"] as? [[String: Any]])

        #expect(Set(object.keys) == ["title", "symbol", "image", "template", "toolTip", "menu"])
        #expect(Set(menu[0].keys) == ["id", "title", "checked", "enabled"])
        #expect(menu[1]["separator"] as? Bool == true)
        #expect(try JSONDecoder().decode(MenubarWidgetSnapshot.self, from: data) == snapshot)
    }

    @Test("An empty snapshot decodes, so the app can add fields the helper doesn't know")
    func emptySnapshotDecodes() throws {
        let decoded = try JSONDecoder().decode(MenubarWidgetSnapshot.self, from: Data(#"{"future":1}"#.utf8))
        #expect(decoded == MenubarWidgetSnapshot())
    }

    @Test("Clicks and menu choices parse; malformed ones don't")
    func eventsParse() {
        #expect(MenubarWidgetEvent.parse(["widget": 2, "kind": "click", "x": 0.25, "right": true])?.event
            == .click(x: 0.25, isRightClick: true))
        #expect(MenubarWidgetEvent.parse(["widget": 2, "kind": "click", "x": 7.0])?.event
            == .click(x: 1, isRightClick: false), "x is kept within the item")
        #expect(MenubarWidgetEvent.parse(["widget": 3, "kind": "menu", "id": "remove"])?.widget == 3)
        #expect(MenubarWidgetEvent.parse(["widget": 3, "kind": "menu"]) == nil)
        #expect(MenubarWidgetEvent.parse(["kind": "click"]) == nil)
        #expect(MenubarWidgetEvent.parse(nil) == nil)
    }

    @Test("A feature keeps its widget, a new one gets the lowest free number, and the supply runs out")
    func assignments() throws {
        let first = try #require(MenubarWidgetAssignments.assign("desktops", in: [:], count: 2))
        #expect(first.widget == 1)

        let again = try #require(MenubarWidgetAssignments.assign("desktops", in: first.assignments, count: 2))
        #expect(again.widget == 1)
        #expect(again.assignments == first.assignments)

        let second = try #require(MenubarWidgetAssignments.assign("agents", in: ["desktops": 2], count: 2))
        #expect(second.widget == 1)

        #expect(MenubarWidgetAssignments.assign("lights", in: ["desktops": 1, "agents": 2], count: 2) == nil)
    }

    @Test("A new widget goes right after Menubar's icon, or first without it, and an old place is dropped")
    func placement() {
        #expect(MenubarWidgetAssignments.order(placing: "w", after: "icon", in: ["a", "icon", "b"]) == ["a", "icon", "w", "b"])
        #expect(MenubarWidgetAssignments.order(placing: "w", after: "icon", in: ["a", "b"]) == ["w", "a", "b"])
        #expect(MenubarWidgetAssignments.order(placing: "w", after: "icon", in: ["icon", "a", "w"]) == ["icon", "w", "a"])
    }

    @Test("Bundle and item names follow the helper's naming")
    func names() {
        #expect(MenubarWidgetChannel.bundleIdentifier(widget: 4, parent: "com.example.App") == "com.example.App.extra.widget4")
        #expect(MenubarWidgetChannel.autosaveName(widget: 4) == "Menubar.Widget.4")
        #expect(MenubarWidgetChannel.bundleURL(widget: 4, in: URL(filePath: "/A.app")).path
            == "/A.app/Contents/Library/Extras/Menubar Widget 4.app")
    }
}
