//
//  MacDesktopsModel.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CoreGraphics
import Foundation

/// One macOS desktop or full-screen space, as Mission Control shows it.
nonisolated struct MacDesktop: Equatable {
    var spaceID: UInt64
    var displayIdentifier: String
    /// "Desktop N" in Mission Control, counted across displays; nil for a
    /// full-screen space, which Mission Control names after its app.
    var number: Int?
    var isCurrent: Bool
    /// The apps with windows here, in front-to-back order, each once.
    var apps: [String]
    var windows: [MacDesktopWindow]

    var isFullscreen: Bool {
        number == nil
    }
}

nonisolated struct MacDesktopWindow: Equatable {
    var windowID: CGWindowID
    var bundleIdentifier: String
    var appName: String
    /// Empty without Screen Recording access, which window titles need.
    var title: String
}

/// A space as the window server lists it, reduced to what the model reads.
nonisolated struct MacSpaceRecord: Equatable {
    var spaceID: UInt64
    var displayIdentifier: String
    var isFullscreen: Bool
}

nonisolated enum MacDesktopsModel {
    /// Desktops in the window server's order, numbered as Mission Control
    /// numbers them: desktops count up across displays, full-screen spaces
    /// get no number.
    ///
    /// - Parameters:
    ///   - spaces: Every space, display by display.
    ///   - currentSpaceIDs: The space showing on each display.
    ///   - windows: Ordinary app windows, front to back.
    ///   - spacesOfWindow: The spaces each window is on.
    static func desktops(
        spaces: [MacSpaceRecord],
        currentSpaceIDs: Set<UInt64>,
        windows: [MacDesktopWindow],
        spacesOfWindow: [CGWindowID: [UInt64]]
    ) -> [MacDesktop] {
        var number = 0
        return spaces.map { space in
            var desktopNumber: Int?
            if !space.isFullscreen {
                number += 1
                desktopNumber = number
            }
            // A window on every space (one set to appear on all desktops) isn't anyone's.
            let here = windows.filter { window in
                let spaces = spacesOfWindow[window.windowID] ?? []
                return spaces.count == 1 && spaces[0] == space.spaceID
            }
            var seen = Set<String>()
            return MacDesktop(
                spaceID: space.spaceID,
                displayIdentifier: space.displayIdentifier,
                number: desktopNumber,
                isCurrent: currentSpaceIDs.contains(space.spaceID),
                apps: here.map(\.bundleIdentifier).filter { !$0.isEmpty && seen.insert($0).inserted },
                windows: here
            )
        }
    }
}

/// The "Switch to Desktop N" keyboard shortcuts, which is how the strip
/// switches desktops. macOS keeps them in com.apple.symbolichotkeys as
/// hotkeys 118 to 133 for desktops 1 to 16, off until turned on in Settings.
nonisolated enum DesktopShortcuts {
    struct Shortcut: Equatable {
        var keyCode: UInt16
        /// CGEventFlags raw value; the plist stores the same modifier bits.
        var modifiers: UInt64
    }

    static let firstHotKey = 118
    static let count = 16

    /// Control-Option-Command, the modifiers of the shortcuts Menubar sets up:
    /// a combination apps rarely use, so a browser keeps its own ⌃1, ⌃2.
    static let setUpModifiers: UInt64 = 0x40000 | 0x80000 | 0x100000
    static let shift: UInt64 = 0x20000
    /// Virtual key codes of the number row, 1 to 9 then 0.
    static let numberKeyCodes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29]

    /// The shortcut Menubar gives desktop number: ⌃⌥⌘ with 1…9 and 0 for
    /// desktops 1 to 10, adding ⇧ with 1…6 for desktops 11 to 16.
    static func setUpShortcut(for desktop: Int) -> Shortcut? {
        switch desktop {
        case 1 ... 10:
            Shortcut(keyCode: numberKeyCodes[desktop - 1], modifiers: setUpModifiers)
        case 11 ... count:
            Shortcut(keyCode: numberKeyCodes[desktop - 11], modifiers: setUpModifiers | shift)
        default:
            nil
        }
    }

    /// hotKeys with a shortcut turned on for each desktop that has none. A
    /// desktop the person already gave a working shortcut keeps it, and every
    /// other hotkey is left as it was.
    static func settingUp(_ desktops: [Int], in hotKeys: [String: Any]) -> [String: Any] {
        let enabled = parse(hotKeys)
        var updated = hotKeys
        for desktop in desktops where enabled[desktop] == nil {
            guard let shortcut = setUpShortcut(for: desktop) else { continue }
            // 65535: no character, as macOS stores its own desktop shortcuts.
            updated[String(firstHotKey + desktop - 1)] = [
                "enabled": true,
                "value": [
                    "parameters": [65535, Int(shortcut.keyCode), Int(shortcut.modifiers)],
                    "type": "standard",
                ] as [String: Any],
            ] as [String: Any]
        }
        return updated
    }

    /// The shortcut as it's written in menus, such as "⌃⌥⌘1".
    static func symbols(for shortcut: Shortcut) -> String {
        let modifiers: [(UInt64, String)] = [(0x40000, "⌃"), (0x80000, "⌥"), (0x20000, "⇧"), (0x100000, "⌘")]
        let prefix = modifiers.filter { shortcut.modifiers & $0.0 != 0 }.map(\.1).joined()
        let key = numberKeyCodes.firstIndex(of: shortcut.keyCode).map { String(($0 + 1) % 10) } ?? "key \(shortcut.keyCode)"
        return prefix + key
    }

    /// The enabled shortcuts by desktop number, from the AppleSymbolicHotKeys dictionary.
    static func parse(_ hotKeys: [String: Any]) -> [Int: Shortcut] {
        var shortcuts: [Int: Shortcut] = [:]
        for desktop in 1 ... count {
            guard let entry = hotKeys[String(firstHotKey + desktop - 1)] as? [String: Any],
                  (entry["enabled"] as? NSNumber)?.boolValue == true,
                  let value = entry["value"] as? [String: Any],
                  let parameters = value["parameters"] as? [NSNumber],
                  parameters.count == 3
            else {
                continue
            }
            shortcuts[desktop] = Shortcut(keyCode: parameters[1].uint16Value, modifiers: parameters[2].uint64Value)
        }
        return shortcuts
    }
}
