//
//  PlayerService.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation
import Observation
import os

/// What's playing, as the hidden page reports it, plus Up next and lyrics
/// fetched from the API. The page owns the queue: Encore asks it to play
/// things and shows what it does.
@MainActor
@Observable
final class PlayerService {
    struct Track: Equatable {
        let videoId: String
        var title: String
        var artist: String
        var album: String?
        var artwork: URL?

        var byline: String { [artist, album].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " • ") }
    }

    private let logger = Logger(subsystem: "com.marcuslai.Menubar", category: "player")
    private let page: PlayerPage
    private let client: InnerTubeClient

    private(set) var track: Track?
    private(set) var isPlaying = false
    private(set) var isAd = false
    private(set) var duration: Double = 0
    private(set) var volume: Double = 1
    private(set) var playlistId: String?
    /// The last reported position and when it arrived; views interpolate between reports.
    private(set) var reportedPosition: Double = 0
    private(set) var reportedAt = Date()
    /// Set while a play request is on its way, so the UI can show a spinner.
    private(set) var isStarting = false

    private(set) var upNext: WatchNext?
    private(set) var upNextError: String?
    private(set) var lyrics: Lyrics?
    private(set) var lyricsState: LoadState = .idle

    enum LoadState: Equatable { case idle, loading, loaded, unavailable, failed(String) }

    @ObservationIgnored private var upNextTask: Task<Void, Never>?
    @ObservationIgnored private var lastPageQueue: Date?
    @ObservationIgnored private var lyricsFor: String?

    init(page: PlayerPage, client: InnerTubeClient) {
        self.page = page
        self.client = client
    }

    /// The song's artwork, or its Up next thumbnail while an ad hides the real one.
    var artwork: URL? {
        if let artwork = track?.artwork { return artwork }
        guard let videoId = track?.videoId,
              let thumb = upNext?.queue.first(where: { $0.videoId == videoId })?.thumbnail
        else { return nil }
        return ItemParser.resized(thumb, to: 544)
    }

    /// The position now, estimated from the last report while playing.
    func position(at date: Date = Date()) -> Double {
        guard isPlaying, !isAd else { return reportedPosition }
        return min(reportedPosition + date.timeIntervalSince(reportedAt), max(duration, reportedPosition))
    }

    // MARK: - Commands

    func play(_ endpoint: Endpoint?, from position: Double? = nil) {
        guard let endpoint, endpoint.isPlayable else { return }
        isStarting = true
        Task {
            await page.play(endpoint, from: position)
            try? await Task.sleep(for: .seconds(8))
            isStarting = false
        }
    }

    func togglePlay() {
        if isPlaying {
            page.pause()
        } else if page.isAsleep, let track {
            // The page was unloaded while paused: load the same song again, at the same spot.
            play(.watch(videoId: track.videoId, playlistId: playlistId), from: position())
        } else {
            page.resume()
        }
    }

    func next() {
        if page.isAsleep { step(1) } else { page.next() }
    }

    func previous() {
        if page.isAsleep { step(-1) } else { page.previous() }
    }

    /// Moves along Up next while the page is unloaded, as it has no queue to step through.
    private func step(_ offset: Int) {
        guard let queue = upNext?.queue,
              let index = queue.firstIndex(where: { $0.videoId == track?.videoId }),
              queue.indices.contains(index + offset)
        else { return }
        jump(to: queue[index + offset])
    }

    func seek(to seconds: Double) {
        guard !isAd else { return }
        reportedPosition = seconds
        reportedAt = Date()
        page.seek(to: seconds)
    }

    func skip(by seconds: Double) { seek(to: max(0, min(duration, position() + seconds))) }

    func setVolume(_ fraction: Double) {
        volume = fraction
        page.setVolume(fraction)
    }

    /// Jumps to a song already in Up next, within the same queue.
    func jump(to item: QueueItem) {
        play(item.endpoint ?? .watch(videoId: item.videoId, playlistId: playlistId))
    }

    // MARK: - Updates from the page

    func apply(_ state: PageState) {
        isAd = state.ad
        isPlaying = state.playing
        // While an ad plays these describe the ad, so the bar shows its progress.
        if state.duration > 0 { duration = state.duration }
        reportedPosition = state.position
        reportedAt = Date()
        volume = state.volume

        guard let videoId = state.videoId else { return }
        let changedSong = track?.videoId != videoId
        let changedList = state.playlistId != nil && state.playlistId != playlistId
        if changedSong {
            track = Track(videoId: videoId, title: state.title ?? "", artist: state.artist ?? "", album: state.album, artwork: state.artwork)
            isStarting = false
            lyrics = nil
            lyricsState = .idle
            lyricsFor = nil
        } else if !state.ad, var current = track {
            // Media session metadata can arrive a moment after the song starts.
            if let title = state.title, !title.isEmpty { current.title = title }
            if let artist = state.artist, !artist.isEmpty { current.artist = artist }
            if let album = state.album, !album.isEmpty { current.album = album }
            if let artwork = state.artwork { current.artwork = artwork }
            if current != track { track = current }
        }
        if state.playlistId != nil { playlistId = state.playlistId }
        if changedSong || changedList { refreshUpNext(videoId: videoId, changedList: changedList) }
    }

    // MARK: - Up next

    /// The page's own queue, which is what will really play next.
    func applyQueue(_ items: [QueueItem]) {
        guard !items.isEmpty else { return }
        lastPageQueue = Date()
        upNextTask?.cancel()
        upNext = WatchNext(queue: items, playlistId: playlistId)
        upNextError = nil
    }

    /// The page sends its queue as the song changes. Only if it doesn't (YouTube
    /// changed the page) does Encore ask the API, whose radio order may differ.
    private func refreshUpNext(videoId: String, changedList: Bool) {
        // Moving within the same queue only moves the highlight until the page's update arrives.
        if !changedList, var queue = upNext?.queue, queue.contains(where: { $0.videoId == videoId }) {
            for index in queue.indices { queue[index].isSelected = queue[index].videoId == videoId }
            upNext?.queue = queue
            return
        }
        upNextTask?.cancel()
        let list = playlistId
        let changedAt = Date()
        upNextTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            if let last = lastPageQueue, last > changedAt, upNext?.queue.contains(where: { $0.videoId == videoId }) == true {
                return
            }
            logger.notice("No queue from the page; asking the API for Up next")
            do {
                let result = try await client.next(videoId: videoId, playlistId: list)
                guard !Task.isCancelled, track?.videoId == videoId else { return }
                upNext = result
                upNextError = nil
            } catch {
                guard !Task.isCancelled else { return }
                upNextError = error.localizedDescription
                logger.error("Up next failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func loadMoreUpNext() async {
        guard let token = upNext?.continuation else { return }
        upNext?.continuation = nil
        guard let more = try? await client.next(continuation: token) else { return }
        let start = upNext?.queue.count ?? 0
        var added = more.queue
        for index in added.indices {
            added[index].id = "\(added[index].videoId)#\(start + index)"
            added[index].isSelected = added[index].videoId == track?.videoId
        }
        upNext?.queue += added
        upNext?.continuation = more.continuation
    }

    // MARK: - Lyrics

    func loadLyrics() async {
        guard let videoId = track?.videoId, lyricsFor != videoId else { return }
        lyricsFor = videoId
        lyricsState = .loading
        do {
            // The lyrics tab id is per song, from that song's own `next` response.
            let watch = try await client.next(videoId: videoId, playlistId: nil)
            guard track?.videoId == videoId else { return }
            guard let browseId = watch.lyricsBrowseId else {
                lyricsState = .unavailable
                return
            }
            let result = try await client.lyrics(browseId: browseId)
            guard track?.videoId == videoId else { return }
            lyrics = result
            lyricsState = result == nil ? .unavailable : .loaded
        } catch {
            lyricsState = .failed(error.localizedDescription)
            lyricsFor = nil
        }
    }
}
