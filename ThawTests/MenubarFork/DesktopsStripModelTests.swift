//
//  DesktopsStripModelTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CoreGraphics
import Foundation
import Testing
@testable import Thaw

@Suite("Desktops strip")
struct DesktopsStripModelTests {
    private func window(_ id: CGWindowID, _ bundle: String, title: String = "") -> MacDesktopWindow {
        MacDesktopWindow(windowID: id, bundleIdentifier: bundle, appName: bundle.components(separatedBy: ".").last ?? bundle, title: title)
    }

    /// Two desktops and a full-screen space on the main display, one desktop on the laptop.
    private func sample() -> [MacDesktop] {
        MacDesktopsModel.desktops(
            spaces: [
                MacSpaceRecord(spaceID: 1, displayIdentifier: "main", isFullscreen: false),
                MacSpaceRecord(spaceID: 3, displayIdentifier: "main", isFullscreen: false),
                MacSpaceRecord(spaceID: 7, displayIdentifier: "main", isFullscreen: true),
                MacSpaceRecord(spaceID: 405, displayIdentifier: "laptop", isFullscreen: false),
            ],
            currentSpaceIDs: [1, 405],
            windows: [
                window(10, "com.a", title: "Docs"), window(11, "com.b"), window(12, "com.a"),
                window(20, "com.c"), window(30, "com.video"), window(40, "com.everywhere"),
            ],
            spacesOfWindow: [10: [1], 11: [1], 12: [1], 20: [3], 30: [7], 40: [1, 3, 405]]
        )
    }

    @Test("Desktops are numbered across displays as Mission Control does; full-screen spaces get no number")
    func numbering() {
        let desktops = sample()
        #expect(desktops.map(\.number) == [1, 2, nil, 3])
        #expect(desktops.map(\.isCurrent) == [true, false, false, true])
    }

    @Test("Each desktop lists its own windows' apps once; a window on every desktop belongs to none")
    func apps() {
        let desktops = sample()
        #expect(desktops[0].apps == ["com.a", "com.b"])
        #expect(desktops[0].windows.map(\.windowID) == [10, 11, 12])
        #expect(desktops[1].apps == ["com.c"])
        #expect(desktops[3].apps.isEmpty)
    }

    @Test("Tiles follow the desktops, with a divider between displays and the current ones selected")
    func segments() {
        let segments = DesktopsStripModel.segments(for: sample())
        #expect(segments.map(\.id) == ["1", "2", "fullscreen:7", "divider-laptop", "3"])
        #expect(segments[0].isSelected == true)
        #expect(segments[2].title == nil, "A full-screen space shows just its app")
        #expect(segments[2].icons == ["com.video"])
        #expect(segments[3].isDivider == true)
        #expect(segments[4].isSelected == true)
    }

    @Test("A click anywhere on a desktop's tile switches to it; a full-screen tile brings its app forward")
    func actions() {
        let desktops = sample()
        #expect(DesktopsStripModel.action(forTile: "2", in: desktops) == .switchTo(desktop: 2))
        #expect(DesktopsStripModel.action(forTile: "1", in: desktops) == .switchTo(desktop: 1), "Icons switch too")
        #expect(DesktopsStripModel.action(forTile: "fullscreen:7", in: desktops) == .activate(bundleIdentifier: "com.video"))
        #expect(DesktopsStripModel.action(forTile: "missing", in: desktops) == .none)
    }

    @Test("The menu lists windows by desktop and offers the shortcuts only while some are off")
    func menu() {
        let desktops = sample()
        let withHint = DesktopsStripModel.menu(for: desktops, missingShortcuts: true)
        let without = DesktopsStripModel.menu(for: desktops, missingShortcuts: false)

        #expect(withHint.contains { $0.title?.contains("a: Docs") == true })
        #expect(withHint.compactMap(\.id).contains("setupShortcuts"))
        #expect(!without.compactMap(\.id).contains("setupShortcuts"))
        #expect(without.last?.id == "missionControl")
        #expect(DesktopsStripModel.missingShortcuts(for: desktops, enabled: [1, 2, 3]) == false)
        #expect(DesktopsStripModel.missingShortcuts(for: desktops, enabled: [1, 2]) == true)
    }

    @Test("Only enabled “Switch to Desktop” shortcuts are read, with their key and modifiers")
    func shortcuts() {
        let hotKeys: [String: Any] = [
            "118": ["enabled": true, "value": ["parameters": [65535, 18, 262_144], "type": "standard"]],
            "119": ["enabled": false, "value": ["parameters": [65535, 19, 262_144], "type": "standard"]],
            "120": ["enabled": true, "value": ["parameters": [65535, 20], "type": "standard"]],
            "60": ["enabled": true],
        ]
        let shortcuts = DesktopShortcuts.parse(hotKeys)
        #expect(shortcuts == [1: DesktopShortcuts.Shortcut(keyCode: 18, modifiers: 262_144)])
    }

