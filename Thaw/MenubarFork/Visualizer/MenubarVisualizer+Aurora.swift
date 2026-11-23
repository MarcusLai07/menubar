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
        get {
            access(keyPath: \.isAwayScreenOn)
            return UserDefaults.standard.bool(forKey: Self.awayKey)
        }
        set {
            withMutation(keyPath: \.isAwayScreenOn) {
                UserDefaults.standard.set(newValue, forKey: Self.awayKey)
            }
            applyState()
        }
    }

    /// How long the Mac sits untouched first, one of awayMinuteChoices.
    var awayMinutes: Int {
        get {
            access(keyPath: \.awayMinutes)
            return MenubarVisualizerModel.awayMinutes(stored: UserDefaults.standard.integer(forKey: Self.awayMinutesKey))
        }
        set {
            withMutation(keyPath: \.awayMinutes) {
                UserDefaults.standard.set(newValue, forKey: Self.awayMinutesKey)
            }
            applyState()
        }
    }

    /// The Aurora on the lock screen.
    var isOnLockScreen: Bool {
        get {
            access(keyPath: \.isOnLockScreen)
            return UserDefaults.standard.bool(forKey: Self.lockScreenKey)
        }
        set {
            withMutation(keyPath: \.isOnLockScreen) {
                UserDefaults.standard.set(newValue, forKey: Self.lockScreenKey)
            }
            applyState()
        }
    }

    /// The Aurora behind the windows.
    var isAuroraOnDesktop: Bool {
        get {
            access(keyPath: \.isAuroraOnDesktop)
            return UserDefaults.standard.bool(forKey: Self.auroraDesktopKey)
        }
        set {
            withMutation(keyPath: \.isAuroraOnDesktop) {
                UserDefaults.standard.set(newValue, forKey: Self.auroraDesktopKey)
            }
            applyState()
        }
    }

    /// The displays the Aurora fills, chosen in its section or on the map;
    /// empty for the main one.
    var auroraDisplays: [String] {
        get {
            access(keyPath: \.auroraDisplays)
            return MenubarAuroraDisplays.read(
                list: UserDefaults.standard.string(forKey: Self.auroraDisplaysKey),
                legacy: UserDefaults.standard.string(forKey: Self.legacyAuroraDisplayKey)
            )
        }
        set {
            withMutation(keyPath: \.auroraDisplays) {
                UserDefaults.standard.set(MenubarAuroraDisplays.string(newValue), forKey: Self.auroraDisplaysKey)
                UserDefaults.standard.removeObject(forKey: Self.legacyAuroraDisplayKey)
            }
            applyState()
        }
    }
}

extension UserDefaults {
    // By key path, so changes made in the Settings process can be observed.
    @objc dynamic var menubarVisualizerAway: Bool {
        bool(forKey: MenubarVisualizer.awayKey)
    }

    @objc dynamic var menubarVisualizerAwayMinutes: Int {
        integer(forKey: MenubarVisualizer.awayMinutesKey)
    }

    @objc dynamic var menubarVisualizerLockScreen: Bool {
        bool(forKey: MenubarVisualizer.lockScreenKey)
    }

    @objc dynamic var menubarVisualizerAuroraDesktop: Bool {
        bool(forKey: MenubarVisualizer.auroraDesktopKey)
    }

    @objc dynamic var menubarVisualizerAuroraDisplays: String? {
        string(forKey: MenubarVisualizer.auroraDisplaysKey)
    }
}
