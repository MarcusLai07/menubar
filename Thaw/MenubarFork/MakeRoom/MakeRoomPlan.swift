//
//  MakeRoomPlan.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CoreGraphics

/// One shown item make room could tuck away while hidden items are revealed.
nonisolated struct MakeRoomCandidate: Equatable {
    /// The app that owns the item. macOS 27 conceals per app, so an app's
    /// items are concealed together or not at all.
    var bundle: String
    /// The identifier the section controller conceals it by.
    var identifier: String
    var width: CGFloat
    /// The item's left edge, so the leftmost apps go first.
    var minX: CGFloat
}

/// Which shown items to conceal so that revealed hidden items fit beside the notch.
nonisolated enum MakeRoomPlan {
    /// Room freed beyond the measured need, so the last revealed item isn't
    /// pressed against the notch when a width was measured a little short.
    static let margin: CGFloat = 8

    /// The identifiers to conceal: whole apps, leftmost first, until the
    /// shortfall plus `margin` comes free.
    ///
    /// - Parameters:
    ///   - shortfall: How much wider the revealed bar is than the room for it.
    ///   - candidates: The shown items, from any app.
    ///   - keeps: Whether an app must stay (see `keptBundles`).
    /// - Returns: [] when nothing is short, or nil when the apps allowed to go
    ///   can't free enough, in which case nothing should be concealed.
    static func identifiersToConceal(
        shortfall: CGFloat,
        candidates: [MakeRoomCandidate],
        keeping keeps: (String) -> Bool
    ) -> [String]? {
        guard shortfall > 0 else {
            return []
        }
        let needed = shortfall + margin
        let units = Dictionary(grouping: candidates.filter { !keeps($0.bundle) }, by: \.bundle)
            .values
            .map { items in
                (
                    identifiers: items.sorted { $0.minX < $1.minX }.map(\.identifier),
                    width: items.reduce(0) { $0 + $1.width },
                    minX: items.map(\.minX).min() ?? 0
                )
            }
            .sorted { $0.minX < $1.minX }

        var freed: CGFloat = 0
        var chosen: [String] = []
        for unit in units where freed < needed {
            freed += unit.width
            chosen += unit.identifiers
        }
        return freed >= needed ? chosen : nil
    }

    /// Apps whose items always stay:
    /// - Apple's, because one bundle draws the clock, Control Center, battery
    ///   and Wi-Fi together;
    /// - this app and its own parts, which hold the section dividers;
    /// - any app with an item in a section being revealed, because concealing
    ///   the app would also hide the item being shown.
    static func keptBundles(appBundle: String, revealedBundles: Set<String>) -> (String) -> Bool {
        { bundle in
            bundle.hasPrefix("com.apple.")
                || bundle == appBundle
                || bundle.hasPrefix(appBundle + ".")
                || revealedBundles.contains(bundle)
        }
    }

    /// How much wider the revealed bar would be than the room for it.
    ///
    /// Concealed items report a sliver of width, so each revealed item counts
    /// at least `nominalItemWidth`.
    static func shortfall(
        revealedWidths: [CGFloat],
        shownWidths: [CGFloat],
        availableWidth: CGFloat,
        nominalItemWidth: CGFloat
    ) -> CGFloat {
        let revealed = revealedWidths.reduce(0) { $0 + max($1, nominalItemWidth) }
        let shown = shownWidths.reduce(0, +)
        return revealed + shown - availableWidth
    }
}
