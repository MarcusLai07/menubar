//
//  WidgetsSettingsSection.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import SwiftUI
import ThawUI

/// Switches for Menubar's own small widgets. Shown in General.
struct WidgetsSettingsSection: View {
    @Bindable private var lights = MenubarFork.lights

    var body: some View {
        ThawSection("Widgets") {
            Toggle("Show mic and camera lights", isOn: $lights.isEnabled)
                .annotation(
                    "An orange dot while a microphone is in use and a green one while a camera is, like macOS's own. It hides itself when neither is.",
                    more: "Click it for the Microphone and Camera privacy settings."
                )
        }
    }
}
