//
//  LiveWallpaperTests.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import AVFoundation
import Foundation
import SwiftUI
import Synchronization
import Testing
@testable import Thaw
import ThawUI

@Suite("Live wallpaper")
struct LiveWallpaperRuleTests {
    private let playing = LiveWallpaperRule.Conditions(isOn: true, hasVideo: true, isSeen: true)

    @Test("The video plays only while it's on, has a video and can be seen")
    func plays() {
        #expect(LiveWallpaperRule.plays(playing))
        var conditions = playing
        conditions.isOn = false
        #expect(!LiveWallpaperRule.plays(conditions))
        conditions = playing
        conditions.hasVideo = false
        #expect(!LiveWallpaperRule.plays(conditions))
        conditions = playing
        conditions.isSeen = false
        #expect(!LiveWallpaperRule.plays(conditions), "Covered by windows")
    }

    @Test("It rests while the displays sleep, the Mac is locked or another login has the screen")
    func restsWhileAway() {
        var conditions = playing
        conditions.screensAsleep = true
        #expect(!LiveWallpaperRule.plays(conditions))
        conditions = playing
        conditions.isLocked = true
        #expect(!LiveWallpaperRule.plays(conditions))
        conditions = playing
        conditions.sessionActive = false
        #expect(!LiveWallpaperRule.plays(conditions))
    }

    @Test("Battery power pauses it only when asked; Low Power Mode always does")
    func power() {
        var conditions = playing
        conditions.onBattery = true
        #expect(!LiveWallpaperRule.plays(conditions))
        conditions.pausesOnBattery = false
        #expect(LiveWallpaperRule.plays(conditions))
        conditions = playing
        conditions.lowPowerMode = true
        conditions.pausesOnBattery = false
        #expect(!LiveWallpaperRule.plays(conditions))
    }

    @Test("A 4K video keeps its size and goes to 240 frames a second, like Apple's aerials, over a 30 frame base layer")
    func plan4K() {
        let plan = LiveWallpaperRule.encodePlan(size: CGSize(width: 3840, height: 2160), seconds: 20)
        #expect(plan.width == 3840 && plan.height == 2160)
        #expect(plan.frameRate == 240)
        #expect(plan.baseLayerRate == 30)
        #expect(plan.seconds == 20)
        #expect((12_000_000 ... 20_000_000).contains(plan.bitRate), "Near Apple's 12 Mbit/s")
    }

    @Test("Bigger than 4K shrinks to fit, keeping its shape, and a long video is cut short")
    func planShrinks() {
        let plan = LiveWallpaperRule.encodePlan(size: CGSize(width: 7680, height: 3200), seconds: 600)
        #expect(plan.width == 3840 && plan.height == 1600)
        #expect(plan.seconds == LiveWallpaperRule.maxSeconds)
    }

    @Test("Odd sizes round down to even, and an unknown length is taken as the most")
    func planOddities() {
        let plan = LiveWallpaperRule.encodePlan(size: CGSize(width: 1281, height: 721), seconds: .nan)
        #expect(plan.width == 1280 && plan.height == 720)
        #expect(plan.seconds == LiveWallpaperRule.maxSeconds)
        #expect(plan.bitRate == 4_000_000, "Never under the floor")
    }

    @Test("A 30 frame video gets 7 frames made between each two of its own")
    func slotsFor30() {
        var slots = LiveWallpaperRule.FrameSlots(frameRate: 240)
        let first = slots.between(0, 1.0 / 30)
        #expect(first.map(\.index) == Array(0 ..< 8))
        #expect(first[0].phase == 0, "The video's own frame")
        #expect(first.dropFirst().map(\.phase).allSatisfy { $0 > 0 && $0 < 1 })
        #expect(abs(first[4].phase - 0.5) < 0.001)
        #expect(slots.between(1.0 / 30, 2.0 / 30).map(\.index) == Array(8 ..< 16), "The next pair carries on")
        #expect(slots.through(3.0 / 30) == Array(16 ..< 24), "The last frame holds to the end")
    }

