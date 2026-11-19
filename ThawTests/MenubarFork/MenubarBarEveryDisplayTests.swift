//
//  MenubarBarEveryDisplayTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import Thaw

/// The one switch for the bar on every display, with settings in a throwaway suite.
@MainActor
@Suite("Menubar Bar on every display", .serialized, .scratchDefaults)
struct MenubarBarEveryDisplayTests {
    private let grid = DisplayThawBarConfiguration.defaultConfiguration.withThawBarLayout(.grid)

    private func makeManager() throws -> DisplaySettingsManager {
        try Defaults.set(
            JSONEncoder().encode(["ON": grid.withUseThawBar(true), "OFF": grid]),
            forKey: .displayThawBarConfigurations
        )
        let manager = DisplaySettingsManager()
        manager.knownDisplays = [
            "ON": KnownDisplay(name: "W270 PRO", hasNotch: false),
            "OFF": KnownDisplay(name: "LED MONITOR", hasNotch: false),
            "UNSET": KnownDisplay(name: "Studio", hasNotch: false),
        ]
        return manager
    }

    @Test("On turns the bar on for every known display and for displays connected later")
    func turnsOnEverywhere() throws {
        let manager = try makeManager()
        #expect(!manager.usesThawBarOnEveryDisplay)

        manager.setThawBarOnEveryDisplay(true)

        #expect(manager.usesThawBarOnEveryDisplay)
        #expect(manager.globalConfiguration.useThawBar, "The template new displays start from")
        for uuid in ["ON", "OFF", "UNSET"] {
            #expect(manager.configuration(forUUID: uuid).useThawBar, "\(uuid)")
        }
        #expect(manager.configurations["OFF"] == grid.withUseThawBar(true), "Its other settings stay")
    }

    @Test("Off turns it off everywhere, and one display without it is not every display")
    func turnsOffEverywhere() throws {
        let manager = try makeManager()
        manager.setThawBarOnEveryDisplay(true)
        manager.updateConfiguration(forDisplayUUID: "UNSET") { $0.withUseThawBar(false) }
        #expect(!manager.usesThawBarOnEveryDisplay)

        manager.setThawBarOnEveryDisplay(false)

        #expect(!manager.globalConfiguration.useThawBar)
        #expect(manager.displays.allSatisfy { !manager.configuration(forUUID: $0.id).useThawBar })
        #expect(manager.configurations["ON"] == grid)
    }
}
