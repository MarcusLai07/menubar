//
//  BrowseParser.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation

/// Parses `browse` responses: Home, Explore, moods, albums, playlists, artists,
/// and their continuation pages.
nonisolated enum BrowseParser {
    static func page(_ json: EncoreJSON) -> BrowsePage {
        var page = BrowsePage()

        // One-column pages: Home, Explore, Charts, moods, artists.
        let single = json.at("contents.singleColumnBrowseResultsRenderer.tabs.0.tabRenderer.content.sectionListRenderer")
        if single.exists {
            page.chips = chips(single.at("header.chipCloudRenderer.chips"))
            appendSections(single["contents"], to: &page)
            page.continuation = page.continuation ?? continuationToken(single)
        }

        // Two-column pages: albums and playlists, header on the left, tracks on the right.
        let two = json.at("contents.twoColumnBrowseResultsRenderer")
        if two.exists {
            let left = two.at("tabs.0.tabRenderer.content.sectionListRenderer.contents")
            for section in left.array {
                if section["musicResponsiveHeaderRenderer"].exists {
                    page.header = responsiveHeader(section["musicResponsiveHeaderRenderer"])
                } else if section["musicEditablePlaylistDetailHeaderRenderer"].exists {
                    let inner = section.at("musicEditablePlaylistDetailHeaderRenderer.header.musicResponsiveHeaderRenderer")
                    if inner.exists { page.header = responsiveHeader(inner) }
                }
            }
            let right = two.at("secondaryContents.sectionListRenderer")
            appendSections(right["contents"], to: &page)
            page.continuation = page.continuation ?? continuationToken(right)
        }

        // Older or artist-style headers sit at the top level.
        if page.header == nil { page.header = topHeader(json["header"]) }

        // Continuation pages.
        let more = json.at("continuationContents")
        if more.exists {
            for (name, body) in more.dictionary {
                switch name {
                case "sectionListContinuation":
                    appendSections(body["contents"], to: &page)
                case "musicShelfContinuation", "musicPlaylistShelfContinuation", "gridContinuation":
                    let items = parseItems(body["contents"].array + body["items"].array, continuation: &page.continuation)
                    page.shelves.append(Shelf(id: "more-\(page.shelves.count)", title: nil, style: .list, items: items))
                default:
                    page.skipped.append(name)
                }
                page.continuation = page.continuation ?? continuationToken(body)
            }
        }
        for action in json["onResponseReceivedActions"].array {
            let items = action.at("appendContinuationItemsAction.continuationItems").array
            guard !items.isEmpty else { continue }
            let parsed = parseItems(items, continuation: &page.continuation)
            page.shelves.append(Shelf(id: "more-\(page.shelves.count)", title: nil, style: .list, items: parsed))
        }
        return page
    }

    // MARK: - Sections

    static func appendSections(_ contents: EncoreJSON, to page: inout BrowsePage) {
        for section in contents.array {
            if let shelf = shelf(section, index: page.shelves.count, continuation: &page.continuation) {
                if !shelf.items.isEmpty { page.shelves.append(shelf) }
            } else if let name = section.rendererName, !ignoredSections.contains(name) {
                page.skipped.append(name)
            }
        }
    }

    /// Sections that carry nothing to show in Encore.
    private static let ignoredSections: Set = [
        "musicTastebuilderShelfRenderer", "musicDescriptionShelfRenderer", "messageRenderer",
        "musicResponsiveHeaderRenderer", "musicSideAlignedItemRenderer",
    ]

    /// One section of a page, or nil when it isn't a shelf Encore knows.
    static func shelf(_ section: EncoreJSON, index: Int, continuation: inout String?) -> Shelf? {
        if section["musicCarouselShelfRenderer"].exists {
            return carousel(section["musicCarouselShelfRenderer"], index: index)
        }
        if section["musicImmersiveCarouselShelfRenderer"].exists {
            return carousel(section["musicImmersiveCarouselShelfRenderer"], index: index)
        }
        for name in ["musicShelfRenderer", "musicPlaylistShelfRenderer"] where section[name].exists {
            let r = section[name]
            let items = parseItems(r["contents"].array, continuation: &continuation)
            if continuation == nil { continuation = continuationToken(r) }
            return Shelf(
                id: "\(index)-\(r["title"].text ?? name)",
                title: r["title"].text,
                style: .list,
                items: items,
                more: ItemParser.endpoint(r["bottomEndpoint"])
            )
        }
        if section["gridRenderer"].exists {
            let r = section["gridRenderer"]
            var none: String?
            let items = parseItems(r["items"].array, continuation: &none)
            let title = r.at("header.gridHeaderRenderer.title").text
            let style: Shelf.Style = items.allSatisfy { $0.kind == .category } ? .buttons : .cards
            return Shelf(id: "\(index)-\(title ?? "grid")", title: title, style: style, items: items)
        }
        if section["itemSectionRenderer"].exists {
            // A wrapper around one or more of the above, or around bare rows.
            let inner = section.at("itemSectionRenderer.contents")
            for child in inner.array {
                if let shelf = shelf(child, index: index, continuation: &continuation) { return shelf }
            }
            let items = parseItems(inner.array, continuation: &continuation)
            return items.isEmpty ? nil : Shelf(id: "\(index)-section", title: nil, style: .list, items: items)
        }
        return nil
    }

    static func carousel(_ r: EncoreJSON, index: Int) -> Shelf {
        let header = r.at("header.musicCarouselShelfBasicHeaderRenderer")
        var none: String?
        let items = parseItems(r["contents"].array, continuation: &none)
        let title = header["title"].text
        let perColumn = r["numItemsPerColumn"].int ?? 1

        let style: Shelf.Style = if items.allSatisfy({ $0.kind == .category }) {
            .buttons
        } else if r.at("contents.0.musicResponsiveListItemRenderer").exists {
            .rows(perColumn: max(perColumn, 1))
        } else {
            .cards
        }

        // "More" and "Play all" share the header's one button; tell them apart by what they do.
        let button = header.at("moreContentButton.buttonRenderer")
        let buttonEndpoint = ItemParser.endpoint(button["navigationEndpoint"])
        return Shelf(
            id: "\(index)-\(title ?? "shelf")",
            title: title,
            strapline: header["strapline"].text,
            thumbnail: header["thumbnail"].exists ? ItemParser.thumbnail(header["thumbnail"], size: 120) : nil,
            style: style,
            items: items,
            more: buttonEndpoint?.isPlayable == false ? buttonEndpoint : ItemParser.endpoint(header.at("title.runs.0.navigationEndpoint")),
            playAll: buttonEndpoint?.isPlayable == true ? buttonEndpoint : nil
        )
    }

    /// Items in a list, noting a trailing "load more" token if there is one.
    static func parseItems(_ nodes: [EncoreJSON], continuation: inout String?) -> [MediaItem] {
        var items: [MediaItem] = []
        items.reserveCapacity(nodes.count)
        for node in nodes {
            if node["continuationItemRenderer"].exists {
                continuation = node.at("continuationItemRenderer.continuationEndpoint.continuationCommand.token").string
                continue
            }
            if let item = ItemParser.item(node, index: items.count) { items.append(item) }
        }
        return items
    }

    // MARK: - Chips and continuations

    static func chips(_ list: EncoreJSON) -> [Chip] {
        list.array.enumerated().compactMap { index, node in
            let r = node["chipCloudChipRenderer"]
            guard let title = r["text"].text else { return nil }
            return Chip(
                id: "\(index)-\(title)",
                title: title,
                endpoint: ItemParser.endpoint(r["navigationEndpoint"]),
                deselect: ItemParser.endpoint(r["onDeselectedCommand"]),
                isSelected: r["isSelected"].bool ?? false
            )
        }
    }

    /// The token for the next page, in either of YouTube's two forms.
    static func continuationToken(_ node: EncoreJSON) -> String? {
        for entry in node["continuations"].array {
            for key in ["nextContinuationData", "nextRadioContinuationData", "reloadContinuationData"] {
                if let token = entry.at("\(key).continuation").string { return token }
            }
        }
        return nil
    }

    // MARK: - Headers

    static func responsiveHeader(_ r: EncoreJSON) -> PageHeader {
        var header = PageHeader(title: r["title"].text ?? "")
        header.subtitle = r["subtitle"].text
        header.secondSubtitle = r["secondSubtitle"].text
        header.strapline = ItemParser.links(r["straplineTextOne"])
        header.description = r.at("description.musicDescriptionShelfRenderer.description").text
        header.thumbnail = ItemParser.thumbnail(r["thumbnail"], size: 720)
        for button in r["buttons"].array {
            if button["musicPlayButtonRenderer"].exists {
                header.play = ItemParser.endpoint(button.at("musicPlayButtonRenderer.playNavigationEndpoint"))
            }
            for item in button.at("menuRenderer.items").array {
                let entry = item["menuNavigationItemRenderer"]
                let endpoint = ItemParser.endpoint(entry["navigationEndpoint"])
                switch entry.at("icon.iconType").string {
                case "MUSIC_SHUFFLE": header.shuffle = endpoint
                case "MIX": header.radio = endpoint
                default: break
                }
            }
        }
        return header
    }

    /// Artist pages and older detail pages keep their header at the top level.
    static func topHeader(_ node: EncoreJSON) -> PageHeader? {
        for name in ["musicImmersiveHeaderRenderer", "musicVisualHeaderRenderer", "musicDetailHeaderRenderer", "musicHeaderRenderer"] {
            let r = node[name]
            guard r.exists, let title = r["title"].text else { continue }
            var header = PageHeader(title: title)
            header.subtitle = r["subtitle"].text
            header.secondSubtitle = r["secondSubtitle"].text
            header.description = r["description"].text
            header.thumbnail = ItemParser.thumbnail(r["thumbnail"], size: 1080)
            header.isArtist = name == "musicImmersiveHeaderRenderer" || name == "musicVisualHeaderRenderer"
            header.play = ItemParser.endpoint(r.at("playButton.buttonRenderer.navigationEndpoint"))
            header.radio = ItemParser.endpoint(r.at("startRadioButton.buttonRenderer.navigationEndpoint"))
            if header.play == nil, header.radio == nil {
                for button in r["buttons"].array {
                    let endpoint = ItemParser.endpoint(button.at("buttonRenderer.navigationEndpoint"))
                    if endpoint?.kind == .watchPlaylist { header.play = header.play ?? endpoint }
                }
            }
            return header
        }
        return nil
    }
}