    @Test("Frames at 24 and 29.97 a second fill every slot once, with none twice")
    func slotsForOddRates() {
        for rate in [24.0, 30000.0 / 1001] {
            var slots = LiveWallpaperRule.FrameSlots(frameRate: 240)
            let times = (0 ... 48).map { Double($0) / rate }
            let indices = zip(times, times.dropFirst()).flatMap { slots.between($0, $1).map(\.index) }
            #expect(indices == Array(0 ..< indices.count))
            #expect(abs(Double(indices.count) / 240 - times.last!) < 1.0 / 240)
        }
    }

    @Test("A video faster than 240 frames keeps its nearest frames and drops the rest, making none")
    func slotsForFastVideo() {
        var slots = LiveWallpaperRule.FrameSlots(frameRate: 240)
        let times = (0 ... 16).map { Double($0) / 480 }
        let filled = zip(times, times.dropFirst()).map { slots.between($0, $1) }
        #expect(filled.flatMap { $0 }.map(\.index) == Array(0 ..< 8))
        #expect(filled.flatMap { $0 }.allSatisfy { $0.phase == 0 })
        #expect(filled.map(\.count) == [1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0])
    }
}

@Suite("Live wallpaper catalog")
struct LiveWallpaperCatalogTests {
    /// The shape of Apple's catalog, cut down to one category and one asset.
    private let apple = Data("""
    {
      "assets" : [
        {
          "accessibilityLabel" : "Tahoe Day",
          "categories" : ["A33A55D9-EDEA-4596-A850-6C10B54FBBB5"],
          "id" : "4C108785-A7BA-422E-9C79-B0129F1D5550",
          "includeInShuffle" : true,
          "localizedNameKey" : "TA_L_002_NAME",
          "pointsOfInterest" : {},
          "preferredOrder" : 1,
          "previewImage" : "https://example.com/TA_L_002_thumbnail.png",
          "shotID" : "TA_L_002",
          "showInTopLevel" : true,
          "subcategories" : ["0DC99DD8-3386-4D1E-8878-C43E97EB710A"],
          "url-4K-SDR-240FPS" : "https://example.com/TA_L_002.mov"
        }
      ],
      "categories" : [
        {
          "id" : "A33A55D9-EDEA-4596-A850-6C10B54FBBB5",
          "localizedNameKey" : "AerialCategoryLandscapes",
          "preferredOrder" : 4,
          "subcategories" : []
        }
      ],
      "initialAssetCount" : 4,
      "localizationVersion" : "22L-1",
      "version" : 1
    }
    """.utf8)

    private let asset = LiveWallpaperCatalog.Asset(
        name: "Rain",
        video: URL(filePath: "/tmp/aerials/videos/a.mov"),
        thumbnail: URL(filePath: "/tmp/aerials/thumbnails/a.png")
    )

