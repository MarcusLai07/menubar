//
//  MenubarWidgetItemsTests.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation
import MenuBarModel
import Testing
@testable import Thaw

@MainActor
@Suite("Menubar widget items")
struct MenubarWidgetItemsTests {
    private let visualizer = MenubarWidgetChannel.bundleIdentifier(.visualizer)

    /// A scratch store, so the tests neither read nor write the app's own.
    private func defaults(barsOn: Bool?) throws -> UserDefaults {
        let name = "MenubarWidgetItemsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        if let barsOn {
            defaults.set(barsOn, forKey: MenubarVisualizer.enabledKey)
        }
        return defaults
    }

    @Test("The Visualizer runs without its item only while its bars are off")
    func visualizerFollowsBars() throws {
        #expect(try MenubarWidgetItems.runsWithoutItem(visualizer, defaults: defaults(barsOn: nil)))
        #expect(try MenubarWidgetItems.runsWithoutItem(visualizer, defaults: defaults(barsOn: false)))
        #expect(try !MenubarWidgetItems.runsWithoutItem(visualizer, defaults: defaults(barsOn: true)))
        // The lights only hide their item, so a hidden one is still there to show.
        #expect(try !MenubarWidgetItems.runsWithoutItem(MenubarWidgetChannel.bundleIdentifier(.lights), defaults: defaults(barsOn: false)))
    }

    @Test("The key is the Visualizer's own switch")
    func keyMatches() {
        #expect(MenubarWidgetItems.visualizerEnabledKey == MenubarVisualizer.enabledKey)
    }

    @Test("A hidden Visualizer's snapshot goes while its bars are off, though its helper runs")
    func dropsSnapshotWithoutItem() {
        let snapshot = MenuBarItem(
            tag: MenuBarItemTag(namespace: .string(visualizer), title: "Menubar.Visualizer", instanceIndex: 0),
            windowID: 1,
            ownerPID: 0,
            sourcePID: nil,
            bounds: CGRect(x: 100, y: 0, width: 24, height: 24),
            title: "Visualizer",
            isOnScreen: false
        )
        var cache = MenuBarItemCache(displayID: nil)
        cache[.hidden] = [snapshot]
        let kept = cache.retainingRunningOwners(processIDs: [], bundleIdentifiers: [visualizer])[.hidden]
        // Reads the test host's own store, which these tests leave alone.
        let barsOn = UserDefaults.standard.bool(forKey: MenubarVisualizer.enabledKey)
        #expect(kept == (barsOn ? [snapshot] : []))
    }
}
