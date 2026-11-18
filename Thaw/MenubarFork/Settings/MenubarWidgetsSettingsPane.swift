//
//  MenubarWidgetsSettingsPane.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import SwiftUI
import ThawUI

/// Settings › Widgets: Menubar's own widgets, each added or removed and
/// placed on the left, at a set spot past the app menus, or on the right
/// with the menu bar's items, as in StableBar.
struct MenubarWidgetsSettingsPane: View {
    @Bindable private var workspaces = MenubarFork.desktops
    @Bindable private var lights = MenubarFork.lights
    @Bindable private var visualizer = MenubarFork.visualizer
    @AppStorage(MenubarLeftBar.distanceKey) private var leftDistance = Double(MenubarLeftBarPlacement.defaultDistance)

    private var usesLeftSide: Bool {
        (workspaces.isEnabled && workspaces.position == .left) || (lights.isEnabled && lights.position == .left)
    }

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
            visualizerSection
            if usesLeftSide {
                ThawSection("Left Side") {
                    leftSpot
                }
            }
        }
        .task {
            workspaces.refresh()
        }
    }

    /// Live bars for what the Mac is playing, in the menu bar (right side
    /// only: the helper draws them in its own item) and on the desktop.
    private var visualizerSection: some View {
        ThawSection("Visualizer") {
            Toggle("In the menu bar", isOn: $visualizer.isEnabled)
                .annotation(
                    "Live bars for whatever your Mac is playing, with the menu bar's items. Everything rests when nothing plays.",
                    more: "macOS asks once to let Visualizer record system audio. The sound is only measured in memory: it's never recorded, played or sent anywhere."
                )
            if visualizer.isEnabled {
                visualizerMenuBarControls
            }
            visualizerDesktopControls
        }
    }

    @ViewBuilder
    private var visualizerMenuBarControls: some View {
        Picker("Style", selection: $visualizer.style) {
            ForEach(MenubarVisualizerStyle.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
        Picker("Size", selection: $visualizer.size) {
            ForEach(MenubarVisualizerSize.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
        Picker("Colour", selection: $visualizer.colour) {
            ForEach(MenubarVisualizerColour.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
        .annotation("The accent is your theme's, or the system's without one.")
    }

    /// The prototype's widgets, behind your windows and under the desktop icons.
    @ViewBuilder
    private var visualizerDesktopControls: some View {
        LabeledContent("On the desktop") {
            HStack(spacing: 12) {
                ForEach(MenubarVisualizerDeskWidget.allCases) { widget in
                    Toggle(widget.title, isOn: Binding(
                        get: { visualizer.desktopWidgets.contains(widget) },
                        set: { isOn in
                            if isOn {
                                visualizer.desktopWidgets.insert(widget)
                            } else {
                                visualizer.desktopWidgets.remove(widget)
                            }
                        }
                    ))
                    .toggleStyle(.checkbox)
                }
            }
        }
        .annotation("Bigger widgets that sit on your wallpaper, behind every window, on every desktop. They pause while covered.")
        if !visualizer.desktopWidgets.isEmpty {
            Picker("Desktop colours", selection: $visualizer.desktopColours) {
                ForEach(MenubarVisualizerDeskColours.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            Toggle("Move desktop widgets", isOn: $visualizer.isMovingDesktopWidgets)
                .annotation("Drag them where you want, then turn this off so clicks go through to the desktop again.")
        }
    }

    /// Where the left-side widgets sit, the same on every display.
    private var leftSpot: some View {
        LabeledContent("Distance from the left") {
            HStack(spacing: 8) {
                Slider(
                    value: $leftDistance,
                    in: Double(MenubarLeftBarPlacement.distanceRange.lowerBound) ... Double(MenubarLeftBarPlacement.distanceRange.upperBound),
                    step: 20
                )
                .frame(width: 200)
                Text(verbatim: "\(Int(leftDistance)) pt")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 56, alignment: .trailing)
            }
        }
        .annotation(
            "The left-side widgets stay at this spot whichever app is in front. Past the end of most apps' menus is best.",
            more: "On a display with a notch they stop just short of it. When an app's menus reach them, they fold to numbers or hide until you switch to a shorter one."
        )
        .onChange(of: leftDistance) {
            MenubarFork.leftBar.refresh()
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

/// Left at a set spot, or right with the menu bar's items.
private struct MenubarWidgetPositionPicker: View {
    @Binding var position: MenubarWidgetPosition

    var body: some View {
        Picker("Position", selection: $position) {
            Text("Left, at a set spot").tag(MenubarWidgetPosition.left)
            Text("Right, with the menu bar items").tag(MenubarWidgetPosition.right)
        }
        .pickerStyle(.menu)
    }
}
