//
//  Models.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation

/// Where tapping something leads, exactly as YouTube described it. The raw
/// object is kept so playback can hand it straight back to the page's own
/// router, which then behaves as if the item was clicked on the website.
nonisolated struct Endpoint: Hashable, Sendable {
    enum Kind: String, Sendable {
        case watch // a song or video, often with a radio playlist
        case watchPlaylist // play a whole album or playlist
        case browse // open a page: album, artist, playlist, mood, chip
        case search
    }

    let kind: Kind
    var videoId: String?
    var playlistId: String?
    var browseId: String?
    var params: String?
    /// `MUSIC_PAGE_TYPE_ALBUM`, `…_ARTIST`, `…_PLAYLIST` and so on, for browse endpoints.
    var pageType: String?
    var musicVideoType: String?
    var query: String?
    /// The endpoint wrapped in its key, e.g. `{"watchEndpoint":{…}}`.
    let raw: String

    static func == (lhs: Endpoint, rhs: Endpoint) -> Bool { lhs.raw == rhs.raw }
    func hash(into hasher: inout Hasher) { hasher.combine(raw) }

    var isPlayable: Bool { kind == .watch || kind == .watchPlaylist }

    /// A browse endpoint made locally, for the fixed pages (Explore, Charts…).
    static func browse(_ browseId: String, params: String? = nil) -> Endpoint {
        var inner: [String: Any] = ["browseId": browseId]
        if let params { inner["params"] = params }
        let raw = EncoreJSON(["browseEndpoint": inner]).jsonString ?? ""
        return Endpoint(kind: .browse, browseId: browseId, params: params, raw: raw)
    }

    /// A watch endpoint made locally, for jumping within the current queue.
    static func watch(videoId: String, playlistId: String? = nil, index: Int? = nil) -> Endpoint {
        var inner: [String: Any] = ["videoId": videoId]
        if let playlistId { inner["playlistId"] = playlistId }
        if let index { inner["index"] = index }
        let raw = EncoreJSON(["watchEndpoint": inner]).jsonString ?? ""
        return Endpoint(kind: .watch, videoId: videoId, playlistId: playlistId, raw: raw)
    }
}

nonisolated enum ItemKind: String, Sendable {
    case song, video, album, playlist, artist, profile, podcast, episode, category, other
}

/// A piece of linked text, such as an artist name in a byline.
nonisolated struct EncoreLink: Hashable, Sendable {
    let text: String
    let endpoint: Endpoint?
}

/// One card, row or button in a shelf.
nonisolated struct MediaItem: Identifiable, Hashable, Sendable {
    var id: String
    let kind: ItemKind
    let title: String
    /// The byline pieces in order, some linked (artist, album).
    let subtitle: [EncoreLink]
    let thumbnail: URL?
    /// What a tap does: open a page, or play.
    let open: Endpoint?
    /// The play button over the artwork, when there is one.
    let play: Endpoint?
    let videoId: String?
    var duration: String?
    var trackNumber: String?
    /// Moods & genres buttons carry a colour stripe.
    var accent: UInt32?
    /// Videos and some cards use 16:9 artwork rather than square.
    var isWide = false
    var isExplicit = false
    /// Its right-click menu: the entries of the website's ⋮ menu that Encore can carry out.
    var menu: [ItemMenuEntry] = []

    var subtitleText: String { subtitle.map(\.text).joined() }

    /// Its address on music.youtube.com, for sharing.
    var link: URL? {
        if let videoId, kind == .song || kind == .video || kind == .episode {
            return URL(string: "https://music.youtube.com/watch?v=\(videoId)")
        }
        if kind == .album || kind == .playlist, let list = playEndpoint?.playlistId {
            return URL(string: "https://music.youtube.com/playlist?list=\(list)")
        }
        guard let browseId = open?.browseId else { return nil }
        if kind == .artist || kind == .profile { return URL(string: "https://music.youtube.com/channel/\(browseId)") }
        if browseId.hasPrefix("VL") { return URL(string: "https://music.youtube.com/playlist?list=\(browseId.dropFirst(2))") }
        return URL(string: "https://music.youtube.com/browse/\(browseId)")
    }

    /// The endpoint that starts playback for this item, if any.
    var playEndpoint: Endpoint? {
        if let play { return play }
        if let open, open.isPlayable { return open }
        return nil
    }

    /// The same item with a new position in its list, for unique ids after merging.
    func renumbered(_ position: Int) -> MediaItem {
        let base = id.split(separator: "#").first.map(String.init) ?? id
        var item = self
        item.id = "\(base)#\(position)"
        return item
    }
}

nonisolated struct Shelf: Identifiable, Hashable, Sendable {
    enum Style: Hashable, Sendable {
        /// Horizontally scrolling square or wide cards.
        case cards
        /// Horizontally paged columns of song rows (Quick picks).
        case rows(perColumn: Int)
        /// A plain vertical list of rows (tracks, search results).
        case list
        /// A grid of coloured buttons (Moods & genres).
        case buttons
    }

    var id: String
    let title: String?
    /// Small text above the title, e.g. your name over "Listen again".
    var strapline: String?
    /// Small round image beside the title (your avatar, or the artist's).
    var thumbnail: URL?
    let style: Style
    var items: [MediaItem]
    /// The "More" button.
    var more: Endpoint?
    /// The "Play all" button.
    var playAll: Endpoint?

    /// Adds rows to the end, renumbered so every id in the list stays unique.
    mutating func appendRenumbered(_ added: [MediaItem]) {
        let start = items.count
        items += added.enumerated().map { $1.renumbered(start + $0) }
    }
}

