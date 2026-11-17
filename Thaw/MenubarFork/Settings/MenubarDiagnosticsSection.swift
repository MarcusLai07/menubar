//
//  MenubarDiagnosticsSection.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import SwiftUI
import ThawUI

/// Menubar's own diagnostics, under Thaw's logging in Troubleshooting ›
/// Diagnostics: each widget's state, recent crash reports, and a plain-text
/// copy for a bug report.
struct MenubarDiagnosticsSection: View {
    @State private var diagnostics: MenubarDiagnostics?
    @State private var copied = false

    var body: some View {
        ThawSection("Widgets and crashes") {
            if let diagnostics {
                ForEach(diagnostics.widgets, id: \.name) { widget in
                    LabeledContent(widget.name) {
                        Label(MenubarDiagnostics.state(of: widget).capitalizedFirst, systemImage: symbol(for: widget))
                            .foregroundStyle(color(for: widget))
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
                        diagnostics = MenubarAbout.copyDiagnostics()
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
        .task {
            diagnostics = MenubarDiagnosticsReader.read()
        }
    }

    private func symbol(for widget: MenubarDiagnostics.Widget) -> String {
        guard widget.position != nil else { return "minus.circle" }
        return widget.position == "left" || widget.isRunning ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
    }

    private func color(for widget: MenubarDiagnostics.Widget) -> Color {
        guard widget.position != nil else { return .secondary }
        return widget.position == "left" || widget.isRunning ? .green : .orange
    }
}

private extension String {
    var capitalizedFirst: String {
        prefix(1).uppercased() + dropFirst()
    }
}
