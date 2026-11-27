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
            isExplicit: isExplicit(r["subtitleBadges"]),
            menu: menu(r["menu"])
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
            isExplicit: isExplicit(r["badges"]),
            menu: menu(r["menu"])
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
            isWide: true,
            menu: menu(r["menu"])
        )
    }

    // MARK: - Menus

    /// The commands that change the page's queue, which only the page can run.
    private static let queueCommands = ["queueAddEndpoint"]
    /// The commands that change something on the account, which the API runs.
    static let accountCommands = ["likeEndpoint", "feedbackEndpoint", "playlistEditEndpoint", "subscribeEndpoint", "unsubscribeEndpoint"]

    /// The entries of an item's ⋮ menu (`{"menuRenderer":{"items":[…]}}`) that
    /// Encore can carry out, in YouTube's order. Those only the website or the
    /// phone app can do, such as Download, Report or a sign-in prompt, are left out.
    static func menu(_ node: EncoreJSON) -> [ItemMenuEntry] {
        node.at("menuRenderer.items").array.compactMap(menuEntry)
    }

    static func menuEntry(_ entry: EncoreJSON) -> ItemMenuEntry? {
        for name in ["menuNavigationItemRenderer", "menuServiceItemRenderer"] where entry[name].exists {
            let r = entry[name]
            let command = r["navigationEndpoint"].exists ? r["navigationEndpoint"] : r["serviceEndpoint"]
            return action(r["text"], icon: r["icon"], command: command).map { ItemMenuEntry(action: $0, key: $0.title) }
        }
        // An entry with two sides, such as Add to liked songs and Remove from
        // liked songs. The default side is the one to show now.
        let r = entry["toggleMenuServiceItemRenderer"]
        guard r.exists, let first = action(r["defaultText"], icon: r["defaultIcon"], command: r["defaultServiceEndpoint"]) else { return nil }
        let second = action(r["toggledText"], icon: r["toggledIcon"], command: r["toggledServiceEndpoint"])
        let key = commandText(first.effect) ?? first.title
        if r["isToggled"].bool == true, let second {
            return ItemMenuEntry(action: second, flipped: first, key: key)
        }
        return ItemMenuEntry(action: first, flipped: second, key: key)
    }

    /// What an entry does, or nil for one Encore can't carry out.
    static func action(_ text: EncoreJSON, icon: EncoreJSON, command: EncoreJSON) -> ItemAction? {
        guard let title = text.text, !title.isEmpty else { return nil }
        let iconType = icon["iconType"].string
        let make = { (effect: ItemAction.Effect) in
            ItemAction(title: title, symbol: symbol(for: iconType), effect: effect, toast: toast(command))
        }
        if let open = endpoint(command) { return make(.open(open)) }
        if let raw = wrapped(command, keys: queueCommands) { return make(.queue(raw)) }
        if let raw = wrapped(command, keys: ["removeFromQueueEndpoint"]) { return make(.removeFromQueue(raw)) }
        if let raw = wrapped(command, keys: accountCommands) {
            let edit = command["playlistEditEndpoint"]
            // A radio's playlist is YouTube's, not yours, so nothing can be removed from it.
            if edit["playlistId"].string?.hasPrefix("RD") == true { return nil }
            var action = make(.account(raw))
            action.removesItem = edit["actions"].array.contains { $0["action"].string?.hasPrefix("ACTION_REMOVE") == true }
                || iconType == "REMOVE_FROM_HISTORY" || iconType == "NOT_INTERESTED"
            return action
        }
        let add = command["addToPlaylistEndpoint"]
        if add.exists {
            let videoIds = add["videoIds"].array.compactMap(\.string) + [add["videoId"].string].compactMap(\.self)
            let playlistId = add["playlistId"].string
            guard !videoIds.isEmpty || playlistId != nil else { return nil }
            return make(.saveToPlaylist(videoIds: videoIds, playlistId: playlistId))
        }
        if command["shareEntityEndpoint"].exists { return make(.share) }
        return nil
    }

    /// The command under the first of keys that's there, wrapped in its key, as
    /// the page and the API take it.
    static func wrapped(_ command: EncoreJSON, keys: [String]) -> String? {
        for key in keys where command[key].exists {
            return EncoreJSON([key: command[key].value as Any]).jsonString
        }
        return nil
    }

    private static func commandText(_ effect: ItemAction.Effect) -> String? {
        switch effect {
        case let .queue(raw), let .removeFromQueue(raw), let .account(raw): raw
        case let .open(endpoint): endpoint.raw
        case .saveToPlaylist, .share: nil
        }
    }

    /// The message YouTube shows once a command has run, when it gives one.
    private static func toast(_ command: EncoreJSON) -> String? {
        command.first("notificationTextRenderer", maxDepth: 8)["successResponseText"].text
    }

    /// An SF Symbol for YouTube's menu icon.
    static func symbol(for iconType: String?) -> String? {
        switch iconType {
        case "MIX": "dot.radiowaves.left.and.right"
        case "SHUFFLE", "MUSIC_SHUFFLE": "shuffle"
        case "QUEUE_PLAY_NEXT": "text.line.first.and.arrowtriangle.forward"
        case "ADD_TO_REMOTE_QUEUE", "QUEUE_MUSIC": "text.append"
        case "FAVORITE": "hand.thumbsup"
        case "UNFAVORITE": "hand.thumbsup.fill"
        case "LIBRARY_ADD": "bookmark"
        case "LIBRARY_SAVED", "LIBRARY_REMOVE": "bookmark.slash"
        case "ADD_TO_PLAYLIST": "text.badge.plus"
        case "REMOVE_FROM_PLAYLIST": "text.badge.minus"
        case "REMOVE": "minus.circle"
        case "ALBUM": "square.stack"
        case "ARTIST": "person"
        case "SHARE": "square.and.arrow.up"
        case "KEEP": "pin"
        case "KEEP_OFF": "pin.slash"
        case "NOT_INTERESTED": "nosign"
        case "REMOVE_FROM_HISTORY": "clock.arrow.circlepath"
        case "SUBSCRIBE": "person.badge.plus"
        default: nil
        }
    }

    /// The playlists in a `playlist/get_add_to_playlist` answer.
    static func playlistChoices(_ json: EncoreJSON) -> [PlaylistChoice] {
        json.first("playlists").array.compactMap { entry in
            let r = entry["playlistAddToOptionRenderer"]
            guard let id = r["playlistId"].string, let title = r["title"].text else { return nil }
            return PlaylistChoice(
                id: id,
                title: title,
                thumbnail: thumbnail(r["thumbnail"], size: 120),
                contains: r["containsSelectedVideos"].string == "ALL",
                add: wrapped(r["addToPlaylistServiceEndpoint"], keys: ["playlistEditEndpoint"]),
                remove: wrapped(r["removeFromPlaylistServiceEndpoint"], keys: ["playlistEditEndpoint"])
            )
        }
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
