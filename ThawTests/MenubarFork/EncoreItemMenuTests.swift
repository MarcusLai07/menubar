//
//  EncoreItemMenuTests.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import Thaw

@Suite("Encore's right-click menus and Up next changes")
@MainActor
struct EncoreItemMenuTests {
    private func json(_ text: String) throws -> EncoreJSON {
        try EncoreJSON(data: Data(text.utf8))
    }

    /// A song's ⋮ menu as YouTube Music sends it, trimmed to the parts Encore reads.
    private let songMenu = """
    {"menuRenderer":{"items":[
      {"menuNavigationItemRenderer":{"text":{"runs":[{"text":"Start mix"}]},"icon":{"iconType":"MIX"},
        "navigationEndpoint":{"watchEndpoint":{"videoId":"abc","playlistId":"RDAMVMabc","params":"wAEB"}}}},
      {"menuServiceItemRenderer":{"text":{"runs":[{"text":"Play next"}]},"icon":{"iconType":"QUEUE_PLAY_NEXT"},
        "serviceEndpoint":{"clickTrackingParams":"x","queueAddEndpoint":{"queueTarget":{"videoId":"abc"},
          "queueInsertPosition":"INSERT_AFTER_CURRENT_VIDEO",
          "commands":[{"addToToastAction":{"item":{"notificationTextRenderer":{"successResponseText":{"runs":[{"text":"Song will play next"}]}}}}}]}}}},
      {"toggleMenuServiceItemRenderer":{"defaultText":{"runs":[{"text":"Add to liked songs"}]},"defaultIcon":{"iconType":"FAVORITE"},
        "defaultServiceEndpoint":{"likeEndpoint":{"status":"LIKE","target":{"videoId":"abc"}}},
        "toggledText":{"runs":[{"text":"Remove from liked songs"}]},"toggledIcon":{"iconType":"UNFAVORITE"},
        "toggledServiceEndpoint":{"likeEndpoint":{"status":"INDIFFERENT","target":{"videoId":"abc"}}}}},
      {"menuServiceItemDownloadRenderer":{"serviceEndpoint":{"offlineVideoEndpoint":{"videoId":"abc"}}}},
      {"menuNavigationItemRenderer":{"text":{"runs":[{"text":"Save to playlist"}]},"icon":{"iconType":"ADD_TO_PLAYLIST"},
        "navigationEndpoint":{"addToPlaylistEndpoint":{"videoId":"abc"}}}},
      {"menuServiceItemRenderer":{"text":{"runs":[{"text":"Remove from playlist"}]},"icon":{"iconType":"REMOVE_FROM_PLAYLIST"},
        "serviceEndpoint":{"playlistEditEndpoint":{"playlistId":"RDAMVMxyz","actions":[{"action":"ACTION_REMOVE_VIDEO","removedVideoId":"abc"}]}}}},
      {"menuServiceItemRenderer":{"text":{"runs":[{"text":"Remove from queue"}]},"icon":{"iconType":"REMOVE"},
        "serviceEndpoint":{"removeFromQueueEndpoint":{"videoId":"abc","itemId":"7"}}}},
      {"menuNavigationItemRenderer":{"text":{"runs":[{"text":"Go to album"}]},"icon":{"iconType":"ALBUM"},
        "navigationEndpoint":{"browseEndpoint":{"browseId":"MPREb_1","browseEndpointContextSupportedConfigs":{"browseEndpointContextMusicConfig":{"pageType":"MUSIC_PAGE_TYPE_ALBUM"}}}}}},
      {"menuNavigationItemRenderer":{"text":{"runs":[{"text":"Share"}]},"icon":{"iconType":"SHARE"},
        "navigationEndpoint":{"shareEntityEndpoint":{"serializedShareEntity":"CgthYmM="}}}},
      {"menuServiceItemRenderer":{"text":{"runs":[{"text":"Report"}]},
        "serviceEndpoint":{"modalEndpoint":{"modal":{}}}}}
    ]}}
    """

