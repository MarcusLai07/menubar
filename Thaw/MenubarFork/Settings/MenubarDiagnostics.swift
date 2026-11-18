//
//  MenubarDiagnostics.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit

/// A snapshot of how the Menubar fork's parts are doing, to read in
/// Settings or copy into a bug report.
nonisolated struct MenubarDiagnostics: Equatable {
    struct Widget: Equatable {
        var name: String
        /// "right", "left", or nil when the widget is off.
        var position: String?
        /// Whether the right side's helper is running.
        var isRunning: Bool
        var isHidden: Bool
        /// When the app last wrote what the helper shows.
        var lastUpdate: Date?
    }

    struct CrashReport: Equatable {
        var name: String
        var date: Date
    }

    var version: String
    var widgets: [Widget]
    var desktops: Int
    var desktopsWithShortcuts: Int
    var theme: String?
    var makeRoom: Bool
    var micInUse: Bool
    var cameraInUse: Bool
    var crashes: [CrashReport]
    /// Why the left side's panel last showed or hid, per display.
    var leftSide: [String] = []

    /// Crash reports are kept this long in the list.
    static let crashWindow: TimeInterval = 7 * 24 * 3600

    /// Everything as plain text, for the clipboard.
    func text(now: Date = Date()) -> String {
        var lines = ["Menubar \(version)", ""]
        lines.append("Widgets:")
        for widget in widgets {
            lines.append("  \(widget.name): \(Self.state(of: widget, now: now))")
        }
        lines.append("")
        lines.append("Desktops: \(desktops), with switch shortcuts: \(desktopsWithShortcuts)")
        lines.append("Theme: \(theme ?? "none")")
        lines.append("Make room: \(makeRoom ? "on" : "off")")
        lines.append("Microphone in use: \(micInUse ? "yes" : "no") · Camera in use: \(cameraInUse ? "yes" : "no")")
        if !leftSide.isEmpty {
            lines.append("Left side:")
            lines += leftSide.map { "  \($0)" }
        }
        lines.append("")
        lines.append("Crash reports in the last 7 days: \(crashes.count)")
        lines += crashes.map { "  \($0.name)" }
        return lines.joined(separator: "\n")
    }

    /// A widget's state in a few words.
    static func state(of widget: Widget, now: Date = Date()) -> String {
        switch widget.position {
        case nil:
            return "off"
        case "left":
            return "on the left"
        default:
            let state = widget.isRunning ? (widget.isHidden ? "running, hidden" : "running") : "not running"
            let updated = widget.lastUpdate.map { " · updated \(Int(now.timeIntervalSince($0)))s ago" } ?? ""
            return "right, \(state)\(updated)"
        }
    }

    /// Crash reports from Menubar or its helpers, newest first.
    static func crashReports(in names: [(name: String, date: Date)], now: Date = Date()) -> [CrashReport] {
        names
            .filter { ($0.name.hasPrefix("Menubar") || $0.name.hasPrefix("ThawExtraHelper")) && now.timeIntervalSince($0.date) < crashWindow }
            .sorted { $0.date > $1.date }
            .map { CrashReport(name: $0.name, date: $0.date) }
    }
}

/// Gathers the diagnostics from the running app.
@MainActor
enum MenubarDiagnosticsReader {
    static let crashFolder = URL.homeDirectory.appending(path: "Library/Logs/DiagnosticReports")

    static func read() -> MenubarDiagnostics {
        let info = Bundle.main.infoDictionary
        let thaw = "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["GitCommitSHA"] as? String ?? "?"))"
        let kind = MenubarUpdateChannel.isReleaseBuild ? "release" : "local build"
        let version = MenubarUpdateChannel.currentVersion.map { "\($0) \(kind), Thaw \(thaw)" } ?? thaw
        let positions: [MenubarWidgetKind: MenubarWidgetPosition?] = [
            .workspaces: MenubarFork.desktops.isEnabled ? MenubarFork.desktops.position : nil,
            .lights: MenubarFork.lights.isEnabled ? MenubarFork.lights.position : nil,
            .visualizer: MenubarFork.visualizer.isEnabled ? .right : nil,
        ]
        let widgets = MenubarWidgetKind.allCases.map { kind in
            let bundle = MenubarWidgetChannel.bundleIdentifier(kind)
            let file = MenubarWidgetChannel.snapshotFile(kind)
            let snapshot = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(MenubarWidgetSnapshot.self, from: $0) }
            return MenubarDiagnostics.Widget(
                name: kind.name,
                position: positions[kind]??.rawValue,
                isRunning: NSRunningApplication.runningApplications(withBundleIdentifier: bundle).contains { !$0.isTerminated },
                isHidden: snapshot?.isHidden == true,
                lastUpdate: (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            )
        }
        let desktops = MenubarFork.desktops
        let files = (try? FileManager.default.contentsOfDirectory(at: crashFolder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let names = files.compactMap { url -> (name: String, date: Date)? in
            guard let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { return nil }
            return (url.lastPathComponent, date)
        }
        return MenubarDiagnostics(
            version: version,
            widgets: widgets,
            desktops: desktops.desktopNumbers.count,
            desktopsWithShortcuts: desktops.desktopNumbers.filter { desktops.enabledShortcuts.contains($0) }.count,
            theme: UserDefaults.standard.string(forKey: MenubarThemes.currentThemeKey),
            makeRoom: UserDefaults.standard.bool(forKey: MakeRoom.enabledKey),
            micInUse: DeviceUse.isMicrophoneInUse(),
            cameraInUse: DeviceUse.isCameraInUse(),
            crashes: MenubarDiagnostics.crashReports(in: names),
            leftSide: MenubarFork.leftBar.decisionLines
        )
    }
}