    private func object(_ data: Data) throws -> NSDictionary {
        try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    @Test("Adding lists Menubar's category after Apple's, and its asset with a file URL")
    func adds() throws {
        let added = try LiveWallpaperCatalog.adding(asset, to: apple)
        #expect(LiveWallpaperCatalog.contains(added))
        #expect(!LiveWallpaperCatalog.contains(apple))
        let catalog = try object(added)
        let assets = try #require(catalog["assets"] as? [[String: Any]])
        let ours = try #require(assets.first { $0["id"] as? String == LiveWallpaperCatalog.assetID })
        #expect(ours[LiveWallpaperCatalog.videoKey] as? String == "file:///tmp/aerials/videos/a.mov")
        #expect(ours["localizedNameKey"] as? String == "Rain")
        #expect(ours["categories"] as? [String] == [LiveWallpaperCatalog.categoryID])
        let categories = try #require(catalog["categories"] as? [[String: Any]])
        let category = try #require(categories.first { $0["id"] as? String == LiveWallpaperCatalog.categoryID })
        #expect(category["preferredOrder"] as? Int == 5)
        #expect(category["representativeAssetID"] as? String == LiveWallpaperCatalog.assetID)
    }

    @Test("Adding twice replaces Menubar's entries instead of repeating them")
    func addsOnce() throws {
        var renamed = asset
        renamed.name = "Snow"
        let twice = try LiveWallpaperCatalog.adding(renamed, to: LiveWallpaperCatalog.adding(asset, to: apple))
        let catalog = try object(twice)
        let assets = try #require(catalog["assets"] as? [[String: Any]])
        let categories = try #require(catalog["categories"] as? [[String: Any]])
        #expect(assets.count == 2)
        #expect(categories.count == 2)
        #expect(assets.last?["localizedNameKey"] as? String == "Snow")
    }

    @Test("Removing leaves Apple's catalog exactly as it was")
    func removes() throws {
        let removed = try LiveWallpaperCatalog.removing(from: LiveWallpaperCatalog.adding(asset, to: apple))
        #expect(try object(removed) == object(apple))
        #expect(try object(LiveWallpaperCatalog.removing(from: apple)) == object(apple), "Nothing to remove")
    }

    @Test("A file that isn't a catalog is refused, not overwritten")
    func refusesOtherFiles() {
        #expect(throws: LiveWallpaperCatalog.Failure.notACatalog) {
            try LiveWallpaperCatalog.adding(asset, to: Data("[1, 2]".utf8))
        }
        #expect(throws: LiveWallpaperCatalog.Failure.notACatalog) {
            try LiveWallpaperCatalog.removing(from: Data(#"{"assets": []}"#.utf8))
        }
        #expect(!LiveWallpaperCatalog.contains(Data("not json".utf8)))
    }

    @Test("It builds on the catalog macOS reads: the downloaded one, unless the built-in one is newer")
    func picksNewer() {
        let old = Data(#"{"assets": [], "categories": [], "version": 1}"#.utf8)
        let new = Data(#"{"assets": [], "categories": [], "version": 2}"#.utf8)
        let alsoNew = Data(#"{"assets": [], "categories": [], "version": 2, "same": true}"#.utf8)
        #expect(LiveWallpaperCatalog.newer(downloaded: old, builtIn: new) == new)
        #expect(LiveWallpaperCatalog.newer(downloaded: new, builtIn: old) == new)
        #expect(LiveWallpaperCatalog.newer(downloaded: alsoNew, builtIn: new) == alsoNew, "A tie goes to the downloaded one")
        #expect(LiveWallpaperCatalog.newer(downloaded: nil, builtIn: old) == old)
        #expect(LiveWallpaperCatalog.newer(downloaded: Data("junk".utf8), builtIn: old) == old)
        #expect(LiveWallpaperCatalog.newer(downloaded: nil, builtIn: nil) == nil)
    }
}

@Suite("Live wallpaper on the lock screen")
struct LiveWallpaperAerialTests {
    private final class Restarts: Sendable {
        let count = Mutex(0)
    }

    private let root = FileManager.default.temporaryDirectory.appending(path: "LiveWallpaperAerialTests-\(UUID().uuidString)")
    private let restarts = Restarts()

    /// A downloaded catalog from an older macOS, and the newer one built in.
    private static let downloaded = #"{"assets": [], "categories": [], "version": 1}"#
    private static let builtIn = #"{"assets": [{"id": "APPLE"}], "categories": [], "version": 2}"#

    /// A scratch aerials folder holding Apple's catalog, with an encoder that
    /// copies the source, or fails when told to.
    private func aerial(failing: Bool = false, builtIn: String? = nil) throws -> LiveWallpaperAerial {
        let manifest = root.appending(path: "aerials/manifest")
        try FileManager.default.createDirectory(at: manifest, withIntermediateDirectories: true)
        let catalog = manifest.appending(path: "entries.json")
        if !FileManager.default.fileExists(atPath: catalog.path) {
            try Data(Self.downloaded.utf8).write(to: catalog)
        }
        var builtInCatalog: URL?
        if let builtIn {
            let url = root.appending(path: "built-in entries.json")
            try Data(builtIn.utf8).write(to: url)
            builtInCatalog = url
        }
        let restarts = restarts
        return LiveWallpaperAerial(
            aerials: root.appending(path: "aerials"),
            backups: root.appending(path: "backups"),
            builtInCatalog: builtInCatalog,
            encode: { source, video, thumbnail, progress in
                if failing { throw CancellationError() }
                try FileManager.default.copyItem(at: source, to: video)
                try Data("png".utf8).write(to: thumbnail)
                progress(1)
            },
            restartAgent: { restarts.count.withLock { $0 += 1 } }
        )
    }

    private func source() throws -> URL {
        let url = root.appending(path: "Rain.mov")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("movie".utf8).write(to: url)
        return url
    }

    @Test("Adding puts the video, its thumbnail and its entry in place, backs up the catalog and restarts the agent")
    func installs() async throws {
        let aerial = try aerial()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(!aerial.isInstalled)
        try await aerial.install(source(), name: "Rain")
        #expect(aerial.isInstalled)
        #expect(try Data(contentsOf: aerial.video) == Data("movie".utf8))
        #expect(FileManager.default.fileExists(atPath: aerial.thumbnail.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.appending(path: "backups").path).count == 1)
        #expect(restarts.count.withLock { $0 } == 1)
        let left = try FileManager.default.contentsOfDirectory(atPath: aerial.video.deletingLastPathComponent().path)
        #expect(left == ["\(LiveWallpaperCatalog.assetID).mov"], "No half-made file left beside it")
    }

    @Test("Removing takes the entry and the files away again")
    func removes() async throws {
        let aerial = try aerial()
        defer { try? FileManager.default.removeItem(at: root) }
        try await aerial.install(source(), name: "Rain")
        try aerial.remove()
        #expect(!aerial.isInstalled)
        #expect(!FileManager.default.fileExists(atPath: aerial.video.path))
        #expect(!LiveWallpaperCatalog.contains(try Data(contentsOf: aerial.catalog)))
        #expect(restarts.count.withLock { $0 } == 2)
    }

    @Test("A failed encode changes nothing: no entry, no backup, no restart")
    func failedEncode() async throws {
        let aerial = try aerial(failing: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let before = try Data(contentsOf: aerial.catalog)
        await #expect(throws: CancellationError.self) {
            try await aerial.install(source(), name: "Rain")
        }
        #expect(try Data(contentsOf: aerial.catalog) == before)
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: "backups").path))
        #expect(restarts.count.withLock { $0 } == 0)
    }

    @Test("When macOS's built-in catalog is newer than the downloaded one, the entry goes on top of the built-in one")
    func buildsOnNewer() async throws {
        let aerial = try aerial(builtIn: Self.builtIn)
        defer { try? FileManager.default.removeItem(at: root) }
        try await aerial.install(source(), name: "Rain")
        #expect(aerial.isInstalled)
        let catalog = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: aerial.catalog)) as? [String: Any])
        #expect(catalog["version"] as? Int == 2)
        let ids = (catalog["assets"] as? [[String: Any]])?.compactMap { $0["id"] as? String }
        #expect(ids == ["APPLE", LiveWallpaperCatalog.assetID])
        let backups = try FileManager.default.contentsOfDirectory(at: root.appending(path: "backups"), includingPropertiesForKeys: nil)
        #expect(try backups.map { try String(contentsOf: $0, encoding: .utf8) } == [Self.downloaded], "The replaced file is kept")
    }

    @Test("With no downloaded catalog, the entry goes on top of the built-in one, and there's nothing to back up")
    func buildsOnBuiltIn() async throws {
        let aerial = try aerial(builtIn: Self.builtIn)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.removeItem(at: aerial.catalog.deletingLastPathComponent())
        try await aerial.install(source(), name: "Rain")
        #expect(aerial.isInstalled)
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: "backups").path))
    }

    @Test("Without any catalog it says so instead of making one")
    func noCatalog() async throws {
        let aerial = try aerial()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.removeItem(at: aerial.catalog)
        await #expect(throws: LiveWallpaperAerial.Failure.noCatalog) {
            try await aerial.install(source(), name: "Rain")
        }
    }

    @Test("Only the newest few catalog backups are kept")
    func keepsFewBackups() async throws {
        let aerial = try aerial()
        defer { try? FileManager.default.removeItem(at: root) }
        let backups = root.appending(path: "backups")
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        for day in 1 ... 7 {
            try Data().write(to: backups.appending(path: "entries 2026010\(day)T000000Z.json"))
        }
        try await aerial.install(source(), name: "Rain")
        let kept = try FileManager.default.contentsOfDirectory(atPath: backups.path)
        #expect(kept.count == LiveWallpaperAerial.backupsKept)
        #expect(!kept.contains("entries 20260101T000000Z.json"))
    }
}

