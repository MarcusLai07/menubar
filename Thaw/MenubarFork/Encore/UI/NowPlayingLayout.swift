//
//  NowPlayingLayout.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import SwiftUI

/// How Now Playing fits the room it has, in the widget's own points (after
/// its zoom). Up next and Lyrics always keep room for a few rows: the cover
/// shrinks to make it, and once it would get too small, the song becomes a
/// short row with a small cover, and the buttons and the volume share a line.
nonisolated struct NowPlayingLayout: Equatable {
    /// Whether the song sits beside Up next and Lyrics, in a wide window, or above them.
    var isBeside: Bool
    /// The cover's side in the large style; nil for the compact one.
    var cover: CGFloat?
    /// The song column's width beside the lists; nil above them, where it takes the whole width.
    var songWidth: CGFloat?

    static let padding = EdgeInsets(top: 8, leading: 22, bottom: 16, trailing: 22)
    /// Between the song and Up next and Lyrics.
    static let gap: CGFloat = 18
    /// From this width the song sits beside Up next and Lyrics.
    static let besideWidth: CGFloat = 700
    /// The song column's share of the width beside them.
    static let besideShare: CGFloat = 0.46
    /// The least room Up next and Lyrics keep under the song: their tabs and about three rows.
    static let listsHeight: CGFloat = 180
    /// The smallest cover the large style shows.
    static let smallestCover: CGFloat = 150
    /// Everything in the large style but the cover: the close button, a title
    /// and a byline of up to two lines each, the scrubber, the buttons, the
    /// volume and the gaps between them.
    static let largeSongHeight: CGFloat = 310

    static func fitting(_ size: CGSize) -> NowPlayingLayout {
        let width = size.width - padding.leading - padding.trailing
        let height = size.height - padding.top - padding.bottom
        if size.width >= besideWidth {
            let column = (width * besideShare).rounded(.down)
            return NowPlayingLayout(isBeside: true, cover: largeCover(min(column, height - largeSongHeight)), songWidth: column)
        }
        let room = height - gap - listsHeight - largeSongHeight
        return NowPlayingLayout(isBeside: false, cover: largeCover(min(size.width - 80, size.height * 0.42, room)), songWidth: nil)
    }

    private static func largeCover(_ side: CGFloat) -> CGFloat? {
        side >= smallestCover ? side.rounded(.down) : nil
    }
}
