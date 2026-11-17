//
//  MakeRoomSection.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import SwiftUI
import ThawUI

/// Make room, in Visibility beside the rest of how hidden items appear.
struct MakeRoomSection: View {
    var body: some View {
        ThawSection("When hidden items don't fit") {
            MakeRoomToggle()
        }
    }
}
