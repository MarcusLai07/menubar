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
        let json = #"{"awayMinutes":10,"lockScreen":true,"auroraDesktop":true,"auroraDisplays":["W270","LAPTOP"]}"#
        let on = try JSONDecoder().decode(MenubarVisualizerOptions.self, from: Data(json.utf8))
        #expect(on.awayMinutes == 10)
        #expect(on.lockScreen == true)
        #expect(on.auroraDesktop == true)
        #expect(on.auroraDisplays == ["W270", "LAPTOP"])

        let older = try JSONDecoder().decode(MenubarVisualizerOptions.self, from: Data(#"{"desktop":["wave"]}"#.utf8))
        #expect(older.awayMinutes == nil)
        #expect(older.lockScreen == nil)
        #expect(older.auroraDesktop == nil)
        #expect(older.auroraDisplays == nil)
    }

    @Test("The Aurora fills the chosen displays that are connected, or the main one")
    func chosenDisplays() {
        let displays = ["LAPTOP", "W270", "TV"]
        #expect(VisualizerScreenRule.chosenDisplays(["TV", "LAPTOP"], in: displays, id: { $0 }) == ["LAPTOP", "TV"], "In macOS's order")
        #expect(VisualizerScreenRule.chosenDisplays(["GONE", "W270"], in: displays, id: { $0 }) == ["W270"])
        #expect(VisualizerScreenRule.chosenDisplays(["GONE"], in: displays, id: { $0 }) == ["LAPTOP"], "None connected: the main one")
        #expect(VisualizerScreenRule.chosenDisplays(nil, in: displays, id: { $0 }) == ["LAPTOP"])
        #expect(VisualizerScreenRule.chosenDisplays(nil, in: [String?.none], id: { $0 }) == [nil], "A display without a UUID still counts as the main one")
        #expect(VisualizerScreenRule.chosenDisplays(["W270"], in: [String](), id: { $0 }).isEmpty)
    }

    @Test("Behind the windows sits on the wallpaper under the desktop widgets, takes no clicks and rests while covered")
    @MainActor
    func windowKinds() {
        typealias Kind = VisualizerScreenWindow.Kind
        #expect(Kind.desktop.level.rawValue > Int(CGWindowLevelForKey(.desktopWindow)), "Over the wallpaper")
        #expect(Kind.desktop.level < DeskWindow.restingLevel, "Under the Bars, Ring and Waveform")
        #expect(Kind.away.level == .screenSaver && Kind.lockScreen.level == .screenSaver)
        #expect([Kind.desktop, .away, .lockScreen].filter(\.takesClicks) == [.away], "Only the away screen's black takes clicks")
        #expect([Kind.desktop, .away, .lockScreen].filter(\.pausesWhileCovered) == [.desktop])
        #expect(Kind.desktop.fadeFrom == 1 && Kind.away.fadeFrom == 1 && Kind.lockScreen.fadeFrom < 1, "Only the lock screen keeps clear of the clock")
    }

    @Test("The snapshot's colours pick the full-screen wave's gradient as they do the desktop's")
    @MainActor
    func palette() {
        let options = MenubarVisualizerOptions(desktopColours: "ocean")
        #expect(DeskPalette(options: options, colors: nil) == DeskPalette(hue: 0.58))
        #expect(DeskPalette(options: nil, colors: nil) == DeskPalette(hue: 0.75), "Violet when nothing is chosen")
    }

    @Test("The screens are looked at when the away screen is due, not every second")
    func nextCheck() {
        func next(
            showing: Bool = false, minutes: Int? = 5, idle: TimeInterval = 0, lock: Bool = false, locked: Bool = false, asleep: Bool = false
        ) -> TimeInterval? {
            VisualizerScreenRule.nextCheck(
                awayIsShowing: showing, delayMinutes: minutes, idleSeconds: idle, onLockScreen: lock, isLocked: locked, displaysAsleep: asleep
            )
        }
        #expect(next(minutes: nil) == nil, "Neither on: nothing to wait for")
        #expect(next(idle: 60) == 240, "Away after five minutes, one gone: four to wait")
        #expect(next(idle: 400) == VisualizerScreenRule.soundRecheck, "Due already: waits for something to play, slowly")
        #expect(next(showing: true) == 0.2, "Up: a touch ends it at once")
        #expect(next(minutes: nil, lock: true) == 30, "The lock screen has its own notifications, and a slow look besides")
        #expect(next(idle: 290, lock: true) == 10, "Whichever comes first")
    }

    @Test("Nothing is looked at while the displays sleep, and the away screen waits while the Mac is locked")
    func nextCheckWhileAway() {
        #expect(VisualizerScreenRule.nextCheck(awayIsShowing: true, delayMinutes: 5, idleSeconds: 900, onLockScreen: true, displaysAsleep: true) == nil,
                "Waking the displays looks again, even with the away screen up")
        #expect(VisualizerScreenRule.nextCheck(awayIsShowing: false, delayMinutes: 5, idleSeconds: 900, onLockScreen: false, isLocked: true) == nil,
                "Unlocking looks again")
        #expect(VisualizerScreenRule.nextCheck(awayIsShowing: false, delayMinutes: 5, idleSeconds: 900, onLockScreen: true, isLocked: true) == 30,
                "The lock screen still gets its slow look")
    }
}
