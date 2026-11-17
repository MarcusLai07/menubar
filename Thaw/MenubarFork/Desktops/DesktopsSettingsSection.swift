//
//  DesktopsSettingsSection.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import SwiftUI
import ThawUI

/// The desktops strip's switch, and whether its desktops can be switched to.
/// Shown in General.
struct DesktopsSettingsSection: View {
    @Bindable private var strip = MenubarFork.desktops

    var body: some View {
        ThawSection("Desktops") {
            Toggle("Show desktops in the menu bar", isOn: $strip.isEnabled)
                .annotation(
                    "Your desktops as tiles with their apps, like Mission Control. Click a tile to switch to that desktop, or right-click to pick any window.",
                    more: "Switching presses macOS's “Switch to Desktop” keyboard shortcuts. Menubar can set them up on ⌃⌥⌘ plus a number, which apps rarely use."
                )
            if strip.isEnabled {
                LabeledContent("Switching") {
                    HStack(spacing: 8) {
                        Text(shortcutsText)
                            .foregroundStyle(.secondary)
                        if strip.isMissingShortcuts {
                            Button("Set Up Shortcuts") {
                                strip.setUpShortcuts()
                            }
                            .help("Turns on “Switch to Desktop” for each desktop without it, on ⌃⌥⌘ plus its number. Shortcuts you set yourself are kept.")
                        }
                        Button("Check Again") {
                            strip.refresh()
                        }
                    }
                }
                Toggle("Set up new desktops automatically", isOn: $strip.setsUpNewDesktops)
                    .annotation("When you add a desktop, Menubar turns on its “Switch to Desktop” shortcut on ⌃⌥⌘ plus its number.")
            }
        }
        .task {
            strip.refresh()
        }
    }

    private var shortcutsText: String {
        let missing = strip.desktopNumbers.filter { !strip.enabledShortcuts.contains($0) }
        if strip.desktopNumbers.isEmpty {
            return String(localized: "No desktops found")
        }
        if missing.isEmpty {
            return String(localized: "Ready for all \(strip.desktopNumbers.count) desktops")
        }
        let list = missing.map(String.init).joined(separator: ", ")
        return String(localized: "Turn on “Switch to Desktop” for \(list)")
    }
}
