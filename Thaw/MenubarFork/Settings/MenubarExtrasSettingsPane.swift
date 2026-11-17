//
//  MenubarExtrasSettingsPane.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import SwiftUI
import ThawUI

/// Settings › Extras: everything the Menubar fork adds, apart from themes,
/// which sit with the rest of the look in Appearance.
struct MenubarExtrasSettingsPane: View {
    let appearanceManager: MenuBarAppearanceManager

    @Environment(AppState.self) private var appState
    @State private var diagnostics: MenubarDiagnostics?
    @State private var copied = false

    var body: some View {
        ThawForm {
            DesktopsSettingsSection()
            WidgetsSettingsSection()
            ThawSection("Hidden items") {
                MakeRoomToggle()
            }
            ThawSection("Setup") {
                LabeledContent("Welcome") {
                    Button("Show Welcome Again") {
                        MenubarSetup.show(appState: appState)
                    }
                }
                .annotation("The short setup for desktop switching, the lights and a theme.")
            }
            diagnosticsSection
            ThawSection("Uninstall") {
                LabeledContent("Menubar") {
                    Button("Uninstall Menubar…", role: .destructive) {
                        MenubarUninstaller.confirmAndUninstall()
                    }
                }
                .annotation(
                    "Removes Menubar and everything it set up, in one step. You'll see the list first.",
                    more: "Everything goes to the Trash, so it can be put back until you empty it."
                )
            }
        }
        .task {
            diagnostics = MenubarDiagnosticsReader.read()
        }
    }

    private var diagnosticsSection: some View {
        ThawSection("Diagnostics") {
            if let diagnostics {
                ForEach(diagnostics.widgets, id: \.number) { widget in
                    LabeledContent(widget.feature.capitalized) {
                        Label(
                            widget.isRunning ? (widget.isHidden ? "Running, hidden" : "Running") : "Not running",
                            systemImage: widget.isRunning ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(widget.isRunning ? .green : .orange)
                    }
                }
                LabeledContent("Crash reports, last 7 days") {
                    Text(verbatim: "\(diagnostics.crashes.count)")
                        .foregroundStyle(diagnostics.crashes.isEmpty ? Color.secondary : Color.orange)
                }
            }
            LabeledContent("Report") {
                HStack(spacing: 8) {
                    Button(copied ? "Copied" : "Copy Diagnostics") {
                        let fresh = MenubarDiagnosticsReader.read()
                        diagnostics = fresh
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(fresh.text(), forType: .string)
                        copied = true
                    }
                    Button("Show Crash Reports") {
                        NSWorkspace.shared.open(MenubarDiagnosticsReader.crashFolder)
                    }
                    Button("Refresh") {
                        diagnostics = MenubarDiagnosticsReader.read()
                        copied = false
                    }
                }
            }
            .annotation("Copy Diagnostics puts a plain-text summary on the clipboard, for a bug report.")
        }
    }
}
