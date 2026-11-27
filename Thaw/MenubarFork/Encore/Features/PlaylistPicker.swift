//
//  PlaylistPicker.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation
import Observation

/// Save to playlist: your playlists, each ticked if it has the item already;
/// picking one adds the item to it or takes it out again, as on the website.
@MainActor
@Observable
final class PlaylistPicker {
    enum LoadState: Equatable { case loading, loaded, failed(String) }

    /// The item's title, shown over the list.
    let title: String
    private(set) var state: LoadState = .loading
    private(set) var choices: [PlaylistChoice] = []
    /// Playlists with a change on its way.
    private(set) var changing: Set<String> = []
    /// Why the last change didn't happen.
    private(set) var error: String?

    @ObservationIgnored private let videoIds: [String]
    @ObservationIgnored private let playlistId: String?
    @ObservationIgnored private let client: InnerTubeClient

    init(title: String, videoIds: [String], playlistId: String?, client: InnerTubeClient) {
        self.title = title
        self.videoIds = videoIds
        self.playlistId = playlistId
        self.client = client
    }

    func load() async {
        state = .loading
        do {
            choices = try await client.playlistChoices(videoIds: videoIds, playlistId: playlistId)
            state = .loaded
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Adds the item to choice, or takes it out if it's there.
    func toggle(_ choice: PlaylistChoice) async {
        guard !changing.contains(choice.id),
              let command = choice.contains ? choice.remove : choice.add
        else { return }
        changing.insert(choice.id)
        defer { changing.remove(choice.id) }
        error = nil
        do {
            try await client.perform(command)
            if let index = choices.firstIndex(where: { $0.id == choice.id }) { choices[index].contains.toggle() }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
