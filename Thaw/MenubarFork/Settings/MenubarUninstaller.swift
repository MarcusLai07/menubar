//
//  MenubarUninstaller.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import MenuBarModel
import ServiceManagement

/// What a one-step uninstall removes, so it can be shown before anything
/// happens and checked without uninstalling.
nonisolated struct MenubarUninstallPlan: Equatable {
    /// Moved to the Trash, so anything removed by mistake can be put back.
    var trash: [URL]
    /// Preference domains emptied, then their files trashed above.
    var preferenceDomains: [String]
    /// "Switch to Desktop" shortcuts Menubar set up on ⌃⌥⌘, turned off again.
    var desktopShortcuts: [Int]
    var bundleIdentifier: String

    /// The plan for an app at appURL with bundleIdentifier.
    ///
    /// - Parameters:
    ///   - home: The home folder, for tests.
    ///   - setUpShortcuts: The desktop shortcuts on ⌃⌥⌘ now; only these are
    ///     turned off, so a shortcut the person set themselves stays.
    ///   - keepsThawLogs: When Thaw itself is installed it shares
    ///     ~/Library/Logs/Thaw, so the logs stay.
    static func make(
        appURL: URL,
        bundleIdentifier: String,
        home: URL,
        setUpShortcuts: [Int],
        keepsThawLogs: Bool
    ) -> MenubarUninstallPlan {
        let library = home.appending(path: "Library")
        let widgetDomains = MenubarWidgetKind.allCases.map { MenubarWidgetChannel.bundleIdentifier($0, parent: bundleIdentifier) }
        let domains = [bundleIdentifier] + widgetDomains
        var trash = [
            appURL,
            library.appending(path: "Application Support/\(bundleIdentifier)"),
            library.appending(path: "Caches/\(bundleIdentifier)"),
            library.appending(path: "HTTPStorages/\(bundleIdentifier)"),
            library.appending(path: "Saved Application State/\(bundleIdentifier).savedState"),
        ]
        trash += domains.map { library.appending(path: "Preferences/\($0).plist") }
        if !keepsThawLogs {
            trash.append(library.appending(path: "Logs/Thaw"))
        }
        return MenubarUninstallPlan(
            trash: trash,
            preferenceDomains: domains,
            desktopShortcuts: setUpShortcuts.sorted(),
            bundleIdentifier: bundleIdentifier
        )
    }

    /// The person-facing list for the confirmation.
    var summary: [String] {
        var lines = [
            String(localized: "Quit Menubar and its widgets"),
            String(localized: "Stop it opening at login"),
            String(localized: "Reset its Privacy & Security permissions"),
            String(localized: "Move the app, its settings and its caches to the Trash"),
        ]
        if !desktopShortcuts.isEmpty {
            let list = desktopShortcuts.map(String.init).joined(separator: ", ")
            lines.append(String(localized: "Turn off the ⌃⌥⌘ “Switch to Desktop” shortcuts it set up (desktops \(list))"))
        }
        return lines
    }
}

/// Runs the plan. Only from the person's confirmed click in Settings.
@MainActor
enum MenubarUninstaller {
    private static let log = DiagLog(category: "MenubarUninstaller")

    static func currentPlan() -> MenubarUninstallPlan {
        let ours = MacDesktops.shortcuts().filter { desktop, shortcut in
            shortcut == DesktopShortcuts.setUpShortcut(for: desktop)
        }
        return .make(
            appURL: Bundle.main.bundleURL,
            bundleIdentifier: Bundle.main.bundleIdentifier ?? "com.marcuslai.Menubar",
            home: .homeDirectory,
            setUpShortcuts: Array(ours.keys),
            keepsThawLogs: NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.stonerl.Thaw") != nil
        )
    }

    /// Asks first, listing what goes, then uninstalls and quits.
    static func confirmAndUninstall() {
        let plan = currentPlan()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Uninstall Menubar?")
        alert.informativeText = plan.summary.map { "• " + $0 }.joined(separator: "\n")
            + "\n\n" + String(localized: "Everything removed goes to the Trash, so it can be put back until you empty it.")
        alert.addButton(withTitle: String(localized: "Uninstall"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        uninstall(plan)
    }

    private static func uninstall(_ plan: MenubarUninstallPlan) {
        log.notice("Uninstalling")
        for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier?.hasPrefix(plan.bundleIdentifier + ".extra.") == true {
            app.terminate()
        }
        try? SMAppService.mainApp.unregister()
        turnOffShortcuts(plan.desktopShortcuts)
        for domain in plan.preferenceDomains {
            UserDefaults.standard.removePersistentDomain(forName: domain)
            CFPreferencesAppSynchronize(domain as CFString)
        }
        let existing = plan.trash.filter { FileManager.default.fileExists(atPath: $0.path) }
        let log = log
        NSWorkspace.shared.recycle(existing) { _, error in
            if let error {
                log.error("Couldn't move everything to the Trash: \(error.localizedDescription)")
            }
            // The permissions reset needs the bundle identifier only, so it can run after the app is in the Trash.
            let reset = Process()
            reset.executableURL = URL(filePath: "/usr/bin/tccutil")
            reset.arguments = ["reset", "All", plan.bundleIdentifier]
            try? reset.run()
            reset.waitUntilExit()
            Task { @MainActor in NSApp.terminate(nil) }
        }
    }

    /// Turns the ⌃⌥⌘ desktop shortcuts Menubar set up back off, as they were.
    private static func turnOffShortcuts(_ desktops: [Int]) {
        guard !desktops.isEmpty else { return }
        let domain = MacDesktops.hotKeysDomain as CFString
        var hotKeys = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, domain) as? [String: Any] ?? [:]
        for desktop in desktops {
            hotKeys.removeValue(forKey: String(DesktopShortcuts.firstHotKey + desktop - 1))
        }
        CFPreferencesSetAppValue("AppleSymbolicHotKeys" as CFString, hotKeys as CFDictionary, domain)
        CFPreferencesAppSynchronize(domain)
        let apply = Process()
        apply.executableURL = URL(filePath: "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings")
        apply.arguments = ["-u"]
        try? apply.run()
    }
}
