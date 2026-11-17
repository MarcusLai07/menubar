//
//  ExtraHelperNames.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

/// The first word of the helper apps' names inside the app ("Thaw Focus",
/// "Thaw Stand-In 1"). The Menubar fork names them after itself, so process
/// lists and System Settings don't show Thaw. scripts/assemble-extra-helper.sh
/// names the bundles from the THAW_HELPER_NAME_PREFIX build setting, which
/// Extras/Menubar.xcconfig sets to the same word.
nonisolated enum ExtraHelperNames {
    static var prefix: String {
        #if MENUBAR
            "Menubar"
        #else
            "Thaw"
        #endif
    }
}
