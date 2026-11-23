//
//  DeskWidgetLook.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation

/// Every desktop widget, for its own look and for Settings.
nonisolated enum DeskWidgetID: String, CaseIterable, Identifiable {
    case serviceStatus
    case connection
    case timeline
    case encore
    case bars
    case ring
    case wave
    /// The Visualizer's Aurora, which fills the screen while you're away and
    /// on the lock screen rather than sitting on the desktop.
    case aurora

    var id: String {
        rawValue
    }

    /// It sits on the desktop, so it has a size and a look. The Aurora fills
    /// a whole display instead; the map places it on one.
    var isOnDesktop: Bool {
        self != .aurora
    }

    /// Where its look is saved. Without a dot, so it can be observed across processes.
    var lookKey: String {
        "menubarDeskLook" + rawValue.prefix(1).uppercased() + rawValue.dropFirst()
    }

    /// Only the cards sit on frosted glass.
    var hasBlur: Bool {
        self == .serviceStatus || self == .connection
    }

    /// The player draws in its own colours and the Visualizer's widgets in
    /// their gradients, so only these take an accent.
    var hasAccent: Bool {
        self == .serviceStatus || self == .connection || self == .timeline
    }

    /// The Visualizer's widget, for the three its helper draws.
    var visualizer: MenubarVisualizerDeskWidget? {
        MenubarVisualizerDeskWidget(rawValue: rawValue)
    }
}

/// How one desktop widget looks: how see-through it is, whether it sits on
/// frosted glass, and its own accent colour instead of the theme's.
nonisolated struct DeskWidgetLook: Equatable {
    static let opacities: ClosedRange<Double> = 0.3 ... 1

    var opacity: Double = 1
    var blur = true
    /// "#RRGGBB", or nil for the theme's accent.
    var accent: String?

    init(opacity: Double = 1, blur: Bool = true, accent: String? = nil) {
        self.opacity = min(max(opacity, Self.opacities.lowerBound), Self.opacities.upperBound)
        self.blur = blur
        self.accent = accent
    }

    /// Reads "opacity|blur|accent", as stored writes it; anything else is the default look.
    init(stored: String?) {
        let parts = stored?.split(separator: "|", omittingEmptySubsequences: false) ?? []
        guard parts.count == 3, let opacity = Double(parts[0]) else {
            self.init()
            return
        }
        let accent = parts[2].hasPrefix("#") && parts[2].count == 7 ? String(parts[2]) : nil
        self.init(opacity: opacity, blur: parts[1] != "0", accent: accent)
    }

    var stored: String {
        "\((opacity * 100).rounded() / 100)|\(blur ? 1 : 0)|\(accent ?? "")"
    }
}
