//
//  MenubarWidgetsSettingsPane.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import SwiftUI
import ThawUI

/// Settings › Widgets: Menubar's own widgets, each added or removed and
/// placed on the left after the app menus or on the right with the menu
/// bar's items, as in StableBar.
struct MenubarWidgetsSettingsPane: View {
    @Bindable private var workspaces = MenubarFork.desktops
    @Bindable private var lights = MenubarFork.lights

    var body: some View {
        ThawForm {
            ThawSection("Workspaces") {
                Toggle("Show Workspaces", isOn: $workspaces.isEnabled)
                    .annotation("Your desktops as tiles with their apps, like Mission Control. Click a tile to switch to it, or right-click to pick any window.")
                if workspaces.isEnabled {
                    MenubarWidgetPositionPicker(position: $workspaces.position)
                        .annotation("On the left, each display shows its own desktops. On a crowded bar the app icons fold away.")
                    switching
                    Toggle("Set up new desktops automatically", isOn: $workspaces.setsUpNewDesktops)
                        .annotation("When you add a desktop, Menubar turns on its “Switch to Desktop” shortcut on ⌃⌥⌘ plus its number.")
                }
            }
            ThawSection("Mic & Camera") {
                Toggle("Show Mic & Camera", isOn: $lights.isEnabled)
                    .annotation(
                        "An orange dot while a microphone is in use and a green one while a camera is. It hides itself when neither is.",
                        more: "Experiments › Camera and microphone watch is a different thing: it tidies the menu bar while you record or present."
                    )
                if lights.isEnabled {
                    MenubarWidgetPositionPicker(position: $lights.position)
                }
            }
        }
        .task {
            workspaces.refresh()
        }
    }

    /// Whether every desktop can be switched to, and the shortcuts in use.
    private var switching: some View {
        LabeledContent("Switching") {
            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 8) {
                    Text(shortcutsText)
                        .foregroundStyle(.secondary)
                    if workspaces.isMissingShortcuts {
                        Button("Set Up Shortcuts") {
                            workspaces.setUpShortcuts()
                        }
                        .help("Turns on “Switch to Desktop” for each desktop without it, on ⌃⌥⌘ plus its number. Shortcuts you set yourself are kept.")
                    }
                    Button("Check Again") {
                        workspaces.refresh()
                    }
                }
                if let keys = shortcutKeys {
                    Text(keys)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .annotation("Clicking a tile presses macOS's “Switch to Desktop” shortcut for it. They live in System Settings › Keyboard › Keyboard Shortcuts › Mission Control.")
    }

    private var shortcutsText: String {
        let numbers = workspaces.desktopNumbers
        let missing = numbers.filter { !workspaces.enabledShortcuts.contains($0) }
        if numbers.isEmpty {
            return String(localized: "No desktops found")
        }
        if missing.isEmpty {
            return String(localized: "Ready for all \(numbers.count) desktops")
        }
        let list = missing.map(String.init).joined(separator: ", ")
        return String(localized: "Turn on “Switch to Desktop” for \(list)")
    }

    /// The keys each desktop's shortcut uses now, such as "Desktop 1 ⌃⌥⌘1".
    private var shortcutKeys: String? {
        let shortcuts = MacDesktops.shortcuts()
        let lines = workspaces.desktopNumbers.compactMap { number in
            shortcuts[number].map { "\(number): \(DesktopShortcuts.symbols(for: $0))" }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "  ·  ")
    }
}

/// Left after the app menus, or right with the menu bar's items.
private struct MenubarWidgetPositionPicker: View {
    @Binding var position: MenubarWidgetPosition

    var body: some View {
        Picker("Position", selection: $position) {
            Text("Left, after the app menus").tag(MenubarWidgetPosition.left)
            Text("Right, with the menu bar items").tag(MenubarWidgetPosition.right)
        }
        .pickerStyle(.menu)
    }
}