@Suite("Live wallpaper encoding")
struct LiveWallpaperEncoderTests {
    @Test("A 30 frame video comes out as 10-bit HEVC at 240 frames in four temporal layers, with made-up frames between its own, plus a thumbnail")
    func encodes() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "LiveWallpaperEncoderTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appending(path: "source.mov")
        try await Self.writeSource(to: source, frameRate: 30, frames: 30)
        let video = folder.appending(path: "video.mov")
        let thumbnail = folder.appending(path: "thumbnail.png")
        try await LiveWallpaperEncoder.encode(source, to: video, thumbnail: thumbnail)

        let track = try #require(try await AVURLAsset(url: video).loadTracks(withMediaType: .video).first)
        let (formats, rate) = try await track.load(.formatDescriptions, .nominalFrameRate)
        #expect(formats.first.map(CMFormatDescriptionGetMediaSubType) == kCMVideoCodecType_HEVC)
        #expect(abs(rate - 240) < 1)
        let bytes = try Data(contentsOf: video)
        #expect(Self.groupEntries("tscl", in: bytes) == 4, "Temporal layers at 30, 60, 120 and 240 frames")
        #expect(bytes.range(of: Data("tsas".utf8)) != nil, "Temporal sub-layer access group")
        #expect(FileManager.default.fileExists(atPath: thumbnail.path))

