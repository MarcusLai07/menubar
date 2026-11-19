//
//  MenubarBarEveryDisplay.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation

/// Menubar fork: one switch for the Menubar Bar on every display.
///
/// The bar is set per display, and a display seen for the first time starts from the
/// template, which has it off. Turning it on for every screen meant picking each display
/// in turn, and a monitor plugged in later started with it off again.
extension DisplaySettingsManager {
    /// Whether the bar is on for every known display and for displays connected later.
    var usesThawBarOnEveryDisplay: Bool {
        globalConfiguration.useThawBar && displays.allSatisfy { configuration(forUUID: $0.id).useThawBar }
    }

    /// Turns the bar on or off for every known display, connected or not, and for the
    /// template new displays start from. Each display keeps its other settings.
    func setThawBarOnEveryDisplay(_ isOn: Bool) {
        globalConfiguration = globalConfiguration.withUseThawBar(isOn)
        var updated = configurations
        for display in displays {
            updated[display.id] = configuration(forUUID: display.id).withUseThawBar(isOn)
        }
        if updated != configurations {
            configurations = updated
        }
    }
}
