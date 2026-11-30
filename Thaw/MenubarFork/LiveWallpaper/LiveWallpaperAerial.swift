//
//  LiveWallpaperAerial.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation
import MenuBarModel

/// Puts a video among macOS's aerial wallpapers, so it can be the lock
/// screen and the screen saver, and takes it out again.
///
/// It writes only the person's own files, so it needs no password: the
/// re-encoded video and its thumbnail, named after Menubar's asset, and
/// Menubar's entry in the catalog (LiveWallpaperCatalog). A copy of the
/// catalog is kept before each change. The wallpaper agent is restarted
/// afterwards to read the catalog again; macOS starts it straight back up.
nonisolated struct LiveWallpaperAerial: Sendable {
    enum Failure: Error, Equatable {
        /// This macOS keeps no aerials catalog where Menubar looks.
        case noCatalog
    }

    typealias Encode = @Sendable (_ source: URL, _ video: URL, _ thumbnail: URL, _ progress: @escaping @Sendable (Double) -> Void) async throws -> Void

    /// Apple's aerials folder, or a scratch one in tests.
    var aerials: URL
    var backups: URL
    /// The catalog macOS ships inside its aerials extension. It's used
    /// instead of the downloaded one when it's newer (LiveWallpaperCatalog).
    var builtInCatalog: URL?
    var encode: Encode
    var restartAgent: @Sendable () -> Void

    /// The person's real aerials folder, with the real encoder.
    static let live = LiveWallpaperAerial(
        aerials: URL.applicationSupportDirectory.appending(path: "com.apple.wallpaper/aerials"),
        backups: URL.applicationSupportDirectory
            .appending(path: ThawMenuBarIdentity.bundleIdentifier)
            .appending(path: "LiveWallpaper/Catalog backups"),
        builtInCatalog: URL(filePath: "/System/Library/ExtensionKit/Extensions/WallpaperAerialsExtension.appex/Contents/Resources/entries.json"),
        encode: { source, video, thumbnail, progress in
            try await LiveWallpaperEncoder.encode(source, to: video, thumbnail: thumbnail, progress: progress)
        },
        restartAgent: restartWallpaperAgent
    )

    var catalog: URL {
        aerials.appending(path: "manifest/entries.json")
    }

    var video: URL {
        aerials.appending(path: "videos/\(LiveWallpaperCatalog.assetID).mov")
    }

    var thumbnail: URL {
        aerials.appending(path: "thumbnails/\(LiveWallpaperCatalog.assetID).png")
    }

    /// Whether the catalog lists Menubar's video and the video is there.
    var isInstalled: Bool {
        guard let data = try? Data(contentsOf: catalog) else { return false }
        return LiveWallpaperCatalog.contains(data) && FileManager.default.fileExists(atPath: video.path)
    }

    /// Re-encodes source and lists it in the catalog under name, replacing
    /// Menubar's earlier video. Until the new video is ready the old one
    /// stays, so a failed or cancelled encode changes nothing.
    @concurrent
    func install(_ source: URL, name: String, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        guard LiveWallpaperCatalog.newer(downloaded: try? Data(contentsOf: catalog), builtIn: builtIn) != nil else {
            throw Failure.noCatalog
        }
        let files = FileManager.default
        try files.createDirectory(at: video.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.createDirectory(at: thumbnail.deletingLastPathComponent(), withIntermediateDirectories: true)
        let newVideo = video.deletingPathExtension().appendingPathExtension("encoding.mov")
        let newThumbnail = thumbnail.deletingPathExtension().appendingPathExtension("encoding.png")
        defer {
            try? files.removeItem(at: newVideo)
            try? files.removeItem(at: newThumbnail)
        }
        try await encode(source, newVideo, newThumbnail, progress)
        try Task.checkCancellation()
        // Read again: macOS may have refreshed the catalog while the video encoded.
        let downloaded = try? Data(contentsOf: catalog)
        guard let base = LiveWallpaperCatalog.newer(downloaded: downloaded, builtIn: builtIn) else {
            throw Failure.noCatalog
        }
        if let downloaded {
            try backUp(downloaded)
        }
        try swap(newVideo, into: video)
        try swap(newThumbnail, into: thumbnail)
        let asset = LiveWallpaperCatalog.Asset(name: name, video: video, thumbnail: thumbnail)
        try files.createDirectory(at: catalog.deletingLastPathComponent(), withIntermediateDirectories: true)
        try LiveWallpaperCatalog.adding(asset, to: base).write(to: catalog, options: .atomic)
        restartAgent()
    }

    private var builtIn: Data? {
        builtInCatalog.flatMap { try? Data(contentsOf: $0) }
    }

    /// Takes Menubar's entry out of the catalog and deletes its video and thumbnail.
    func remove() throws {
        if let data = try? Data(contentsOf: catalog), LiveWallpaperCatalog.contains(data) {
            try backUp(data)
            try LiveWallpaperCatalog.removing(from: data).write(to: catalog, options: .atomic)
        }
        try? FileManager.default.removeItem(at: video)
        try? FileManager.default.removeItem(at: thumbnail)
        restartAgent()
    }

    /// The newest copies kept, oldest dropped first.
    static let backupsKept = 5

    private func backUp(_ data: Data) throws {
        let files = FileManager.default
        try files.createDirectory(at: backups, withIntermediateDirectories: true)
        // Digits only, so names sort by time.
        let stamp = Date.now.formatted(
            .iso8601.year().month().day().dateSeparator(.omitted).time(includingFractionalSeconds: false).timeSeparator(.omitted)
        )
        try data.write(to: backups.appending(path: "entries \(stamp).json"), options: .atomic)
        let kept = try files.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in kept.dropFirst(Self.backupsKept) {
            try? files.removeItem(at: old)
        }
    }

    private func swap(_ new: URL, into destination: URL) throws {
        let files = FileManager.default
        if files.fileExists(atPath: destination.path) {
            _ = try files.replaceItemAt(destination, withItemAt: new)
        } else {
            try files.moveItem(at: new, to: destination)
        }
    }

    /// Quits the wallpaper agent and the aerials extension; launchd starts the
    /// agent again at once, and it reads the catalog afresh.
    private static func restartWallpaperAgent() {
        for name in ["WallpaperAgent", "WallpaperAerialsExtension"] {
            let process = Process()
            process.executableURL = URL(filePath: "/usr/bin/killall")
            process.arguments = [name]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
            process.waitUntilExit()
        }
    }
}