/// A mood chip on top of Home ("Energize", "Relax"…) or a search filter.
nonisolated struct Chip: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let endpoint: Endpoint?
    /// For a selected chip, the endpoint that clears it.
    let deselect: Endpoint?
    let isSelected: Bool
}

/// The top of an album, playlist or artist page.
nonisolated struct PageHeader: Hashable, Sendable {
    var title: String
    var subtitle: String?
    var secondSubtitle: String?
    /// The artist line above an album title.
    var strapline: [EncoreLink] = []
    var description: String?
    var thumbnail: URL?
    var play: Endpoint?
    var shuffle: Endpoint?
    var radio: Endpoint?
    /// Artist pages use a wide banner.
    var isArtist = false
}

/// Any browse response: Home, Explore, a mood, an album, a playlist, an artist.
nonisolated struct BrowsePage: Sendable {
    var header: PageHeader?
    var chips: [Chip] = []
    var shelves: [Shelf] = []
    var continuation: String?
    /// Renderer names the parser didn't know and skipped, for logging.
    var skipped: [String] = []
}

/// The big "Top result" card in search.
nonisolated struct TopResult: Hashable, Sendable {
    let item: MediaItem
    /// Extra rows inside the card (top songs of the artist…).
    let rows: [MediaItem]
    /// Shuffle / Mix buttons.
    let actions: [EncoreLink]
}

nonisolated struct SearchPage: Sendable {
    var chips: [Chip] = []
    var top: TopResult?
    var shelves: [Shelf] = []
    var continuation: String?
    var skipped: [String] = []
}

nonisolated enum Suggestion: Hashable, Sendable {
    case query(String)
    case item(MediaItem)
}

nonisolated struct QueueItem: Identifiable, Hashable, Sendable {
    var id: String
    let videoId: String
    let title: String
    let byline: [EncoreLink]
    let duration: String?
    let thumbnail: URL?
    var isSelected: Bool
    let endpoint: Endpoint?
    var menu: [ItemMenuEntry] = []
    /// Where it stands in the page's own queue, for moving it there; nil for
    /// a song from the API's list, which the page doesn't have.
    var pageIndex: Int?
    /// Whether the page lets it be dragged to another place.
    var canReorder = false

    var bylineText: String { byline.map(\.text).joined() }

    var link: URL? { URL(string: "https://music.youtube.com/watch?v=\(videoId)") }
}

/// One entry of an item's ⋮ menu, as YouTube describes it for the website.
nonisolated struct ItemAction: Hashable, Sendable {
    enum Effect: Hashable, Sendable {
        /// Opens a page or plays, as a tap would: Start mix, Go to album, Go to artist.
        case open(Endpoint)
        /// Adds to the queue, which the page owns: Play next, Add to queue.
        case queue(String)
        /// Takes a song out of the page's queue.
        case removeFromQueue(String)
        /// Changes something on the account: liked songs, the library, a
        /// playlist, a subscription, what YouTube recommends.
        case account(String)
        /// Opens the list of playlists to save the item to.
        case saveToPlaylist(videoIds: [String], playlistId: String?)
        /// Copies the item's link.
        case share
    }

    let title: String
    /// The SF Symbol for YouTube's icon, when there's one that fits.
    let symbol: String?
    let effect: Effect
    /// What YouTube says once it's done, such as "Song will play next".
    var toast: String?
    /// Whether the item leaves the list it's shown in, as a song removed from a playlist does.
    var removesItem = false
}

/// An entry of an item's menu, with the other side of one that flips, such as
/// Add to liked songs and Remove from liked songs.
nonisolated struct ItemMenuEntry: Hashable, Sendable {
    let action: ItemAction
    var flipped: ItemAction?
    /// The same whichever side shows, so a flip can be remembered.
    let key: String
}

/// A playlist in the Save to playlist list.
nonisolated struct PlaylistChoice: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let thumbnail: URL?
    /// Whether the item is in it already.
    var contains: Bool
    /// The commands that add the item to it, and take it out again.
    let add: String?
    let remove: String?
}

/// The `next` response: Up next plus the id of the Lyrics tab.
nonisolated struct WatchNext: Sendable {
    var queue: [QueueItem] = []
    var playlistId: String?
    var lyricsBrowseId: String?
    var continuation: String?
}

nonisolated struct LyricsLine: Hashable, Sendable {
    /// When the line starts, for timed lyrics.
    let startMs: Int?
    let text: String
}

nonisolated struct Lyrics: Hashable, Sendable {
    let lines: [LyricsLine]
    let source: String?
    var isTimed: Bool { lines.contains { $0.startMs != nil } }
}
