//
//  SearchParser.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation

/// Parses `search` and `music/get_search_suggestions` responses, keeping
/// YouTube's own ranking order.
nonisolated enum SearchParser {
    static func page(_ json: EncoreJSON) -> SearchPage {
        var page = SearchPage()
        let list = json.at("contents.tabbedSearchResultsRenderer.tabs.0.tabRenderer.content.sectionListRenderer")
        if list.exists {
            page.chips = BrowseParser.chips(list.at("header.chipCloudRenderer.chips"))
            append(list["contents"].array, to: &page)
            page.continuation = page.continuation ?? BrowseParser.continuationToken(list)
        }

        // "Load more" for a filtered search.
        let more = json.at("continuationContents.musicShelfContinuation")
        if more.exists {
            var token: String?
            let items = BrowseParser.parseItems(more["contents"].array, continuation: &token)
            page.shelves.append(Shelf(id: "more", title: nil, style: .list, items: items))
            page.continuation = token ?? BrowseParser.continuationToken(more)
        }
        for action in json["onResponseReceivedCommands"].array + json["onResponseReceivedActions"].array {
            let items = action.at("appendContinuationItemsAction.continuationItems").array
            guard !items.isEmpty else { continue }
            var token: String?
            let parsed = BrowseParser.parseItems(items, continuation: &token)
            page.shelves.append(Shelf(id: "more-\(page.shelves.count)", title: nil, style: .list, items: parsed))
            page.continuation = token
        }
        return page
    }

    private static func append(_ sections: [EncoreJSON], to page: inout SearchPage) {
        for section in sections {
            if section["musicCardShelfRenderer"].exists {
                if let top = topResult(section["musicCardShelfRenderer"]) { page.top = top }
                continue
            }
            var token: String?
            if let shelf = BrowseParser.shelf(section, index: page.shelves.count, continuation: &token) {
                if let token { page.continuation = token }
                guard !shelf.items.isEmpty else { continue }
                // Bare rows arrive one wrapper each; keep them together as one list.
                if shelf.title == nil, let last = page.shelves.last, last.title == nil, last.style == .list, shelf.style == .list {
                    page.shelves[page.shelves.count - 1].items += reindexed(shelf.items, from: last.items.count)
                } else {
                    page.shelves.append(shelf)
                }
            } else if let name = section.rendererName {
                page.skipped.append(name)
            }
        }
    }

    /// Item ids carry their position, so merged lists get fresh ones.
    private static func reindexed(_ items: [MediaItem], from start: Int) -> [MediaItem] {
        items.enumerated().map { offset, item in
            let base = item.id.split(separator: "#").first.map(String.init) ?? item.id
            return MediaItem(
                id: "\(base)#\(start + offset)", kind: item.kind, title: item.title, subtitle: item.subtitle,
                thumbnail: item.thumbnail, open: item.open, play: item.play, videoId: item.videoId,
                duration: item.duration, trackNumber: item.trackNumber, accent: item.accent,
                isWide: item.isWide, isExplicit: item.isExplicit
            )
        }
    }

    static func topResult(_ r: EncoreJSON) -> TopResult? {
        guard let title = r["title"].text else { return nil }
        let open = ItemParser.endpoint(r.at("title.runs.0.navigationEndpoint")) ?? ItemParser.endpoint(r["onTap"])
        let play = ItemParser.endpoint(r.at("thumbnailOverlay.musicItemThumbnailOverlayRenderer.content.musicPlayButtonRenderer.playNavigationEndpoint"))
        let subtitle = ItemParser.links(r["subtitle"])
        let kind = ItemParser.kind(open: open, play: play, subtitle: subtitle.first?.text, wide: false)
        let item = MediaItem(
            id: "top-\(open?.browseId ?? open?.videoId ?? title)",
            kind: kind,
            title: title,
            subtitle: subtitle,
            thumbnail: ItemParser.thumbnail(r["thumbnail"], size: 544),
            open: open,
            play: play ?? (open?.isPlayable == true ? open : nil),
            videoId: open?.videoId ?? play?.videoId
        )
        var none: String?
        let rows = BrowseParser.parseItems(r["contents"].array, continuation: &none)
        let actions = r["buttons"].array.compactMap { button -> EncoreLink? in
            let b = button["buttonRenderer"]
            guard let text = b["text"].text else { return nil }
            return EncoreLink(text: text, endpoint: ItemParser.endpoint(b["command"]) ?? ItemParser.endpoint(b["navigationEndpoint"]))
        }
        return TopResult(item: item, rows: rows, actions: actions)
    }

    static func suggestions(_ json: EncoreJSON) -> [Suggestion] {
        var result: [Suggestion] = []
        for section in json["contents"].array {
            for (index, entry) in section.at("searchSuggestionsSectionRenderer.contents").array.enumerated() {
                if let text = entry.at("searchSuggestionRenderer.suggestion").text {
                    result.append(.query(entry.at("searchSuggestionRenderer.navigationEndpoint.searchEndpoint.query").string ?? text))
                } else if let item = ItemParser.item(entry, index: index) {
                    result.append(.item(item))
                }
            }
        }
        return result
    }
}
