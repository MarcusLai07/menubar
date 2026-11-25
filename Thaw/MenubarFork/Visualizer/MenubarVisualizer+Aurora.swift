//
//  MenubarVisualizer+Aurora.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation

/// The Aurora's settings: where it shows, on which displays, and how long
/// the Mac sits untouched before the away screen. Kept with the Visualizer,
/// whose helper draws it and whose snapshot carries them.
extension MenubarVisualizer {
    static let awayKey = "menubarVisualizerAway"
    static let awayMinutesKey = "menubarVisualizerAwayMinutes"
    static let lockScreenKey = "menubarVisualizerLockScreen"
    static let auroraDesktopKey = "menubarVisualizerAuroraDesktop"
    /// The displays the Aurora fills, as DeskDisplay ids separated by commas.
    static let auroraDisplaysKey = "menubarVisualizerAuroraDisplays"
    /// Where 0.8.0 saved its one display; read only while the list is unset.
    static let legacyAuroraDisplayKey = "menubarVisualizerAuroraDisplay"

    /// The Aurora fills the screen when the Mac sits untouched while something plays.
    var isAwayScreenOn: Bool {
        get { bool(Self.awayKey, \.isAwayScreenOn) }
        set { set(newValue, Self.awayKey, \.isAwayScreenOn) }
    }

    /// How long the Mac sits untouched first, one of awayMinuteChoices.
    var awayMinutes: Int {
        get { observed(\.awayMinutes) { MenubarVisualizerModel.awayMinutes(stored: UserDefaults.standard.integer(forKey: Self.awayMinutesKey)) } }
        set { set(newValue, Self.awayMinutesKey, \.awayMinutes) }
    }

    /// The Aurora on the lock screen.
    var isOnLockScreen: Bool {
        get { bool(Self.lockScreenKey, \.isOnLockScreen) }
        set { set(newValue, Self.lockScreenKey, \.isOnLockScreen) }
    }

    /// The Aurora behind the windows.
    var isAuroraOnDesktop: Bool {
        get { bool(Self.auroraDesktopKey, \.isAuroraOnDesktop) }
        set { set(newValue, Self.auroraDesktopKey, \.isAuroraOnDesktop) }
    }

    /// The displays the Aurora fills, chosen in its section or on the map;
    /// empty for the main one.
    var auroraDisplays: [String] {
        get {
            observed(\.auroraDisplays) {
                MenubarAuroraDisplays.read(
                    list: UserDefaults.standard.string(forKey: Self.auroraDisplaysKey),
                    legacy: UserDefaults.standard.string(forKey: Self.legacyAuroraDisplayKey)
                )
            }
        }
        set {
            UserDefaults.standard.removeObject(forKey: Self.legacyAuroraDisplayKey)
            set(MenubarAuroraDisplays.string(newValue), Self.auroraDisplaysKey, \.auroraDisplays)
        }
    }
}
