//
//  MenubarRelease.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation

/// Menubar's own version, such as 0.2.0, kept apart from Thaw's version
/// (CFBundleShortVersionString), which Thaw's own upgrade steps read.
nonisolated struct MenubarVersion: Comparable, CustomStringConvertible, Sendable {
    let numbers: [Int]
    /// What follows a "-", such as "beta.1". A pre-release comes before its release.
    let prerelease: String?

    /// Reads "0.2.0", "v0.2.0" or "0.2.0-beta.1". Nil for anything else.
    init?(_ text: String) {
        var text = text.trimmingCharacters(in: .whitespaces)
        if text.first == "v" || text.first == "V" {
            text.removeFirst()
        }
        let parts = text.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let numbers = parts[0].split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard (1 ... 4).contains(numbers.count), numbers.allSatisfy({ ($0 ?? -1) >= 0 }) else {
            return nil
        }
        self.numbers = numbers.compactMap(\.self)
        if parts.count > 1 {
            guard !parts[1].isEmpty else { return nil }
            prerelease = String(parts[1])
        } else {
            prerelease = nil
        }
    }

    var description: String {
        numbers.map(String.init).joined(separator: ".") + (prerelease.map { "-\($0)" } ?? "")
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        for index in 0 ..< max(lhs.numbers.count, rhs.numbers.count) {
            let left = index < lhs.numbers.count ? lhs.numbers[index] : 0
            let right = index < rhs.numbers.count ? rhs.numbers[index] : 0
            if left != right {
                return left < right
            }
        }
        switch (lhs.prerelease, rhs.prerelease) {
        case let (left?, right?):
            return left.compare(right, options: .numeric) == .orderedAscending
        case (.some, nil):
            return true
        default:
            return false
        }
    }

    /// 0.2 and 0.2.0 are the same version.
    static func == (lhs: Self, rhs: Self) -> Bool {
        !(lhs < rhs) && !(rhs < lhs)
    }
}

/// A release on GitHub, as its releases API describes it.
nonisolated struct MenubarRelease: Codable, Equatable, Sendable {
    struct Asset: Codable, Equatable, Sendable {
        let name: String
        /// The API address, which downloads the file with a token, so it also works for a private repository.
        let url: URL
        /// "sha256:…", once GitHub has worked it out.
        let digest: String?
    }

    let tagName: String
    let body: String?
    let publishedAt: Date?
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case body
        case publishedAt = "published_at"
        case assets
    }

    var version: MenubarVersion? {
        MenubarVersion(tagName)
    }

    /// The release notes with their inline Markdown styled, or nil when there are none.
    var notes: AttributedString? {
        guard let body = body?.trimmingCharacters(in: .whitespacesAndNewlines), !body.isEmpty else { return nil }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: body, options: options)) ?? AttributedString(body)
    }

    /// The zipped app: Menubar-<version>.zip, or else the only zip there is.
    var appArchive: Asset? {
        let zips = assets.filter { $0.name.lowercased().hasSuffix(".zip") }
        if let version, let named = zips.first(where: { $0.name == "Menubar-\(version).zip" }) {
            return named
        }
        return zips.count == 1 ? zips[0] : nil
    }

    static func decode(_ data: Data) throws -> MenubarRelease {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(MenubarRelease.self, from: data)
    }
}

/// What the updater is doing. The app writes it to a file, so Settings, in a
/// process of its own, can show it.
nonisolated struct MenubarUpdateState: Codable, Equatable, Sendable {
    enum Phase: String, Codable, Sendable {
        case idle
        case checking
        case upToDate
        case available
        case downloading
        case installing
        case failed
    }

    var phase: Phase = .idle
    /// The newest release, when it is newer than this copy.
    var release: MenubarRelease?
    var lastCheck: Date?
    /// Why the last check or install didn't work.
    var failure: String?

    /// Whether a check or an install is under way.
    var isBusy: Bool {
        [.checking, .downloading, .installing].contains(phase)
    }

    /// The state after a check found latest, for a copy at current.
    static func checked(latest: MenubarRelease, current: MenubarVersion, at date: Date) -> MenubarUpdateState {
        guard let version = latest.version, version > current else {
            return MenubarUpdateState(phase: .upToDate, release: nil, lastCheck: date, failure: nil)
        }
        return MenubarUpdateState(phase: .available, release: latest, lastCheck: date, failure: nil)
    }

    /// The state read back at launch: nothing is under way any more, and a
    /// release this copy already has isn't offered again.
    func resumed(current: MenubarVersion) -> MenubarUpdateState {
        var state = self
        if let version = release?.version, version <= current {
            state.release = nil
        }
        switch phase {
        case .checking, .downloading, .installing, .available:
            state.phase = state.release == nil ? (lastCheck == nil ? .idle : .upToDate) : .available
        case .idle, .upToDate, .failed:
            break
        }
        if state.phase != .failed {
            state.failure = nil
        }
        return state
    }
}

/// How Settings and the app talk about updates: a state file the app
/// writes, a notification when it changes, and a notification for commands.
nonisolated enum MenubarUpdateChannel {
    enum Command: String {
        case check
        case install
    }

    /// Info.plist keys, filled in from Extras/Menubar.xcconfig and Extras/Version.xcconfig.
    static let versionKey = "MenubarVersion"
    static let repositoryKey = "MenubarUpdateRepository"
    static let buildKindKey = "MenubarBuildKind"

    static var currentVersion: MenubarVersion? {
        (Bundle.main.object(forInfoDictionaryKey: versionKey) as? String).flatMap(MenubarVersion.init)
    }

    /// "owner/name" of the GitHub repository releases come from.
    static var repository: String? {
        repository(from: Bundle.main.object(forInfoDictionaryKey: repositoryKey) as? String)
    }

    static func repository(from value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespaces) else { return nil }
        let parts = value.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty && !$0.contains(" ") }) else { return nil }
        return value
    }

    /// Whether this copy was published as a release, rather than built here.
    static var isReleaseBuild: Bool {
        Bundle.main.object(forInfoDictionaryKey: buildKindKey) as? String == "release"
    }

    static var isConfigured: Bool {
        currentVersion != nil && repository != nil
    }

    static var stateURL: URL {
        URL.applicationSupportDirectory
            .appending(path: Bundle.main.bundleIdentifier ?? "Menubar")
            .appending(path: "Updates/state.json")
    }

    static func notificationName(_ suffix: String) -> Notification.Name {
        Notification.Name("\(Bundle.main.bundleIdentifier ?? "Menubar").menubar.updates.\(suffix)")
    }

    static var stateChanged: Notification.Name {
        notificationName("state")
    }

    static var command: Notification.Name {
        notificationName("command")
    }

    static func readState() -> MenubarUpdateState? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(MenubarUpdateState.self, from: data)
    }

    static func write(_ state: MenubarUpdateState) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(state) else { return }
        try? FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: stateURL, options: .atomic)
        DistributedNotificationCenter.default().postNotificationName(stateChanged, object: nil, userInfo: nil, deliverImmediately: true)
    }

    static func send(_ command: Command) {
        DistributedNotificationCenter.default().postNotificationName(
            self.command, object: nil, userInfo: ["command": command.rawValue], deliverImmediately: true
        )
    }
}
