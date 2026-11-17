//
//  MenubarWidgetSnapshotTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import ThawExtraHelper

/// The app writes this JSON (pinned again in ThawTests' MenubarWidgetChannelTests).
@Suite("Menubar widget snapshot")
struct MenubarWidgetSnapshotTests {
    @Test("The helper reads the app's keys")
    func readsAppKeys() throws {
        let json = #"""
        {"title":"Work","symbol":"moon","image":true,"template":false,"toolTip":"Tip",
         "menu":[{"id":"a","title":"A","checked":true,"enabled":false},{"separator":true}],"future":1}
        """#
        let snapshot = try JSONDecoder().decode(MenubarWidgetSnapshot.self, from: Data(json.utf8))

        #expect(snapshot.title == "Work")
        #expect(snapshot.hasImage == true)
        #expect(snapshot.isTemplate == false)
        #expect(snapshot.menu?.first == .init(id: "a", title: "A", isChecked: true, isEnabled: false))
        #expect(snapshot.menu?.last?.isSeparator == true)
    }

    @Test("Only Menubar's named widget bundles are widgets")
    func widgetIDs() {
        #expect(MenubarWidgetChannel.widgetID(bundleIdentifier: "com.example.App.extra.workspaces") == "workspaces")
        #expect(MenubarWidgetChannel.widgetID(bundleIdentifier: "com.example.App.extra.lights") == "lights")
        #expect(MenubarWidgetChannel.widgetID(bundleIdentifier: "com.example.App.extra.slot1") == nil)
        #expect(MenubarWidgetChannel.widgetID(bundleIdentifier: "com.example.App") == nil)
        #expect(MenubarWidgetChannel.autosaveName(widget: "workspaces") == "Menubar.Workspaces")
    }
}
