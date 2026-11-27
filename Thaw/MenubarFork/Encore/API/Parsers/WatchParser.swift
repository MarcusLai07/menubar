//
//  WatchParser.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation

/// Parses the `next` response (Up next, plus the Lyrics tab) and lyrics pages.
nonisolated enum WatchParser {
    static func next(_ json: EncoreJSON) -> WatchNext {
        var result = WatchNext()
        let tabs = json.at("contents.singleColumnMusicWatchNextResultsRenderer.tabbedRenderer.watchNextTabbedResultsRenderer.tabs").array
        for tab in tabs {
            let browseId = tab.at("tabRenderer.endpoint.browseEndpoint.browseId").string
            if let browseId, browseId.hasPrefix("MPLY") { result.lyricsBrowseId = browseId }
            let panel = tab.at("tabRenderer.content.musicQueueRenderer.content.playlistPanelRenderer")
            if panel.exists { read(panel, into: &result) }
        }

        let more = json.at("continuationContents.playlistPanelContinuation")
        if more.exists { read(more, into: &result) }
        return result
    }

    /// The page's own queue entries (`playlistPanelVideoRenderer`s).
    static func queue(_ entries: EncoreJSON) -> [QueueItem] {
        var result = WatchNext()
        read(EncoreJSON(["contents": entries.value as Any]), into: &result)
        return result.queue
    }

    private static func read(_ panel: EncoreJSON, into result: inout WatchNext) {
        result.playlistId = result.playlistId ?? panel["playlistId"].string
        result.continuation = BrowseParser.continuationToken(panel)
        for entry in panel["contents"].array {
            let video = entry["playlistPanelVideoRenderer"].exists
                ? entry["playlistPanelVideoRenderer"]
                : entry.at("playlistPanelVideoWrapperRenderer.primaryRenderer.playlistPanelVideoRenderer")
            guard let item = queueItem(video, position: result.queue.count) else { continue }
            result.queue.append(item)
        }
    }

    /// A queue entry. The page's own entries carry their place in its queue
    /// (`encoreIndex`, added by the page script) and its id for the entry,
    /// which stays the same as the entry moves.
    static func queueItem(_ r: EncoreJSON, position: Int) -> QueueItem? {
        guard let videoId = r["videoId"].string ?? r.at("navigationEndpoint.watchEndpoint.videoId").string,
              let title = r["title"].text
        else { return nil }
        let entryId = r["menu"].first("removeFromQueueEndpoint")["itemId"].string
        return QueueItem(
            id: entryId.map { "\(videoId)#q\($0)" } ?? "\(videoId)#\(position)",
            videoId: videoId,
            title: title,
            byline: ItemParser.links(r["longBylineText"]).isEmpty
                ? ItemParser.links(r["shortBylineText"])
                : ItemParser.links(r["longBylineText"]),
            duration: r["lengthText"].text,
            thumbnail: ItemParser.thumbnail(r["thumbnail"], size: 226),
            isSelected: r["selected"].bool ?? false,
            endpoint: ItemParser.endpoint(r["navigationEndpoint"]),
            menu: ItemParser.menu(r["menu"]),
            pageIndex: r["encoreIndex"].int,
            canReorder: r["canReorder"].bool ?? false
        )
    }

    /// Timed lines when YouTube sends them, otherwise the plain text split into lines.
    static func lyrics(_ json: EncoreJSON) -> Lyrics? {
        let timed = json.first("timedLyricsData").array
        if !timed.isEmpty {
            let lines = timed.compactMap { entry -> LyricsLine? in
                guard let text = entry["lyricLine"].string else { return nil }
                return LyricsLine(startMs: entry.at("cueRange.startTimeMilliseconds").int, text: text)
            }
            let source = json.first("sourceMessage").string ?? json.first("footerLabel").string
            return Lyrics(lines: lines, source: source)
        }

        let shelf = json.first("musicDescriptionShelfRenderer")
        guard let body = shelf["description"].text else { return nil }
        let lines = body
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { LyricsLine(startMs: nil, text: $0.trimmingCharacters(in: .whitespaces)) }
        return Lyrics(lines: lines, source: shelf["footer"].text)
    }
}