    @Test("A song's menu keeps the entries Encore can carry out, in YouTube's order")
    func songMenuEntries() throws {
        let entries = try ItemParser.menu(json(songMenu))
        #expect(entries.map(\.action.title) == [
            "Start mix", "Play next", "Add to liked songs", "Save to playlist", "Remove from queue", "Go to album", "Share",
        ], "Download, Report and removing from a radio's playlist are left out")

        guard case let .open(mix) = entries[0].action.effect else {
            Issue.record("Start mix should play")
            return
        }
        #expect(mix.kind == .watch && mix.playlistId == "RDAMVMabc")
        #expect(entries[0].action.symbol == "dot.radiowaves.left.and.right")

        guard case let .queue(playNext) = entries[1].action.effect else {
            Issue.record("Play next should change the queue")
            return
        }
        #expect(playNext.hasPrefix(#"{"queueAddEndpoint""#), "Wrapped in its key, as the page takes it")
        #expect(!playNext.contains("clickTrackingParams"))
        #expect(entries[1].action.toast == "Song will play next")

        if case let .saveToPlaylist(videoIds, playlistId) = entries[3].action.effect {
            #expect(videoIds == ["abc"] && playlistId == nil)
        } else {
            Issue.record("Save to playlist should open the list of playlists")
        }
        if case .removeFromQueue = entries[4].action.effect {} else { Issue.record("Remove from queue belongs to the queue") }
        if case let .open(album) = entries[5].action.effect {
            #expect(album.pageType == "MUSIC_PAGE_TYPE_ALBUM")
        } else {
            Issue.record("Go to album should open the album")
        }
        #expect(entries[6].action.effect == .share)
    }

    @Test("A like flips between its two sides, and remembers which side shows")
    func toggle() throws {
        let entry = try #require(ItemParser.menu(json(songMenu)).first { $0.action.title == "Add to liked songs" })
        #expect(entry.flipped?.title == "Remove from liked songs")
        guard case let .account(like) = entry.action.effect, case let .account(unlike)? = entry.flipped?.effect else {
            Issue.record("Both sides change the account")
            return
        }
        let likeRequest = try #require(InnerTubeClient.request(for: json(like)))
        #expect(likeRequest.path == "like/like")
        #expect((likeRequest.body["target"] as? [String: Any])?["videoId"] as? String == "abc")
        #expect(try InnerTubeClient.request(for: json(unlike))?.path == "like/removelike")
        #expect(entry.key == like, "Remembered by its first side, whichever side shows")
    }

    @Test("A song already liked starts on its other side")
    func toggledAlready() throws {
        let entry = try #require(ItemParser.menuEntry(json("""
        {"toggleMenuServiceItemRenderer":{"isToggled":true,
          "defaultText":{"runs":[{"text":"Save to library"}]},"defaultServiceEndpoint":{"feedbackEndpoint":{"feedbackToken":"add"}},
          "toggledText":{"runs":[{"text":"Remove from library"}]},"toggledServiceEndpoint":{"feedbackEndpoint":{"feedbackToken":"remove"}}}}
        """)))
        #expect(entry.action.title == "Remove from library")
        #expect(entry.flipped?.title == "Save to library")
    }

    @Test("Account changes are sent where YouTube's own client sends them")
    func accountRequests() throws {
        let feedback = try #require(InnerTubeClient.request(for: json(#"{"feedbackEndpoint":{"feedbackToken":"tok"}}"#)))
        #expect(feedback.path == "feedback")
        #expect(feedback.body["feedbackTokens"] as? [String] == ["tok"])

        let edit = try #require(InnerTubeClient.request(for: json(
            #"{"playlistEditEndpoint":{"playlistId":"PL1","actions":[{"action":"ACTION_ADD_VIDEO","addedVideoId":"abc"}]}}"#
        )))
        #expect(edit.path == "browse/edit_playlist")
        #expect(edit.body["playlistId"] as? String == "PL1")
        #expect((edit.body["actions"] as? [[String: Any]])?.first?["addedVideoId"] as? String == "abc")

        #expect(try InnerTubeClient.request(for: json(#"{"subscribeEndpoint":{"channelIds":["UC1"]}}"#))?.path == "subscription/subscribe")
        #expect(try InnerTubeClient.request(for: json(#"{"modalEndpoint":{}}"#)) == nil)
    }

    @Test("Removing a song from your own playlist takes it out of the list")
    func removeFromPlaylist() throws {
        let entry = try #require(ItemParser.menuEntry(json("""
        {"menuServiceItemRenderer":{"text":{"runs":[{"text":"Remove from playlist"}]},"icon":{"iconType":"REMOVE_FROM_PLAYLIST"},
          "serviceEndpoint":{"playlistEditEndpoint":{"playlistId":"PLmine","actions":[{"setVideoId":"S1","action":"ACTION_REMOVE_VIDEO","removedVideoId":"abc"}]}}}}
        """)))
        #expect(entry.action.removesItem)
        #expect(entry.action.symbol == "text.badge.minus")
    }

    @Test("Save to playlist lists your playlists and whether each has the song")
    func playlistChoices() throws {
        let choices = try ItemParser.playlistChoices(json("""
        {"contents":[{"addToPlaylistRenderer":{"playlists":[
          {"playlistAddToOptionRenderer":{"playlistId":"PL1","title":{"simpleText":"Drive"},"containsSelectedVideos":"ALL",
            "addToPlaylistServiceEndpoint":{"playlistEditEndpoint":{"playlistId":"PL1","actions":[{"action":"ACTION_ADD_VIDEO","addedVideoId":"abc"}]}},
            "removeFromPlaylistServiceEndpoint":{"playlistEditEndpoint":{"playlistId":"PL1","actions":[{"action":"ACTION_REMOVE_VIDEO_BY_VIDEO_ID","removedVideoId":"abc"}]}}}},
          {"playlistAddToOptionRenderer":{"playlistId":"PL2","title":{"runs":[{"text":"Gym"}]},"containsSelectedVideos":"NONE",
            "addToPlaylistServiceEndpoint":{"playlistEditEndpoint":{"playlistId":"PL2","actions":[{"action":"ACTION_ADD_VIDEO","addedVideoId":"abc"}]}}}}
        ]}}]}
        """))
        #expect(choices.map(\.title) == ["Drive", "Gym"])
        #expect(choices.map(\.contains) == [true, false])
        #expect(choices[0].remove?.hasPrefix(#"{"playlistEditEndpoint""#) == true)
        #expect(choices[1].remove == nil && choices[1].add != nil)
    }

    @Test("A song from the page's queue keeps its menu, its place and an id that moves with it")
    func pageQueueEntry() throws {
        let item = try #require(WatchParser.queueItem(json("""
        {"videoId":"abc","title":{"runs":[{"text":"Song"}]},"canReorder":true,"encoreIndex":4,"menu":\(songMenu)}
        """), position: 2))
        #expect(item.id == "abc#q7", "The page's own id for the entry, not its position")
        #expect(item.pageIndex == 4)
        #expect(item.canReorder)
        #expect(item.menu.count == 7)

        let fromAPI = try #require(WatchParser.queueItem(json(#"{"videoId":"abc","title":{"runs":[{"text":"Song"}]}}"#), position: 2))
        #expect(fromAPI.id == "abc#2")
        #expect(fromAPI.pageIndex == nil && !fromAPI.canReorder, "A song only the API listed can't be moved")
    }

    private func queue(_ ids: [String], slots: [Int?]) -> [QueueItem] {
        zip(ids, slots).map { id, slot in
            QueueItem(id: id, videoId: id, title: id, byline: [], duration: nil, thumbnail: nil, isSelected: false,
                      endpoint: nil, pageIndex: slot, canReorder: slot != nil)
        }
    }

    @Test("A moved song takes the place in the page's list of the one it stands in for")
    func moving() {
        let list = queue(["a", "b", "c", "d"], slots: [0, 1, 2, 3])
        let up = PlayerService.moving(list, from: 3, to: 1)
        #expect(up.map(\.id) == ["a", "d", "b", "c"])
        #expect(up.map(\.pageIndex) == [0, 1, 2, 3])

        let down = PlayerService.moving(list, from: 0, to: 2)
        #expect(down.map(\.id) == ["b", "c", "a", "d"])
        #expect(down.map(\.pageIndex) == [0, 1, 2, 3])

        // A song only the API listed, after the page's, keeps no place there.
        let withMore = queue(["a", "b", "c", "x"], slots: [0, 1, 2, nil])
        let moved = PlayerService.moving(withMore, from: 2, to: 0)
        #expect(moved.map(\.id) == ["c", "a", "b", "x"])
        #expect(moved.map(\.pageIndex) == [0, 1, 2, nil])
    }

    @Test("A dragged song lands a row at a time, within the list")
    func dragDestination() {
        let row = QueueRow.height
        #expect(UpNextList.destination(from: 3, offset: 0, count: 10) == 3)
        #expect(UpNextList.destination(from: 3, offset: row * 0.4, count: 10) == 3, "Less than half a row stays put")
        #expect(UpNextList.destination(from: 3, offset: row * 0.6, count: 10) == 4)
        #expect(UpNextList.destination(from: 3, offset: -row * 2, count: 10) == 1)
        #expect(UpNextList.destination(from: 3, offset: -row * 9, count: 10) == 0)
        #expect(UpNextList.destination(from: 3, offset: row * 20, count: 10) == 9)
    }

    @Test("Share copies the item's music.youtube.com address")
    func links() throws {
        let song = MediaItem(id: "abc#0", kind: .song, title: "Song", subtitle: [], thumbnail: nil, open: nil, play: nil, videoId: "abc")
        #expect(song.link?.absoluteString == "https://music.youtube.com/watch?v=abc")

        let album = MediaItem(id: "MPREb#0", kind: .album, title: "Album", subtitle: [], thumbnail: nil,
                              open: .browse("MPREb_1"), play: .watch(videoId: "abc", playlistId: "OLAK5uy_1"), videoId: nil)
        #expect(album.link?.absoluteString == "https://music.youtube.com/playlist?list=OLAK5uy_1")

        let playlist = MediaItem(id: "VL#0", kind: .playlist, title: "Mine", subtitle: [], thumbnail: nil,
                                 open: .browse("VLPL123"), play: nil, videoId: nil)
        #expect(playlist.link?.absoluteString == "https://music.youtube.com/playlist?list=PL123")

        let artist = MediaItem(id: "UC#0", kind: .artist, title: "Artist", subtitle: [], thumbnail: nil,
                               open: .browse("UC123"), play: nil, videoId: nil)
        #expect(artist.link?.absoluteString == "https://music.youtube.com/channel/UC123")
    }
}
