//
//  MenuBarAppearanceSettingsPane.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import SwiftUI

struct MenuBarAppearanceSettingsPane: View {
    let appearanceManager: MenuBarAppearanceManager

    var body: some View {
        VStack(spacing: 0) {
            MenubarThemeGalleryView(appearanceManager: appearanceManager)
            MenuBarAppearanceEditor(
                appearanceManager: appearanceManager,
                location: .settings,
                onDone: nil
            )
        }
    }
}