        let greys = try await Self.greys(of: video, frames: 9)
        #expect(greys.count == 9)
        // The source's first two frames are grey 0 and 64; the frame halfway is made.
        #expect(greys[0] < 8 && abs(greys[8] - 64) < 8)
        #expect(abs(greys[4] - 32) < 12, "Made between the two, not a repeat: \(greys)")
    }

    /// The entry count of the movie's sample group description of type kind.
    private static func groupEntries(_ kind: String, in bytes: Data) -> Int? {
        var search = bytes.startIndex ..< bytes.endIndex
        while let found = bytes.range(of: Data("sgpd".utf8), in: search) {
            search = found.upperBound ..< bytes.endIndex
            let start = found.upperBound
            guard bytes.count >= start + 16, bytes[start + 4 ..< start + 8] == Data(kind.utf8) else { continue }
            // Version and flags, the kind, then for version 1 or 2 one more word.
            let version = bytes[start]
            let count = start + 8 + (version >= 1 ? 4 : 0)
            return bytes[count ..< count + 4].reduce(0) { $0 << 8 | Int($1) }
        }
        return nil
    }

    /// The middle pixel's grey, 0 to 255, of the movie's first frames.
    private static func greys(of video: URL, frames: Int) async throws -> [Double] {
        let asset = AVURLAsset(url: video)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        let provider = reader.outputProvider(for: output)
        try reader.start()
        var greys: [Double] = []
        while greys.count < frames, let sample = try await provider.next() {
            let grey = sample.withUnsafeSampleBuffer { buffer -> Double? in
                guard let pixels = CMSampleBufferGetImageBuffer(buffer) else { return nil }
                CVPixelBufferLockBaseAddress(pixels, .readOnly)
                defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
                guard let base = CVPixelBufferGetBaseAddress(pixels) else { return nil }
                let row = CVPixelBufferGetBytesPerRow(pixels)
                let middle = CVPixelBufferGetHeight(pixels) / 2 * row + CVPixelBufferGetWidth(pixels) / 2 * 4
                return Double(base.load(fromByteOffset: middle, as: UInt8.self))
            }
            if let grey { greys.append(grey) }
        }
        reader.cancelReading()
        return greys
    }

    /// A short H.264 movie of changing grey frames: 0, 64, 128, 192, 0…
    private static func writeSource(to url: URL, frameRate: Int32, frames: Int) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180,
        ])
        let receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: nil)
        try writer.start()
        writer.startSession(atSourceTime: .zero)
        for index in 0 ..< frames {
            try await receiver.append(greyFrame(index * 64 % 256), with: CMTime(value: CMTimeValue(index), timescale: frameRate))
        }
        receiver.finish()
        await writer.finishWriting()
        #expect(writer.status == .completed)
    }

    /// A 320 by 180 frame of one grey level.
    private static func greyFrame(_ level: Int) throws -> CVReadOnlyPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, nil, &made)
        let pixels = try #require(made)
        CVPixelBufferLockBaseAddress(pixels, [])
        if let base = CVPixelBufferGetBaseAddress(pixels) {
            memset(base, Int32(level), CVPixelBufferGetDataSize(pixels))
        }
        CVPixelBufferUnlockBaseAddress(pixels, [])
        // Made here and handed over whole; nothing else holds it.
        nonisolated(unsafe) let handedOver = pixels
        return CVReadOnlyPixelBuffer(unsafeBuffer: handedOver)
    }
}

