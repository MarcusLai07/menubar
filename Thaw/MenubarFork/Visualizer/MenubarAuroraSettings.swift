//
//  MenubarAuroraSettings.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import SwiftUI
import ThawUI

/// The Aurora tile's section in Desktop Widgets: where it shows, on which
/// displays, how long the Mac sits untouched first, and its colours. The
/// Visualizer's helper draws it; this only switches it.
struct MenubarAuroraSettings: View {
    @Bindable var visualizer: MenubarVisualizer
    @State private var displays = DeskDisplays.current()

    var body: some View {
        Text("Glowing ribbons of light that move with whatever your Mac is playing: one follows the bass, one the mids and one the highs, and they pulse on the beat. Each fills a whole display.")
            .foregroundStyle(ThawInk.supporting)
        Toggle("Behind your windows", isOn: $visualizer.isAuroraOnDesktop)
            .annotation("Glows on the desktop, under your windows, icons and widgets, whenever something is playing, and fades away when it stops. It rests while windows cover it. Drawing it takes about 40 MB of memory while it moves.")
        Toggle("While you're away", isOn: $visualizer.isAwayScreenOn)
            .annotation("When you haven't touched your Mac for a while and something is playing, the Aurora fills its displays on black, like a screen saver. Move the mouse, click or press a key to come back. It waits while a video keeps your display awake. Set the macOS screen saver to start later, or never, so it doesn't cover this.")
        if visualizer.isAwayScreenOn {
            Picker("Start after", selection: $visualizer.awayMinutes) {
                ForEach(MenubarVisualizerModel.awayMinuteChoices, id: \.self) { minutes in
                    Text(Duration.seconds(minutes * 60).formatted(.units(allowed: [.minutes], width: .wide)))
                        .tag(minutes)
                }
            }
            .pickerStyle(.menu)
        }
        Toggle("On the lock screen", isOn: $visualizer.isOnLockScreen)
            .annotation("While your Mac is locked and something is playing, the Aurora glows over the lock screen, fading out before the clock. It only shows: clicks and typing still reach the password field. This uses parts of macOS that Apple doesn't document, so a macOS update may stop it working.")
        displayChecks
            .annotation("The Aurora shows on every display ticked here, in each place above. You can also drag it between displays on the map.")
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
                displays = DeskDisplays.current()
            }
        Picker("Colours", selection: $visualizer.desktopColours) {
            ForEach(MenubarVisualizerDeskColours.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
        .annotation("The same colours as the Visualizer's Bars, Ring and Waveform.")
    }

    /// A box for each connected display. The last one ticked can't be
    /// cleared: the Aurora always fills at least one.
    private var displayChecks: some View {
        let shown = Set(DeskPlacement.auroraDisplays(visualizer.auroraDisplays, in: displays).map(\.id))
        return LabeledContent("Displays") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(displays) { display in
                    Toggle(display.name, isOn: Binding(
                        get: { shown.contains(display.id) },
                        set: { on in
                            visualizer.auroraDisplays = MenubarAuroraDisplays.setting(
                                display.id, on: on, in: visualizer.auroraDisplays, main: displays.first?.id
                            )
                        }
                    ))
                    .toggleStyle(.thawCheckbox)
                    .disabled(shown == [display.id])
                }
            }
        }
    }
}
