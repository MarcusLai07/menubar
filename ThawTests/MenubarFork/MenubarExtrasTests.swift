//
//  MenubarExtrasTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import Thaw

@Suite("Menubar extras: diagnostics and uninstall")
struct MenubarExtrasTests {
    @Test("Only Menubar's and its helpers' crash reports from the last week count, newest first")
    func crashReports() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let day: TimeInterval = 24 * 3600
        let reports = MenubarDiagnostics.crashReports(in: [
            ("Menubar-2026-11-10.ips", now.addingTimeInterval(-2 * day)),
            ("ThawExtraHelper-2026-11-11.ips", now.addingTimeInterval(-1 * day)),
            ("Safari-2026-11-11.ips", now.addingTimeInterval(-1 * day)),
            ("Menubar-2026-10-01.ips", now.addingTimeInterval(-30 * day)),
        ], now: now)

        #expect(reports.map(\.name) == ["ThawExtraHelper-2026-11-11.ips", "Menubar-2026-11-10.ips"])
    }

    @Test("The diagnostics text names each widget's state and the rest")
    func diagnosticsText() {
        let now = Date(timeIntervalSince1970: 1000)
        let text = MenubarDiagnostics(
            version: "3.0.0-beta.6 (abc)",
            widgets: [
                .init(name: "Workspaces", position: "right", isRunning: true, isHidden: false, lastUpdate: now.addingTimeInterval(-4)),
                .init(name: "Mic & Camera", position: "right", isRunning: true, isHidden: true, lastUpdate: nil),
                .init(name: "Other", position: "left", isRunning: false, isHidden: false, lastUpdate: nil),
                .init(name: "Off one", position: nil, isRunning: false, isHidden: false, lastUpdate: nil),
            ],
            desktops: 4,
            desktopsWithShortcuts: 4,
            theme: "Nord",
            makeRoom: true,
            micInUse: false,
            cameraInUse: true,
            crashes: []
        ).text(now: now)

        #expect(text.contains("Workspaces: right, running · updated 4s ago"))
        #expect(text.contains("Mic & Camera: right, running, hidden"))
        #expect(text.contains("Other: on the left"))
        #expect(text.contains("Off one: off"))
        #expect(text.contains("Desktops: 4, with switch shortcuts: 4"))
        #expect(text.contains("Theme: Nord"))
        #expect(text.contains("Camera in use: yes"))
    }

    @Test("Uninstalling trashes the app, its data and every widget's settings, and only Menubar's own shortcuts")
    func uninstallPlan() {
        let home = URL(filePath: "/Users/test")
        let plan = MenubarUninstallPlan.make(
            appURL: URL(filePath: "/Applications/Menubar.app"),
            bundleIdentifier: "com.example.Menubar",
            home: home,
            setUpShortcuts: [3, 1],
            keepsThawLogs: false
        )
        let paths = plan.trash.map(\.path)

        #expect(paths.first == "/Applications/Menubar.app")
        #expect(paths.contains("/Users/test/Library/Application Support/com.example.Menubar"))
        #expect(paths.contains("/Users/test/Library/Preferences/com.example.Menubar.plist"))
        #expect(paths.contains("/Users/test/Library/Preferences/com.example.Menubar.extra.lights.plist"))
        #expect(paths.contains("/Users/test/Library/Logs/Thaw"))
        #expect(plan.preferenceDomains.count == 1 + MenubarWidgetKind.allCases.count)
        #expect(plan.desktopShortcuts == [1, 3])
        #expect(paths.allSatisfy { $0.hasPrefix("/Users/test/") || $0 == "/Applications/Menubar.app" }, "Nothing outside the app and the home folder")
        #expect(plan.summary.last?.contains("desktops 1, 3") == true)
    }

    @Test("Thaw's shared logs stay when Thaw itself is installed, and no shortcuts means no shortcut step")
    func uninstallKeepsShared() {
        let plan = MenubarUninstallPlan.make(
            appURL: URL(filePath: "/Applications/Menubar.app"),
            bundleIdentifier: "com.example.Menubar",
            home: URL(filePath: "/Users/test"),
            setUpShortcuts: [],
            keepsThawLogs: true
        )
        #expect(!plan.trash.map(\.path).contains("/Users/test/Library/Logs/Thaw"))
        #expect(!plan.summary.contains { $0.contains("Switch to Desktop") })
    }
}
