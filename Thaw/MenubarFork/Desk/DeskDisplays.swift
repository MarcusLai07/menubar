//
//  DeskDisplays.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit

/// The connected displays, and the saved places of the cards on them.
@MainActor
enum DeskDisplays {
    /// The connected displays, the main one (with the menu bar) first.
    static func current() -> [DeskDisplay] {
        NSScreen.screens.compactMap { screen in
            guard let id = MacDesktops.displayIdentifier(of: screen) else { return nil }
            return DeskDisplay(id: id, name: screen.localizedName, frame: screen.frame, visibleFrame: screen.visibleFrame)
        }
    }

    /// Where a card of size goes now, from its saved place.
    static func cardFrame(_ kind: DeskCardKind, size: CGSize, displays: [DeskDisplay] = current()) -> CGRect {
        DeskPlacement.cardFrame(
            kind,
            place: UserDefaults.standard.string(forKey: kind.placeKey),
            legacy: UserDefaults.standard.string(forKey: kind.legacyPlaceKey),
            size: size,
            displays: displays
        )
    }

    /// A card's size: what it was resized to, or fallback.
    static func cardSize(_ kind: DeskCardKind, fallback: CGSize) -> CGSize {
        kind.size(saved: UserDefaults.standard.string(forKey: kind.sizeKey), fallback: fallback)
    }

    static func saveCardSize(_ kind: DeskCardKind, _ size: CGSize) {
        UserDefaults.standard.set(DeskPlacement.stored(size), forKey: kind.sizeKey)
    }

    /// Saves a card's frame as a place on the display showing most of it,
    /// and returns what was saved.
    @discardableResult
    static func saveCard(_ kind: DeskCardKind, frame: CGRect, displays: [DeskDisplay] = current()) -> String? {
        guard let place = DeskPlacement.place(of: frame, displays: displays) else { return nil }
        UserDefaults.standard.set(place.stored, forKey: kind.placeKey)
        return place.stored
    }
}
