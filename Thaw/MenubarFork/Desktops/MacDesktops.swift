//
//  MacDesktops.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import MenuBarModel

/// Reads macOS desktops (Spaces) and switches between them.
///
/// macOS has no public API for Spaces. Reading goes through the window
/// server's private calls that Thaw already wraps in Bridging; switching
/// presses the "Switch to Desktop N" shortcut, so macOS does the switch
/// itself, with its usual animation and bookkeeping.
@MainActor
enum MacDesktops {
    /// Windows smaller than this are panels, palettes and the like, not desktops' content.
    private static let minimumWindowSize: CGFloat = 50
    static let keyboardSettingsURL = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")

    // MARK: Reading

    static func read() -> [MacDesktop] {
        let spaces = Bridging.getManagedSpaces().map {
            MacSpaceRecord(
                spaceID: UInt64($0.spaceID),
                displayIdentifier: $0.displayIdentifier,
                isFullscreen: Bridging.isSpaceFullscreen($0.spaceID)
            )
        }
        let current = Set(NSScreen.screens.compactMap { Bridging.getCurrentSpaceID(for: $0.displayID) }.map { UInt64($0) })
        let windows = appWindows()
        var spacesOfWindow: [CGWindowID: [UInt64]] = [:]
        for window in windows {
            spacesOfWindow[window.windowID] = Bridging.getSpaceList(for: window.windowID).map { UInt64($0) }
        }
        return MacDesktopsModel.desktops(
            spaces: spaces,
            currentSpaceIDs: current,
            windows: windows,
            spacesOfWindow: spacesOfWindow
        )
    }

    /// Ordinary app windows on every space, front to back.
    private static func appWindows() -> [MacDesktopWindow] {
        guard let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var apps: [pid_t: NSRunningApplication?] = [:]
        return info.compactMap { entry in
            guard (entry[kCGWindowLayer as String] as? Int) == 0,
                  let windowID = entry[kCGWindowNumber as String] as? CGWindowID,
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  let boundsInfo = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsInfo),
                  bounds.width >= minimumWindowSize, bounds.height >= minimumWindowSize
            else {
                return nil
            }
            let app = apps[pid] ?? NSRunningApplication(processIdentifier: pid)
            apps[pid] = app
            guard let app, app.activationPolicy == .regular, let bundleID = app.bundleIdentifier else {
                return nil
            }
            return MacDesktopWindow(
                windowID: windowID,
                bundleIdentifier: bundleID,
                appName: app.localizedName ?? bundleID,
                title: entry[kCGWindowName as String] as? String ?? ""
            )
        }
    }

    /// The identifier the window server files a display's Spaces under: its UUID.
    static func displayIdentifier(of screen: NSScreen) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(screen.displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    // MARK: Switching

    static let hotKeysDomain = "com.apple.symbolichotkeys"
    private static let hotKeysKey = "AppleSymbolicHotKeys" as CFString
    /// macOS's own tool for applying a keyboard shortcut change without logging out.
    private static let applySettingsTool = URL(
        filePath: "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"
    )

    /// The enabled "Switch to Desktop N" shortcuts, read fresh each time.
    static func shortcuts(domain: String = hotKeysDomain) -> [Int: DesktopShortcuts.Shortcut] {
        DesktopShortcuts.parse(hotKeys(domain: domain))
    }

    private static func hotKeys(domain: String) -> [String: Any] {
        CFPreferencesAppSynchronize(domain as CFString)
        return CFPreferencesCopyAppValue(hotKeysKey, domain as CFString) as? [String: Any] ?? [:]
    }

    /// Turns on a ⌃⌥⌘ shortcut for each of desktops that has none and applies
    /// it straight away. Shortcuts the person set themselves are kept.
    ///
    /// This changes the person's keyboard shortcut settings, so it runs only
    /// from their own click, or with "Set up new desktops" turned on.
    ///
    /// - Returns: The desktops still without a shortcut afterwards.
    @discardableResult
    static func setUpShortcuts(for desktops: [Int], domain: String = hotKeysDomain, apply: Bool = true) -> [Int] {
        let current = hotKeys(domain: domain)
        let updated = DesktopShortcuts.settingUp(desktops, in: current)
        if NSDictionary(dictionary: updated) != NSDictionary(dictionary: current) {
            CFPreferencesSetAppValue(hotKeysKey, updated as CFDictionary, domain as CFString)
            CFPreferencesAppSynchronize(domain as CFString)
            if apply {
                applyShortcutChanges()
            }
        }
        let after = shortcuts(domain: domain)
        return desktops.filter { after[$0] == nil }
    }

    private static func applyShortcutChanges() {
        let process = Process()
        process.executableURL = applySettingsTool
        process.arguments = ["-u"]
        do {
            try process.run()
        } catch {
            DiagLog(category: "MacDesktops").error("Couldn't apply shortcut changes: \(error.localizedDescription)")
        }
    }

    /// Switches to desktop number by pressing its shortcut. Returns false
    /// when that shortcut is off, so the caller can say how to turn it on.
    @discardableResult
    static func switchTo(desktop number: Int) -> Bool {
        guard let shortcut = shortcuts()[number] else {
            return false
        }
        let source = CGEventSource(stateID: .hidSystemState)
        let flags = CGEventFlags(rawValue: shortcut.modifiers)
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: keyDown)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
        return true
    }

    /// Brings an app forward; macOS moves to a desktop where it has a window,
    /// which is also how a full-screen space is reached.
    static func activate(_ bundleIdentifier: String) {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first else {
            return
        }
        app.activate()
    }

    static func openMissionControl() {
        NSWorkspace.shared.openApplication(
            at: URL(filePath: "/System/Applications/Mission Control.app"),
            configuration: NSWorkspace.OpenConfiguration()
        )
    }

    static func openKeyboardSettings() {
        if let url = keyboardSettingsURL {
            NSWorkspace.shared.open(url)
        }
    }
}
