//
//  BrowseModel.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation
import Observation

/// Loads one browse page (Home, Explore, an album, a mood…) and its
/// continuation pages, and handles the mood chips.
@MainActor
@Observable
final class BrowseModel {
    private(set) var endpoint: Endpoint
    private let client: InnerTubeClient

    private(set) var page: BrowsePage?
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var error: String?

    init(endpoint: Endpoint, client: InnerTubeClient) {
        self.endpoint = endpoint
        self.client = client
    }

    func load(fresh: Bool = false) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await client.browse(endpoint, fresh: fresh)
            page = result
            error = nil
            // A page with only a few shelves (Home starts with three) fills itself out.
            if result.shelves.count < 6, result.continuation != nil { await loadMore() }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func loadIfNeeded() async {
        if page == nil { await load() }
    }

    /// A chip reloads the same page with its own params; choosing it again clears it.
    func select(_ chip: Chip) async {
        guard let next = chip.isSelected ? chip.deselect : chip.endpoint else { return }
        endpoint = next
        page?.shelves = []
        await load(fresh: true)
    }

    var canLoadMore: Bool { page?.continuation != nil && !isLoadingMore }

    func loadMore() async {
        guard let token = page?.continuation, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        page?.continuation = nil
        do {
            let more = try await client.browse(continuation: token)
            guard var current = page else { return }
            for shelf in more.shelves {
                // A list continuation adds rows to the list it continues.
                if shelf.title == nil, shelf.style == .list,
                   let index = current.shelves.lastIndex(where: { $0.style == .list })
                {
                    let start = current.shelves[index].items.count
                    current.shelves[index].items += shelf.items.enumerated().map { offset, item in
                        item.renumbered(start + offset)
                    }
                } else {
                    current.shelves.append(Shelf(
                        id: "\(current.shelves.count)-\(shelf.id)", title: shelf.title, strapline: shelf.strapline,
                        thumbnail: shelf.thumbnail, style: shelf.style, items: shelf.items,
                        more: shelf.more, playAll: shelf.playAll
                    ))
                }
            }
            current.continuation = more.continuation
            page = current
        } catch {
            page?.continuation = token
        }
    }
}

extension MediaItem {
    /// The same item with a new position in its list, for unique ids after merging.
    func renumbered(_ position: Int) -> MediaItem {
        let base = id.split(separator: "#").first.map(String.init) ?? id
        return MediaItem(
            id: "\(base)#\(position)", kind: kind, title: title, subtitle: subtitle, thumbnail: thumbnail,
            open: open, play: play, videoId: videoId, duration: duration, trackNumber: trackNumber,
            accent: accent, isWide: isWide, isExplicit: isExplicit
        )
    }
}
