//
//  MakeRoomToggle.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import SwiftUI

/// The switch for make room, shown in General under Menu bar behavior.
struct MakeRoomToggle: View {
    @AppStorage(MakeRoom.enabledKey) private var isOn = false

    var body: some View {
        Toggle("Make room when showing hidden items", isOn: $isOn)
            .onChange(of: isOn) { _, isOn in
                if !isOn {
                    MenubarFork.makeRoom.releaseAll()
                }
            }
            .annotation(
                "When hidden items won't fit beside the notch, briefly hide some shown items so they fit in the menu bar instead of opening in the second bar.",
                more: "Shown items come back as soon as the hidden items hide again. Apple's items, and apps that also have a hidden item, always stay."
            )
    }
}
