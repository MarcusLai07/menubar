//
//  MenubarAbout.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import SwiftUI
import ThawUI

/// What About says in the Menubar fork, swapped into Thaw's About page line for line.
@MainActor
enum MenubarAbout {
    static let name = "Menubar"
    static let tagline = String(localized: "Based on Thaw, the open source menu bar manager for macOS")
    /// The fork has no bug tracker, and Thaw's would get bugs it didn't
    /// make, so the button copies what a report needs instead.
    static let reportBugTitle = String(localized: "Copy Diagnostics")

    static func reportBug() {
        copyDiagnostics()
    }

    /// Puts the diagnostics on the clipboard, and returns them for showing.
    @discardableResult
    static func copyDiagnostics() -> MenubarDiagnostics {
        let diagnostics = MenubarDiagnosticsReader.read()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(diagnostics.text(), forType: .string)
        return diagnostics
    }
}

/// Stands in for About's update card, which the fork has no use for.
struct MenubarAboutBuildNote: View {
    var body: some View {
        Text("Updates come from your own builds of Menubar, never from Thaw's update feed.")
            .font(.callout)
            .foregroundStyle(ThawInk.supporting)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}
