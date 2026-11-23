//
//  VisualizerScreenTests.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import Foundation
import Testing
@testable import ThawExtraHelper

@Suite("Visualizer full-screen Waveform")
struct VisualizerScreenTests {
    private func showsAway(
        isShowing: Bool = false,
        delayMinutes: Int? = 5,
        idleSeconds: TimeInterval,
        isPlaying: Bool = true,
        displayHeldAwake: Bool = false,
        isLocked: Bool = false
    ) -> Bool {
        VisualizerScreenRule.showsAway(
            isShowing: isShowing,
            delayMinutes: delayMinutes,
            idleSeconds: idleSeconds,
            isPlaying: isPlaying,
            displayHeldAwake: displayHeldAwake,
            isLocked: isLocked
        )
    }

    @Test("The away screen starts once the Mac has sat untouched for the chosen minutes while something plays")
    func startsWhenAway() {
        #expect(!showsAway(idleSeconds: 299), "Not yet")
        #expect(showsAway(idleSeconds: 300))
        #expect(!showsAway(idleSeconds: 600, isPlaying: false), "Nothing playing: macOS's own screen saver and display sleep carry on")
        #expect(!showsAway(delayMinutes: nil, idleSeconds: 3600), "Switched off")
        #expect(!showsAway(delayMinutes: 0, idleSeconds: 3600), "Zero minutes reads as off, not as at once")
    }

    @Test("It waits, like macOS's screen saver, while an app keeps the display awake or the Mac is locked")
    func waits() {
        #expect(!showsAway(idleSeconds: 600, displayHeldAwake: true), "A video playing")
        #expect(!showsAway(idleSeconds: 600, isLocked: true))
        #expect(!showsAway(isShowing: true, idleSeconds: 600, isLocked: true), "Locking takes it down")
    }

    @Test("Once up, it stays until a touch, even after the sound stops")
    func staysUntilTouched() {
        #expect(showsAway(isShowing: true, idleSeconds: 900, isPlaying: false))
        #expect(showsAway(isShowing: true, idleSeconds: 900, displayHeldAwake: true))
        #expect(!showsAway(isShowing: true, idleSeconds: 0.1), "A key press or a nudge of the mouse ends it")
        #expect(showsAway(isShowing: true, idleSeconds: VisualizerScreenRule.dismissWithin))
    }

    @Test("Only a long enough wait is due, so the sound isn't asked about every second")
    func due() {
        #expect(!VisualizerScreenRule.isDue(delayMinutes: 1, idleSeconds: 59))
        #expect(VisualizerScreenRule.isDue(delayMinutes: 1, idleSeconds: 60))
        #expect(!VisualizerScreenRule.isDue(delayMinutes: nil, idleSeconds: 1e6))
    }

    @Test("The helper reads the app's keys for the Aurora, and their absence as off on the main display")
    func options() throws {
        let json = #"{"awayMinutes":10,"lockScreen":true,"auroraDisplay":"W270"}"#
        let on = try JSONDecoder().decode(MenubarVisualizerOptions.self, from: Data(json.utf8))
        #expect(on.awayMinutes == 10)
        #expect(on.lockScreen == true)
        #expect(on.auroraDisplay == "W270")

        let older = try JSONDecoder().decode(MenubarVisualizerOptions.self, from: Data(#"{"desktop":["wave"]}"#.utf8))
        #expect(older.awayMinutes == nil)
        #expect(older.lockScreen == nil)
        #expect(older.auroraDisplay == nil)
    }

    @Test("The Aurora fills the chosen display, or the main one when that's gone or none was chosen")
    func chosenDisplay() {
        let displays = ["LAPTOP", "W270"]
        #expect(VisualizerScreenRule.chosenDisplay("W270", in: displays, id: { $0 }) == "W270")
        #expect(VisualizerScreenRule.chosenDisplay("GONE", in: displays, id: { $0 }) == "LAPTOP")
        #expect(VisualizerScreenRule.chosenDisplay(nil, in: displays, id: { $0 }) == "LAPTOP")
        #expect(VisualizerScreenRule.chosenDisplay(nil, in: [String?.none], id: { $0 }) == .some(nil), "A display without a UUID still counts as the main one")
        #expect(VisualizerScreenRule.chosenDisplay("W270", in: [String](), id: { $0 }) == nil)
    }

    @Test("The snapshot's colours pick the full-screen wave's gradient as they do the desktop's")
    @MainActor
    func palette() {
        let options = MenubarVisualizerOptions(desktopColours: "ocean")
        #expect(DeskPalette(options: options, colors: nil) == DeskPalette(hue: 0.58))
        #expect(DeskPalette(options: nil, colors: nil) == DeskPalette(hue: 0.75), "Violet when nothing is chosen")
    }
}
