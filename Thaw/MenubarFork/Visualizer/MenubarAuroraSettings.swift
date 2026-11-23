//
//  MenubarAuroraSettings.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import SwiftUI
import ThawUI

/// The Aurora tile's section in Desktop Widgets: where it shows, how long the
/// Mac sits untouched first, and its colours. The Visualizer's helper draws
/// it; this only switches it.
struct MenubarAuroraSettings: View {
    @Bindable var visualizer: MenubarVisualizer

    var body: some View {
        Text("Glowing ribbons of light that move with whatever your Mac is playing: one follows the bass, one the mids and one the highs, and they pulse on the beat. They fill a whole display, so they show when you're away or locked rather than on the desktop. They start on your main display; drag the Aurora on the map above to choose another.")
            .foregroundStyle(ThawInk.supporting)
        Toggle("While you're away", isOn: $visualizer.isAwayScreenOn)
            .annotation("When you haven't touched your Mac for a while and something is playing, the Aurora fills its display on black, like a screen saver. Move the mouse, click or press a key to come back. It waits while a video keeps your display awake. Set the macOS screen saver to start later, or never, so it doesn't cover this.")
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
        Picker("Colours", selection: $visualizer.desktopColours) {
            ForEach(MenubarVisualizerDeskColours.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
        .annotation("The same colours as the Visualizer's Bars, Ring and Waveform.")
    }
}
