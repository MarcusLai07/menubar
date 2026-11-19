//
//  ItemParser.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation

/// Turns YouTube's item renderers (cards, rows, buttons) into `MediaItem`s.
nonisolated enum ItemParser {
    private static let endpointKeys: [(String, Endpoint.Kind)] = [
        ("watchEndpoint", .watch),
        ("watchPlaylistEndpoint", .watchPlaylist),
        ("browseEndpoint", .browse),
        ("searchEndpoint", .search),
    ]

    /// Reads the endpoint from an object that holds one under a known key,
    /// such as a `navigationEndpoint`, `playNavigationEndpoint` or `command`.
    static func endpoint(_ container: EncoreJSON) -> Endpoint? {
        for (key, kind) in endpointKeys {
            let inner = container[key]
            guard inner.exists, let raw = EncoreJSON([key: inner.value as Any]).jsonString else { continue }
            let musicConfig = inner.at("browseEndpointContextSupportedConfigs.browseEndpointContextMusicConfig")
            return Endpoint(
                kind: kind,
                videoId: inner["videoId"].string,
                playlistId: inner["playlistId"].string,
                browseId: inner["browseId"].string,
                params: inner["params"].string,
                pageType: musicConfig["pageType"].string,
                musicVideoType: inner.at("watchEndpointMusicSupportedConfigs.watchEndpointMusicConfig.musicVideoType").string,
                query: inner["query"].string,
                raw: raw
            )
        }
        return nil
    }

    /// The largest thumbnail under `node`, asking Google's image server for a
    /// sharper copy where the URL allows it.
    static func thumbnail(_ node: EncoreJSON, size: Int = 544) -> URL? {
        let list = node.first("thumbnails").array
        guard let best = list.max(by: { ($0["width"].int ?? 0) < ($1["width"].int ?? 0) }) ?? list.last,
              var url = best["url"].string
        else { return nil }
        if url.hasPrefix("//") { url = "https:" + url }
        return URL(string: resized(url, to: size))
    }

    /// Google's image server takes the size in the URL (`=w120-h120`, `=s120`).
    static func resized(_ url: String, to size: Int) -> String {
        guard url.contains("googleusercontent.com") || url.contains("ggpht.com") else { return url }
        var url = url
        if let range = url.range(of: #"=w\d+-h\d+"#, options: .regularExpression) {
            url.replaceSubrange(range, with: "=w\(size)-h\(size)")
        } else if let range = url.range(of: #"=s\d+"#, options: .regularExpression) {
            url.replaceSubrange(range, with: "=s\(size)")
        }
        return url
    }

    static func resized(_ url: URL, to size: Int) -> URL {
        URL(string: resized(url.absoluteString, to: size)) ?? url
    }

    static func links(_ text: EncoreJSON) -> [EncoreLink] {
        text.runs.compactMap { run in
            guard let value = run["text"].string else { return nil }
            return EncoreLink(text: value, endpoint: endpoint(run["navigationEndpoint"]))
        }
    }

    /// Any one of the item renderers, by name.
    static func item(_ node: EncoreJSON, index: Int) -> MediaItem? {
        if node["musicTwoRowItemRenderer"].exists { return twoRow(node["musicTwoRowItemRenderer"], index: index) }
        if node["musicResponsiveListItemRenderer"].exists { return responsive(node["musicResponsiveListItemRenderer"], index: index) }
        if node["musicNavigationButtonRenderer"].exists { return navigationButton(node["musicNavigationButtonRenderer"], index: index) }
        if node["musicMultiRowListItemRenderer"].exists { return multiRow(node["musicMultiRowListItemRenderer"], index: index) }
        return nil
    }

    /// A square or wide card with a title and subtitle under it.
    static func twoRow(_ r: EncoreJSON, index: Int) -> MediaItem? {
        guard let title = r["title"].text else { return nil }
        let open = endpoint(r["navigationEndpoint"])
        let play = endpoint(r.at("thumbnailOverlay.musicItemThumbnailOverlayRenderer.content.musicPlayButtonRenderer.playNavigationEndpoint"))
        let wide = r["aspectRatio"].string?.contains("16_9") == true
        let kind = kind(open: open, play: play, subtitle: r["subtitle"].text, wide: wide)
        let videoId = open?.videoId ?? (kind == .song || kind == .video ? play?.videoId : nil)
        return MediaItem(
            id: identity(open: open, play: play, title: title, index: index),
            kind: kind,
            title: title,
            subtitle: links(r["subtitle"]),
            thumbnail: thumbnail(r["thumbnailRenderer"]),
            open: open,
            play: play,
            videoId: videoId,
            isWide: wide,
            isExplicit: isExplicit(r["subtitleBadges"])
        )
    }

    /// A list row: title in the first column, byline and plays in the rest.
    static func responsive(_ r: EncoreJSON, index: Int) -> MediaItem? {
        let columns = r["flexColumns"].array.map { $0.at("musicResponsiveListItemFlexColumnRenderer.text") }
        guard let first = columns.first, let title = first.text, !title.isEmpty else { return nil }

        let titleEndpoint = endpoint(first.runs.first?["navigationEndpoint"] ?? .null)
        let open = endpoint(r["navigationEndpoint"]) ?? titleEndpoint
        let play = endpoint(r.at("overlay.musicItemThumbnailOverlayRenderer.content.musicPlayButtonRenderer.playNavigationEndpoint"))
        let videoId = r.at("playlistItemData.videoId").string ?? titleEndpoint?.videoId ?? play?.videoId

        // The byline is every column after the title, joined with " • ".
        var subtitle: [EncoreLink] = []
        for column in columns.dropFirst() {
            let pieces = links(column)
            guard !pieces.isEmpty, !pieces.map(\.text).joined().trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if !subtitle.isEmpty { subtitle.append(EncoreLink(text: " • ", endpoint: nil)) }
            subtitle += pieces
        }

        let fixed = r["fixedColumns"].array.compactMap { $0.at("musicResponsiveListItemFixedColumnRenderer.text").text }
        let kind = kind(open: open, play: play, subtitle: subtitle.first?.text, wide: false)

        // A row that only plays (no page of its own) opens by playing.
        let openEndpoint: Endpoint? = open ?? play ?? videoId.map { Endpoint.watch(videoId: $0) }
        return MediaItem(
            id: identity(open: openEndpoint, play: play, title: title, index: index),
            kind: kind,
            title: title,
            subtitle: subtitle,
            thumbnail: thumbnail(r["thumbnail"]),
            open: openEndpoint,
            play: play ?? (openEndpoint?.isPlayable == true ? openEndpoint : nil),
            videoId: videoId,
            duration: fixed.first,
            trackNumber: r["index"].text,
            isExplicit: isExplicit(r["badges"])
        )
    }

    /// A coloured mood or genre button.
    static func navigationButton(_ r: EncoreJSON, index: Int) -> MediaItem? {
        guard let title = r["buttonText"].text else { return nil }
        let open = endpoint(r["clickCommand"])
        return MediaItem(
            id: identity(open: open, play: nil, title: title, index: index),
            kind: .category,
            title: title,
            subtitle: [],
            thumbnail: nil,
            open: open,
            play: nil,
            videoId: nil,
            accent: r.at("solid.leftStripeColor").int.map { UInt32(truncatingIfNeeded: $0) }
        )
    }

    /// Podcast episode rows.
    static func multiRow(_ r: EncoreJSON, index: Int) -> MediaItem? {
        guard let title = r["title"].text else { return nil }
        let open = endpoint(r["onTap"]) ?? endpoint(r["title"].runs.first?["navigationEndpoint"] ?? .null)
        let play = endpoint(r.at("thumbnailOverlay.musicItemThumbnailOverlayRenderer.content.musicPlayButtonRenderer.playNavigationEndpoint"))
        return MediaItem(
            id: identity(open: open, play: play, title: title, index: index),
            kind: .episode,
            title: title,
            subtitle: links(r["subtitle"]),
            thumbnail: thumbnail(r["thumbnail"]),
            open: open,
            play: play,
            videoId: play?.videoId,
            isWide: true
        )
    }

    // MARK: - Helpers

    private static func identity(open: Endpoint?, play: Endpoint?, title: String, index: Int) -> String {
        let key = open?.browseId ?? open?.videoId ?? play?.videoId ?? play?.playlistId ?? title
        return "\(key)#\(index)"
    }

    private static func isExplicit(_ badges: EncoreJSON) -> Bool {
        badges.array.contains { $0.at("musicInlineBadgeRenderer.icon.iconType").string == "MUSIC_EXPLICIT_BADGE" }
    }

    static func kind(open: Endpoint?, play: Endpoint?, subtitle: String?, wide: Bool) -> ItemKind {
        switch open?.pageType {
        case "MUSIC_PAGE_TYPE_ALBUM", "MUSIC_PAGE_TYPE_AUDIOBOOK": return .album
        case "MUSIC_PAGE_TYPE_ARTIST", "MUSIC_PAGE_TYPE_LIBRARY_ARTIST": return .artist
        case "MUSIC_PAGE_TYPE_PLAYLIST": return .playlist
        case "MUSIC_PAGE_TYPE_USER_CHANNEL": return .profile
        case "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE": return .podcast
        case "MUSIC_PAGE_TYPE_NON_MUSIC_AUDIO_TRACK_PAGE": return .episode
        default: break
        }
        if let open, open.kind == .browse, open.browseId?.hasPrefix("FEmusic_moods_and_genres") == true { return .category }
        let videoType = open?.musicVideoType ?? play?.musicVideoType
        switch videoType {
        case "MUSIC_VIDEO_TYPE_ATV": return .song
        case "MUSIC_VIDEO_TYPE_PODCAST_EPISODE": return .episode
        case .some: return wide || subtitle?.hasPrefix("Song") != true ? .video : .song
        case nil: break
        }
        if open?.kind == .watch || play?.kind == .watch { return wide ? .video : .song }
        if open?.kind == .watchPlaylist || play?.kind == .watchPlaylist { return .playlist }
        return .other
    }
}
