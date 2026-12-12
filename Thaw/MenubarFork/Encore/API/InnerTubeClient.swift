//
//  InnerTubeClient.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation
import Observation
import os
import WebKit

enum InnerTubeError: LocalizedError {
    case noContext
    case http(Int)
    case signedOut
    case refused

    var errorDescription: String? {
        switch self {
        case .noContext: "YouTube Music didn't load. Check your connection."
        case let .http(code): "YouTube Music answered with error \(code)."
        case .signedOut: "Your YouTube session ended. Sign in again from the menu bar."
        case .refused: "YouTube Music didn't make that change."
        }
    }
}

/// Whether someone is signed in: a sign-in cookie in the shared WebKit cookie
/// store, and YouTube still accepting it on the last page it served.
@MainActor
@Observable
final class Session {
    /// `expired`: the sign-in cookie is still here, but YouTube served the last
    /// page signed out, as when a sign-in copied from a browser has gone stale.
    enum State { case unknown, signedOut, signedIn, expired }
    private(set) var state: State = .unknown
    /// Whether YouTube served the last page signed in; nil until a page loads
    /// after the latest sign-in.
    private var pageSignedIn: Bool?

    private var store: WKHTTPCookieStore { WKWebsiteDataStore.default().httpCookieStore }

    func cookies() async -> [HTTPCookie] { await store.allCookies() }

    func sapisid() async -> String? { InnerTubeAuth.sapisid(in: await cookies()) }

    func refresh() async {
        guard await sapisid() != nil else {
            state = .signedOut
            return
        }
        state = pageSignedIn == false ? .expired : .signedIn
    }

    /// Takes YouTube's own word from the page that just loaded.
    func pageLoaded(signedIn: Bool) async {
        pageSignedIn = signedIn
        await refresh()
    }

    /// Forgets the last page's word after a new sign-in, until the next page loads.
    func didSignIn() {
        pageSignedIn = nil
    }

    /// Removes Google and YouTube website data from Encore's own store only.
    func signOut() async {
        let dataStore = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let records = await dataStore.dataRecords(ofTypes: types)
        let ours = records.filter { record in
            ["youtube.com", "google.com", "googleusercontent.com", "ytimg.com"].contains { record.displayName.hasSuffix($0) }
        }
        await dataStore.removeData(ofTypes: types, for: ours)
        pageSignedIn = nil
        state = .signedOut
    }
}

/// Calls YouTube Music's web API with the hidden page's own request context,
/// so the answers match what the website shows in your browser.
@MainActor
final class InnerTubeClient {
    private let logger = Logger(subsystem: "com.marcuslai.Menubar", category: "api")
    private let session: Session
    private let urlSession: URLSession
    private(set) var context: PageContext?
    private var waiters: [CheckedContinuation<PageContext, Error>] = []
    private var cache: [String: (expires: Date, json: EncoreJSON)] = [:]
    /// Drops answers as they expire, so a whole parsed page doesn't stay in
    /// memory for hours because nothing else was asked for.
    private var pruneTask: Task<Void, Never>?

    init(session: Session) {
        self.session = session
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.timeoutIntervalForRequest = 20
        urlSession = URLSession(configuration: config)
    }