    @Test("Set-up shortcuts are ⌃⌥⌘ with the number row, adding ⇧ past ten")
    func setUpShortcuts() {
        let ctrlOptCmd: UInt64 = 0x40000 | 0x80000 | 0x100000
        #expect(DesktopShortcuts.setUpShortcut(for: 1) == .init(keyCode: 18, modifiers: ctrlOptCmd))
        #expect(DesktopShortcuts.setUpShortcut(for: 10) == .init(keyCode: 29, modifiers: ctrlOptCmd))
        #expect(DesktopShortcuts.setUpShortcut(for: 11) == .init(keyCode: 18, modifiers: ctrlOptCmd | 0x20000))
        #expect(DesktopShortcuts.setUpShortcut(for: 17) == nil)
    }

    @Test("Setting up fills only desktops without a working shortcut and leaves other hotkeys alone")
    func settingUpMerges() {
        let mine: [String: Any] = ["enabled": true, "value": ["parameters": [65535, 18, 262_144], "type": "standard"]]
        let unrelated: [String: Any] = ["enabled": false]
        let updated = DesktopShortcuts.settingUp([1, 2, 3], in: ["118": mine, "60": unrelated])
        let parsed = DesktopShortcuts.parse(updated)

        #expect(parsed[1] == .init(keyCode: 18, modifiers: 262_144), "The person's own shortcut is kept")
        #expect(parsed[2] == DesktopShortcuts.setUpShortcut(for: 2))
        #expect(parsed[3] == DesktopShortcuts.setUpShortcut(for: 3))
        #expect((updated["60"] as? [String: Any])?["enabled"] as? Bool == false)
    }

    @MainActor
    @Test("Shortcuts written to a preferences domain read back as set up")
    func writesAndReadsBack() {
        let domain = "com.marcuslai.Menubar.tests.hotkeys"
        defer {
            CFPreferencesSetAppValue("AppleSymbolicHotKeys" as CFString, nil, domain as CFString)
            CFPreferencesAppSynchronize(domain as CFString)
        }
        let missing = MacDesktops.setUpShortcuts(for: [1, 2], domain: domain, apply: false)

        #expect(missing.isEmpty)
        #expect(Set(MacDesktops.shortcuts(domain: domain).keys) == [1, 2])
    }

    @Test("A crowded bar folds the icons away, except a full-screen tile's")
    func compact() {
        let compact = DesktopsStripModel.compact(DesktopsStripModel.segments(for: sample()))
        #expect(compact.first?.icons == nil)
        #expect(compact.first { $0.id == "fullscreen:7" }?.icons == ["com.video"])
        #expect(DesktopsStripModel.estimatedWidth(of: compact) < DesktopsStripModel.estimatedWidth(of: DesktopsStripModel.segments(for: sample())))
    }

    @Test("The strip fits when the other items leave room for its full width")
    func fits() {
        #expect(DesktopsStripModel.fitsFull(fullWidth: 100, availableWidth: 500, otherItemsWidth: 400))
        #expect(!DesktopsStripModel.fitsFull(fullWidth: 100, availableWidth: 500, otherItemsWidth: 401))
    }

    @Test("Each display's left-side strip shows its own desktops, or the shared list")
    func perDisplay() {
        let desktops = sample()
        #expect(DesktopsStripModel.desktops(desktops, onDisplay: "laptop").map(\.spaceID) == [405])
        #expect(DesktopsStripModel.desktops(desktops, onDisplay: "main").count == 3)
        let shared = [MacDesktop(spaceID: 1, displayIdentifier: "Main", number: 1, isCurrent: true, apps: [], windows: [])]
        #expect(DesktopsStripModel.desktops(shared, onDisplay: "ANY-UUID").count == 1)
    }

    @Test("A tile click comes back with its id and the icon under it")
    func segmentEvent() {
        #expect(MenubarWidgetEvent.parse(["widget": "workspaces", "kind": "segment", "id": "2", "icon": 1])?.event == .segment(id: "2", icon: 1))
        #expect(MenubarWidgetEvent.parse(["widget": "workspaces", "kind": "segment", "id": "2", "icon": -1])?.event == .segment(id: "2", icon: nil))
    }

    @Test("The first notification in a while reads at once, and a burst after it shares one later read")
    func pacing() {
        var pacing = DesktopsRefreshPacing(window: .milliseconds(300))
        let start = ContinuousClock.now
        #expect(pacing.request(at: start) == .zero)
        pacing.didRead(at: start)
        #expect(pacing.request(at: start + .milliseconds(100)) == .milliseconds(200))
        #expect(pacing.request(at: start + .milliseconds(150)) == nil, "A read is already on its way")
        pacing.didRead(at: start + .milliseconds(300))
        #expect(pacing.request(at: start + .milliseconds(700)) == .zero)
    }

    @Test("A read nobody asked for, such as after setting up shortcuts, lets the next request through")
    func pacingAfterOtherRead() {
        var pacing = DesktopsRefreshPacing(window: .milliseconds(300))
        let start = ContinuousClock.now
        pacing.didRead(at: start)
        #expect(pacing.request(at: start + .milliseconds(50)) == .milliseconds(250))
        pacing.didRead(at: start + .milliseconds(60))
        #expect(pacing.request(at: start + .milliseconds(70)) == .milliseconds(290))
    }
}