@MainActor
@Suite("Live wallpaper settings", .serialized)
struct LiveWallpaperSettingsRenderTests {
    @Test("The section draws, and choosing a video redraws it")
    func draws() async throws {
        let keys = [MenubarLiveWallpaper.videoKey, MenubarLiveWallpaper.desktopKey]
        defer { keys.forEach(UserDefaults.standard.removeObject(forKey:)) }
        keys.forEach(UserDefaults.standard.removeObject(forKey:))
        // Never started, as in the Settings process, so nothing plays.
        let wallpaper = MenubarLiveWallpaper()
        let scratch = FileManager.default.temporaryDirectory.appending(path: "LiveWallpaperSettings-\(UUID().uuidString)")
        let aerial = LiveWallpaperAerial(aerials: scratch, backups: scratch, encode: { _, _, _, _ in }, restartAgent: {})
        let page = ThawForm {
            ThawSection("Live wallpaper") {
                MenubarLiveWallpaperSettings(wallpaper: wallpaper, lockScreen: LiveWallpaperLockScreen(aerial: aerial))
            }
        }
        let render = OffscreenRender(settingsPage: page, appState: AppState(), size: CGSize(width: 760, height: 620))
        let before = try #require(await render.pixels { $0.contains { $0 != 0 } })
        wallpaper.videoPath = "/Users/example/Movies/Rain on the window.mov"
        #expect(await render.pixels { $0 != before } != nil, "The video's name shows")
        if let folder = ProcessInfo.processInfo.environment["LIVE_WALLPAPER_SHOTS"] {
            try Self.save(render.host, to: URL(filePath: folder).appending(path: "live-wallpaper-settings.png"))
        }
    }

    private static func save(_ view: NSView, to url: URL) throws {
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
    }
}