    func update(context: PageContext) {
        let changedIdentity = context.sessionIndex != self.context?.sessionIndex
            || context.delegatedSessionId != self.context?.delegatedSessionId
            || context.loggedIn != self.context?.loggedIn
        self.context = context
        if changedIdentity { cache.removeAll() }
        logger.notice("Context from page: \(context.clientVersion ?? "?", privacy: .public), signed in: \(context.loggedIn)")
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.resume(returning: context) }
    }

    func clearCache() {
        cache.removeAll()
        pruneTask?.cancel()
        pruneTask = nil
    }

    /// Cancels its requests and lets its URL session go, which a session never does on its own.
    func invalidate() {
        clearCache()
        urlSession.invalidateAndCancel()
    }

    private func waitForContext() async throws -> PageContext {
        if let context { return context }
        return try await withCheckedThrowingContinuation { continuation in
            waiters.append(continuation)
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(25))
                guard let self, self.context == nil, !self.waiters.isEmpty else { return }
                let pending = self.waiters
                self.waiters.removeAll()
                pending.forEach { $0.resume(throwing: InnerTubeError.noContext) }
            }
        }
    }

    // MARK: - Requests

    func post(_ endpoint: String, _ body: [String: Any], ttl: TimeInterval? = nil) async throws -> EncoreJSON {
        let context = try await waitForContext()
        guard var payload = (try? JSONSerialization.jsonObject(with: Data(context.contextJSON.utf8))) as? [String: Any] else {
            throw InnerTubeError.noContext
        }
        payload = ["context": payload].merging(body) { $1 }
        let bodyData = try JSONSerialization.data(withJSONObject: payload)

        let cacheKey = ttl == nil ? nil : endpoint + ":" + (String(data: try JSONSerialization.data(withJSONObject: body, options: .sortedKeys), encoding: .utf8) ?? "")
        if let cacheKey, let hit = cache[cacheKey], hit.expires > Date() { return hit.json }

        var url = "https://music.youtube.com/youtubei/v1/\(endpoint)?prettyPrint=false"
        if let key = context.apiKey { url += "&key=\(key)" }
        guard let requestURL = URL(string: url) else { throw URLError(.badURL) }
        var request = URLRequest(url: requestURL)
        request.httpMethod = "POST"
        request.httpBody = bodyData
        let origin = InnerTubeAuth.origin
        var headers = [
            "Content-Type": "application/json",
            "User-Agent": PlayerPage.userAgent,
            "Origin": origin,
            "X-Origin": origin,
            "Referer": origin + "/",
            "X-YouTube-Client-Name": "67",
            "X-Goog-AuthUser": context.sessionIndex ?? "0",
        ]
        if let version = context.clientVersion { headers["X-YouTube-Client-Version"] = version }
        if let visitor = context.visitorData { headers["X-Goog-Visitor-Id"] = visitor }
        if let page = context.delegatedSessionId { headers["X-Goog-PageId"] = page }

        let cookies = await session.cookies()
        let cookieHeader = InnerTubeAuth.cookieHeader(cookies)
        if !cookieHeader.isEmpty { headers["Cookie"] = cookieHeader }
        if let sapisid = InnerTubeAuth.sapisid(in: cookies) {
            headers["Authorization"] = "SAPISIDHASH " + InnerTubeAuth.sapisidHash(sapisid: sapisid)
        }
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }

        let (data, response) = try await urlSession.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 {
            logger.error("\(endpoint, privacy: .public) refused: \(status)")
            throw InnerTubeError.signedOut
        }
        guard (200 ..< 300).contains(status) else {
            logger.error("\(endpoint, privacy: .public) failed: \(status)")
            throw InnerTubeError.http(status)
        }
        let json = try await Task.detached(priority: .userInitiated) { try EncoreJSON(data: data) }.value
        if let cacheKey, let ttl {
            // Keep only answers still fresh, and at most the latest 40 of them.
            let now = Date()
            cache = cache.filter { $0.value.expires > now }
            if cache.count >= 40, let oldest = cache.min(by: { $0.value.expires < $1.value.expires })?.key { cache[oldest] = nil }
            cache[cacheKey] = (now.addingTimeInterval(ttl), json)
            schedulePrune()
        }
        return json
    }

    /// Wakes when the first answer expires, drops what has, and waits for the
    /// next. Set again on every new answer, which may expire sooner.
    private func schedulePrune() {
        pruneTask?.cancel()
        pruneTask = nil
        guard let next = cache.values.map(\.expires).min() else { return }
        pruneTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self else { return }
            pruneTask = nil
            let now = Date()
            cache = cache.filter { $0.value.expires > now }
            schedulePrune()
        }
    }

    // MARK: - Endpoints

    func browse(_ endpoint: Endpoint, fresh: Bool = false) async throws -> BrowsePage {
        var body: [String: Any] = ["browseId": endpoint.browseId ?? ""]
        if let params = endpoint.params { body["params"] = params }
        let json = try await post("browse", body, ttl: fresh ? nil : 300)
        let page = await Task.detached { BrowseParser.page(json) }.value
        logSkipped(page.skipped, in: endpoint.browseId ?? "browse")
        return page
    }

    func browse(continuation token: String) async throws -> BrowsePage {
        let json = try await post("browse", ["continuation": token])
        return await Task.detached { BrowseParser.page(json) }.value
    }

    func search(_ query: String, params: String? = nil) async throws -> SearchPage {
        var body: [String: Any] = ["query": query]
        if let params { body["params"] = params }
        let json = try await post("search", body, ttl: 120)
        let page = await Task.detached { SearchParser.page(json) }.value
        logSkipped(page.skipped, in: "search")
        return page
    }

    func search(continuation token: String) async throws -> SearchPage {
        let json = try await post("search", ["continuation": token])
        return await Task.detached { SearchParser.page(json) }.value
    }

    func suggestions(_ input: String) async throws -> [Suggestion] {
        let json = try await post("music/get_search_suggestions", ["input": input], ttl: 120)
        return await Task.detached { SearchParser.suggestions(json) }.value
    }

    /// Up next for what's playing, plus the Lyrics and Related tab ids.
    func next(videoId: String, playlistId: String?) async throws -> WatchNext {
        var body: [String: Any] = [
            "videoId": videoId,
            "isAudioOnly": true,
            "enablePersistentPlaylistPanel": true,
            "tunerSettingValue": "AUTOMIX_SETTING_NORMAL",
        ]
        if let playlistId { body["playlistId"] = playlistId }
        let json = try await post("next", body)
        return await Task.detached { WatchParser.next(json) }.value
    }

    func next(continuation token: String) async throws -> WatchNext {
        let json = try await post("next", [
            "continuation": token,
            "isAudioOnly": true,
            "enablePersistentPlaylistPanel": true,
        ])
        return await Task.detached { WatchParser.next(json) }.value
    }

    func lyrics(browseId: String) async throws -> Lyrics? {
        let json = try await post("browse", ["browseId": browseId], ttl: 3600)
        return await Task.detached { WatchParser.lyrics(json) }.value
    }

    // MARK: - Changes to the account

    /// Carries out a command from an item's menu that changes the account: a
    /// like, the library, a playlist, a subscription, a recommendation. Pages
    /// fetched before it are dropped from the cache, so they show the change.
    func perform(_ command: String) async throws {
        guard let json = try? EncoreJSON(data: Data(command.utf8)), let request = Self.request(for: json) else {
            throw InnerTubeError.refused
        }
        let answer = try await post(request.path, request.body)
        cache.removeAll()
        // Playlist edits answer with a status; the others answer with nothing to check.
        if let status = answer["status"].string, status != "STATUS_SUCCEEDED" {
            logger.error("\(request.path, privacy: .public) answered \(status, privacy: .public)")
            throw InnerTubeError.refused
        }
    }

    /// The API call behind an account command, as YouTube's own client makes it.
    nonisolated static func request(for command: EncoreJSON) -> (path: String, body: [String: Any])? {
        let like = command["likeEndpoint"]
        if like.exists, let target = like["target"].value {
            switch like["status"].string {
            case "LIKE": return ("like/like", ["target": target])
            case "DISLIKE": return ("like/dislike", ["target": target])
            case "INDIFFERENT": return ("like/removelike", ["target": target])
            default: return nil
            }
        }
        if let token = command.at("feedbackEndpoint.feedbackToken").string {
            return ("feedback", ["feedbackTokens": [token], "isFeedbackTokenUnencrypted": false, "shouldMerge": false])
        }
        let edit = command["playlistEditEndpoint"]
        if let playlistId = edit["playlistId"].string, let actions = edit["actions"].value {
            return ("browse/edit_playlist", ["playlistId": playlistId, "actions": actions])
        }
        for (key, path) in [("subscribeEndpoint", "subscription/subscribe"), ("unsubscribeEndpoint", "subscription/unsubscribe")] {
            guard let channels = command[key]["channelIds"].value else { continue }
            var body: [String: Any] = ["channelIds": channels]
            if let params = command[key]["params"].string { body["params"] = params }
            return (path, body)
        }
        return nil
    }

    /// Your playlists, each saying whether it has the songs (or the album or
    /// playlist) already, for Save to playlist.
    func playlistChoices(videoIds: [String], playlistId: String?) async throws -> [PlaylistChoice] {
        var body: [String: Any] = [:]
        if !videoIds.isEmpty {
            body["videoIds"] = videoIds
        } else if let playlistId {
            body["playlistId"] = playlistId
        }
        let json = try await post("playlist/get_add_to_playlist", body)
        return await Task.detached { ItemParser.playlistChoices(json) }.value
    }

    private func logSkipped(_ names: [String], in place: String) {
        guard !names.isEmpty else { return }
        logger.notice("Skipped unknown sections in \(place, privacy: .public): \(names.joined(separator: ", "), privacy: .public)")
    }
}
