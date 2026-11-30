//
//  LiveWallpaperCatalog.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation

/// Menubar's entry in the catalog of aerial wallpapers that macOS keeps at
/// `~/Library/Application Support/com.apple.wallpaper/aerials/manifest/entries.json`.
///
/// System Settings › Wallpaper lists every asset in that file, and the
/// lock screen and screen saver play the chosen one from its URL. Menubar adds
/// one category of its own holding one asset, and touches nothing else, so
/// taking it out again leaves Apple's catalog as it was. The format isn't
/// documented; the keys copy the shape of Apple's own entries.
///
/// macOS also ships a catalog inside its aerials extension, and reads the
/// downloaded file only when that's at least as new (its "version"). On
/// macOS 27.2 the downloaded file was a version 1 copy from macOS 26, so it
/// was passed over, Menubar's entry with it. Menubar therefore builds on
/// whichever of the two is newer (`newer(downloaded:builtIn:)`).
nonisolated enum LiveWallpaperCatalog {
    enum Failure: Error, Equatable {
        case notACatalog
    }

    /// Fixed, so adding again replaces the earlier entry instead of growing the list.
    static let categoryID = "6D3E2B0A-5C1F-4E7B-9A8D-3F2C1B0E4D51"
    static let subcategoryID = "6D3E2B0A-5C1F-4E7B-9A8D-3F2C1B0E4D52"
    static let assetID = "6D3E2B0A-5C1F-4E7B-9A8D-3F2C1B0E4D53"
    /// The asset's video URL key, named after the 4K files Apple serves.
    static let videoKey = "url-4K-SDR-240FPS"

    struct Asset: Equatable {
        /// The name shown under the wallpaper. Unknown localization keys show as themselves.
        var name: String
        var video: URL
        var thumbnail: URL
    }

    /// The catalog with Menubar's category and asset added, replacing any
    /// earlier ones of Menubar's.
    static func adding(_ asset: Asset, to data: Data) throws -> Data {
        var catalog = try parse(data)
        strip(&catalog)
        let thumbnail = asset.thumbnail.absoluteString
        var categories = catalog["categories"] as? [[String: Any]] ?? []
        let order = categories.compactMap { $0["preferredOrder"] as? Int }.max().map { $0 + 1 } ?? 0
        categories.append([
            "id": categoryID,
            "localizedNameKey": "Menubar",
            "localizedDescriptionKey": "Your own video, added by Menubar.",
            "preferredOrder": order,
            "previewImage": thumbnail,
            "representativeAssetID": assetID,
            "subcategories": [
                [
                    "id": subcategoryID,
                    "localizedNameKey": "Menubar",
                    "localizedDescriptionKey": "Your own video, added by Menubar.",
                    "preferredOrder": 0,
                    "previewImage": thumbnail,
                    "representativeAssetID": assetID,
                ],
            ],
        ])
        catalog["categories"] = categories
        var assets = catalog["assets"] as? [[String: Any]] ?? []
        assets.append([
            "id": assetID,
            "accessibilityLabel": asset.name,
            "localizedNameKey": asset.name,
            "shotID": "MENUBAR_LIVE",
            "categories": [categoryID],
            "subcategories": [subcategoryID],
            "includeInShuffle": false,
            "showInTopLevel": true,
            "preferredOrder": 0,
            "pointsOfInterest": [String: Any](),
            "previewImage": thumbnail,
            videoKey: asset.video.absoluteString,
        ])
        catalog["assets"] = assets
        return try serialize(catalog)
    }

    /// The catalog without Menubar's category and asset.
    static func removing(from data: Data) throws -> Data {
        var catalog = try parse(data)
        strip(&catalog)
        return try serialize(catalog)
    }

    /// The catalog macOS reads, so the one to build on: the downloaded one,
    /// unless the built-in one is newer. Something that isn't a catalog counts
    /// as missing; nil when neither is a catalog.
    static func newer(downloaded: Data?, builtIn: Data?) -> Data? {
        switch (version(of: downloaded), version(of: builtIn)) {
        case let (mine?, theirs?):
            theirs > mine ? builtIn : downloaded
        case (.some, nil):
            downloaded
        case (nil, .some):
            builtIn
        case (nil, nil):
            nil
        }
    }

    private static func version(of data: Data?) -> Int? {
        guard let data, let catalog = try? parse(data) else { return nil }
        return catalog["version"] as? Int ?? 0
    }

    /// Whether the catalog lists Menubar's asset.
    static func contains(_ data: Data) -> Bool {
        guard let catalog = try? parse(data), let assets = catalog["assets"] as? [[String: Any]] else { return false }
        return assets.contains { $0["id"] as? String == assetID }
    }

    private static func strip(_ catalog: inout [String: Any]) {
        if let categories = catalog["categories"] as? [[String: Any]] {
            catalog["categories"] = categories.filter { $0["id"] as? String != categoryID }
        }
        if let assets = catalog["assets"] as? [[String: Any]] {
            catalog["assets"] = assets.filter { $0["id"] as? String != assetID }
        }
    }

    private static func parse(_ data: Data) throws -> [String: Any] {
        guard let catalog = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              catalog["assets"] is [Any], catalog["categories"] is [Any]
        else {
            throw Failure.notACatalog
        }
        return catalog
    }

    /// Laid out as macOS writes the file: indented, keys sorted, slashes
    /// escaped. Taking Menubar's entry out gives back Apple's catalog; only
    /// numbered keys can come back in another order ("40" before "285").
    private static func serialize(_ catalog: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: catalog, options: [.prettyPrinted, .sortedKeys])
    }
}
