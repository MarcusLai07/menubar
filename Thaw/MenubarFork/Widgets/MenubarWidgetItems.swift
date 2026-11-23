//
//  MenubarWidgetItems.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation

/// Menubar fork: widget helpers that run with no item in the menu bar.
///
/// The Visualizer's helper keeps drawing the desktop widgets and the Aurora with its bars
/// switched off, and has no menu bar item then. Thaw keeps a hidden item's snapshot while its
/// app runs (MenuBarItemCache.retainingRunningOwners), so without this the Menubar Bar and
/// Layout went on showing a blank Visualizer.
nonisolated enum MenubarWidgetItems {
    /// MenubarVisualizer.enabledKey, which is the main actor's.
    static let visualizerEnabledKey = "menubarVisualizerEnabled"

    /// Whether bundleIdentifier is a widget helper running without its item.
    static func runsWithoutItem(_ bundleIdentifier: String, defaults: UserDefaults = .standard) -> Bool {
        bundleIdentifier == MenubarWidgetChannel.bundleIdentifier(.visualizer)
            && !defaults.bool(forKey: visualizerEnabledKey)
    }
}
