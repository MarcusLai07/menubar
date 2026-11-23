//
//  EncoreLayoutTests.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import Thaw

@Suite("Encore's layout as its window is resized")
@MainActor
struct EncoreLayoutTests {
    /// The room Now Playing has in a window of size: the window at its zoom, less the header.
    private func nowPlaying(inWindow size: CGSize) -> CGSize {
        let scale = WidgetRoot.contentScale(for: size)
        return CGSize(width: size.width / scale, height: size.height / scale - 50)
    }

    @Test("The zoom follows the window's shorter side, within its limits")
    func zoom() {
        #expect(WidgetRoot.contentScale(for: CGSize(width: 560, height: 640)) == 1)
        #expect(abs(WidgetRoot.contentScale(for: CGSize(width: 460, height: 640)) - 460.0 / 560) < 0.001, "The default size zooms as before")
        #expect(WidgetRoot.contentScale(for: CGSize(width: 900, height: 320)) == 0.8, "Short and wide no longer zooms in")
        #expect(WidgetRoot.contentScale(for: CGSize(width: 900, height: 1200)) == 1.4)
        #expect(WidgetRoot.contentScale(for: CGSize(width: 380, height: 320)) == 0.8)
    }

    @Test("A tall window shows the big cover, and Up next and Lyrics keep their room under it")
    func large() throws {
        let defaultSize = NowPlayingLayout.fitting(nowPlaying(inWindow: CGSize(width: 460, height: 640)))
        #expect(!defaultSize.isBeside)
        let cover = try #require(defaultSize.cover)
        #expect(cover >= NowPlayingLayout.smallestCover)

        let tall = NowPlayingLayout.fitting(nowPlaying(inWindow: CGSize(width: 560, height: 1100)))
        #expect(try #require(tall.cover) > cover, "More height, a bigger cover")
    }

    @Test("A short window gets the compact song, above the lists or beside them when wide")
    func compact() {
        let smallest = NowPlayingLayout.fitting(nowPlaying(inWindow: DeskCardKind.encore.minSize))
        #expect(smallest == NowPlayingLayout(isBeside: false, cover: nil, songWidth: nil))

        let shortWide = NowPlayingLayout.fitting(nowPlaying(inWindow: CGSize(width: 900, height: 320)))
        #expect(shortWide.isBeside && shortWide.cover == nil)

        let wide = NowPlayingLayout.fitting(nowPlaying(inWindow: CGSize(width: 900, height: 700)))
        #expect(wide.isBeside && wide.cover != nil, "Wide with height to spare: the big cover beside the lists")
    }

    @Test("Whenever the big cover shows above the lists, it leaves them their room")
    func listsKeepRoom() {
        for width in stride(from: 380.0, through: 900, by: 40) {
            for height in stride(from: 320.0, through: 1200, by: 40) {
                let room = nowPlaying(inWindow: CGSize(width: width, height: height))
                let layout = NowPlayingLayout.fitting(room)
                guard !layout.isBeside, let cover = layout.cover else { continue }
                let used = NowPlayingLayout.padding.top + NowPlayingLayout.padding.bottom + cover
                    + NowPlayingLayout.largeSongHeight + NowPlayingLayout.gap + NowPlayingLayout.listsHeight
                #expect(used <= room.height + 0.5, "\(width)×\(height)")
            }
        }
    }

    @Test("The ••• button counts a press as a drag once the pointer has moved a few points")
    func dragOrClick() {
        #expect(!EncoreMenuButton.isDrag(.zero))
        #expect(!EncoreMenuButton.isDrag(CGSize(width: 2, height: 2)), "A wobble while clicking")
        #expect(EncoreMenuButton.isDrag(CGSize(width: 3, height: 0)))
        #expect(EncoreMenuButton.isDrag(CGSize(width: 0, height: -5)))
    }

    @Test("Dragging the handle moves the window as far as the pointer went")
    func windowFollowsPointer() {
        let moved = DeskPanel.dragged(CGPoint(x: 100, y: 200), from: CGPoint(x: 10, y: 10), to: CGPoint(x: 25, y: 5))
        #expect(moved == CGPoint(x: 115, y: 195))
    }

    @Test("The mini player's speaker shows the volume")
    func speaker() {
        #expect(VolumeSlider.symbol(for: 0) == "speaker.slash.fill")
        #expect(VolumeSlider.symbol(for: 0.2) == "speaker.wave.1.fill")
        #expect(VolumeSlider.symbol(for: 0.5) == "speaker.wave.2.fill")
        #expect(VolumeSlider.symbol(for: 1) == "speaker.wave.3.fill")
    }
}
