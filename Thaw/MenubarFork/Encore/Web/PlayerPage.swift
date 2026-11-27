//
//  PlayerPage.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import os
import WebKit

/// The request identity the page itself uses, read from its `ytcfg`.
struct PageContext: Equatable, Sendable {
    let contextJSON: String
    let apiKey: String?
    let visitorData: String?
    let sessionIndex: String?
    let delegatedSessionId: String?
    let loggedIn: Bool
    let clientVersion: String?
}

/// What the page's player is doing.
struct PageState: Equatable, Sendable {
    var videoId: String?
    var title: String?
    var artist: String?
    var album: String?
    var artwork: URL?
    var playlistId: String?
    var duration: Double = 0
    var position: Double = 0
    var playing = false
    var ad = false
    var volume: Double = 1
}

/// Owns the one hidden music.youtube.com page. It plays the audio (Premium
/// audio is copy-protected and only plays in YouTube's own web player), lends
/// its identity to the native API calls, and takes transport commands.
///
/// YouTube Music's page keeps growing while it sits paused (about 120 MB an
/// hour, past a gigabyte in a day), so after ten minutes without playing it's
/// unloaded. Playing anything loads it again; the sign-in stays in the data store.
/// So does changing the queue, or showing Up next: then the page loads the
/// song it had, paused, so the queue carries on from it.
@MainActor
final class PlayerPage: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    /// A current Safari identity: Google is happier signing in, and YouTube
    /// serves the normal desktop web player.
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Safari/605.1.15"
    static let home = URL(string: "https://music.youtube.com/")!
    /// How long the page may sit without playing before it's unloaded.
    static let sleepAfter: Duration = .seconds(10 * 60)

    private let logger = Logger(subsystem: "com.marcuslai.Menubar", category: "page")
    /// The page, or nil while it's unloaded.
    private var webView: WKWebView?
    private let hostWindow: NSWindow
    private var sleepTask: Task<Void, Never>?

    /// What to play once a page loaded after a sleep has finished loading,
    /// and whether to hold it paused as it starts.
    private var pendingPlay: Endpoint?
    private var holdsPlayback = false
    /// Where to start once that song plays, and a volume set while unloaded.
    private var pendingSeek: (videoId: String?, position: Double)?
    private var pendingVolume: Double?

    /// The document whose messages are trusted. A new one is accepted only
    /// after a navigation commits, so late messages from an old page are dropped.
    private var documentId: String?
    private var acceptingNewDocument = true
    private var hasDocument = false

    var onContext: ((PageContext) -> Void)?
    var onState: ((PageState) -> Void)?
    /// The page's own queue: what will really play next.
    var onQueue: (([QueueItem]) -> Void)?
    /// Called when the page is unloaded, as its queue goes with it.
    var onSleep: (() -> Void)?

    /// Queue commands waiting for a loading page, run in order once it can
    /// take them: once its queue arrives after a wake, or once it has loaded.
    private var pendingCommands: [String] = []
    private var commandsWaitForQueue = false
    private var wakeTimeout: Task<Void, Never>?

    /// True while the page is unloaded to save memory.
    var isAsleep: Bool { webView == nil }

    override init() {
        // The page lives in a 1×1 transparent, click-through window that stays
        // on screen, so hiding the widget never stops the music.
        hostWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
                              styleMask: .borderless, backing: .buffered, defer: false)
        hostWindow.isOpaque = false
        hostWindow.backgroundColor = .clear
        hostWindow.alphaValue = 0
        hostWindow.ignoresMouseEvents = true
        hostWindow.hasShadow = false
        hostWindow.isReleasedWhenClosed = false
        hostWindow.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        hostWindow.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        hostWindow.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        super.init()
        hostWindow.orderFrontRegardless()
    }

    /// The page's web view, made when there's none.
    private func loadedWebView() -> WKWebView {
        if let webView { return webView }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsAirPlayForMediaPlayback = true
        config.preferences.isElementFullscreenEnabled = false

        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(source: EncoreScripts.playerBridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.add(self, name: "encore")
        config.userContentController = controller

        // A desktop-sized page, so YouTube serves its normal layout and player.
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1280, height: 800), configuration: config)
        webView.customUserAgent = Self.userAgent
        webView.navigationDelegate = self
        hostWindow.contentView?.addSubview(webView)
        self.webView = webView
        return webView
    }

    /// Loads (or reloads) the YouTube Music home page.
    func loadHome() {
        acceptingNewDocument = true
        loadedWebView().load(URLRequest(url: Self.home))
    }

    /// Tears the page down: stops the audio and removes its hidden window.
    /// Used when the widget is taken off the desktop.
    func close() {
        onContext = nil
        onState = nil
        onQueue = nil
        onSleep = nil
        unload()
        hostWindow.orderOut(nil)
        hostWindow.contentView = nil
        hostWindow.close()
    }

    /// Drops the web view, which ends its web process and frees its memory.
    private func unload() {
        sleepTask?.cancel()
        sleepTask = nil
        wakeTimeout?.cancel()
        pendingCommands = []
        commandsWaitForQueue = false
        pendingPlay = nil
        holdsPlayback = false
        guard let webView else { return }
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "encore")
        webView.navigationDelegate = nil
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
        webView.removeFromSuperview()
        self.webView = nil
        documentId = nil
        hasDocument = false
        acceptingNewDocument = true
        onSleep?()
    }

    /// Counts down to unloading while nothing plays; playing stops the count.
    private func noteIdle(_ idle: Bool) {
        guard idle else {
            sleepTask?.cancel()
            sleepTask = nil
            return
        }
        guard sleepTask == nil, !isAsleep else { return }
        sleepTask = Task { [weak self] in
            try? await Task.sleep(for: Self.sleepAfter)
            guard !Task.isCancelled, let self else { return }
            logger.notice("Nothing played for ten minutes; unloading the page")
            unload()
        }
    }

    // MARK: - Commands

    /// Plays an item the way clicking it on the website would, from
    /// `position` seconds in when given. An unloaded page is loaded first;
    /// while it loads, the latest request is the one it plays. With holding,
    /// the song is loaded paused instead.
    func play(_ endpoint: Endpoint, from position: Double? = nil, holding: Bool = false) async {
        if let position { pendingSeek = (endpoint.videoId, position) }
        if isAsleep || (pendingPlay != nil && webView?.isLoading == true) {
            playAfterLoad(endpoint, holding: holding)
            return
        }
        pendingPlay = nil
        let route = await call("return window.__encore ? window.__encore.play(endpoint, hold) : 'missing';",
                               ["endpoint": endpoint.raw, "hold": holding]) as? String
        guard route == "fallback" || route == "missing" || route == nil else { return }

        // The router wasn't there: open the watch page in the same tab.
        guard var components = URLComponents(string: "https://music.youtube.com/watch") else { return }
        var items: [URLQueryItem] = []
        if let videoId = endpoint.videoId { items.append(URLQueryItem(name: "v", value: videoId)) }
        if let list = endpoint.playlistId { items.append(URLQueryItem(name: "list", value: list)) }
        guard !items.isEmpty else { return }
        components.queryItems = items
        guard let url = components.url, let webView else { return }
        logger.notice("Router unavailable (\(route ?? "nil", privacy: .public)); opening the watch page")
        acceptingNewDocument = true
        if hasDocument {
            // Replacing the location keeps one document alive; repeated load() calls grow WebKit's memory.
            _ = await call("window.location.replace(url); return true;", ["url": url.absoluteString])
        } else {
            webView.load(URLRequest(url: url))
        }
    }

    /// Remembers what to play once the page has loaded, loading it if it's unloaded.
    private func playAfterLoad(_ endpoint: Endpoint, holding: Bool) {
        pendingPlay = endpoint
        holdsPlayback = holding
        if isAsleep { loadHome() }
    }

    /// Loads an unloaded page again without playing: song, paused, to start
    /// from position once it plays. Its queue can then be shown and changed.
    func wake(to song: Endpoint, at position: Double) {
        guard isAsleep else { return }
        pendingSeek = (song.videoId, position)
        commandsWaitForQueue = true
        playAfterLoad(song, holding: true)
        startWakeTimeout()
    }

    /// Runs a queue command (Play next, Add to queue, Remove from queue) the
    /// way a click in the website's menu would. An unloaded page wakes first,
    /// to song when there is one; with none, the command meets an empty queue,
    /// where YouTube plays the item.
    func runQueueCommand(_ command: String, wakingTo song: Endpoint?, at position: Double) {
        guard isAsleep || !pendingCommands.isEmpty else {
            Task { await run(command) }
            return
        }
        pendingCommands.append(command)
        guard isAsleep else { return }
        if let song {
            wake(to: song, at: position)
        } else {
            loadHome()
            startWakeTimeout()
        }
    }

    /// Moves the queue entry at index from to index to, as dragging it in the
    /// website's queue would. False if the page couldn't.
    func moveQueueItem(videoId: String, from: Int, to: Int) async -> Bool {
        await call("return window.__encore ? window.__encore.move(from, to, videoId) : false;",
                   ["from": from, "to": to, "videoId": videoId]) as? Bool ?? false
    }

    /// Runs one queue command, trying again for a few seconds while the page's
    /// app is still starting.
    @discardableResult
    private func run(_ command: String) async -> Bool {
        for _ in 0 ..< 10 {
            let result = await call("return window.__encore ? window.__encore.run(command) : 'missing';", ["command": command]) as? String
            if result == "ran" { return true }
            guard result == "missing" else {
                logger.error("The page couldn't run a queue command: \(result ?? "nil", privacy: .public)")
                return false
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
        logger.error("The page never got ready for a queue command")
        return false
    }

    private func runPendingCommands() {
        wakeTimeout?.cancel()
        commandsWaitForQueue = false
        let commands = pendingCommands
        pendingCommands = []
        guard !commands.isEmpty else { return }
        Task {
            for command in commands {
                await run(command)
            }
        }
    }

    /// Gives up on queue commands if the woken page never sends its queue,
    /// rather than run them later on some other queue.
    private func startWakeTimeout() {
        wakeTimeout?.cancel()
        wakeTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled, let self else { return }
            if !pendingCommands.isEmpty {
                logger.error("The page didn't load its queue; dropping \(self.pendingCommands.count) queue changes")
            }
            pendingCommands = []
            commandsWaitForQueue = false
        }
    }

    func resume() { Task { _ = await call("return window.__encore?.resume();") } }
    func pause() { Task { _ = await call("return window.__encore?.pause();") } }
    func next() { Task { _ = await call("return window.__encore?.next();") } }
    func previous() { Task { _ = await call("return window.__encore?.previous();") } }
    func seek(to seconds: Double) {
        // A song loaded but not started yet, as after a wake, would start if
        // sought; it starts from there once it plays instead.
        if let pending = pendingSeek {
            pendingSeek = (pending.videoId, seconds)
            return
        }
        Task { _ = await call("return window.__encore?.seek(t);", ["t": seconds]) }
    }

    func setVolume(_ fraction: Double) {
        guard !isAsleep else { pendingVolume = fraction; return }
        pendingVolume = nil
        Task { _ = await call("return window.__encore?.setVolume(v);", ["v": fraction]) }
    }

    @discardableResult
    private func call(_ body: String, _ arguments: [String: Any] = [:]) async -> Any? {
        guard let webView else { return nil }
        do {
            return try await webView.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: .page)
        } catch {
            logger.error("Page call failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    // MARK: - Messages from the page

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.webView === webView,
              message.frameInfo.isMainFrame,
              message.frameInfo.securityOrigin.host == "music.youtube.com",
              let body = message.body as? [String: Any],
              let type = body["type"] as? String,
              let doc = body["docId"] as? String
        else { return }

        if doc != documentId {
            guard acceptingNewDocument else { return }
            documentId = doc
            acceptingNewDocument = false
        }

        switch type {
        case "context":
            guard let json = body["context"] as? String else { return }
            onContext?(PageContext(
                contextJSON: json,
                apiKey: body["apiKey"] as? String,
                visitorData: body["visitorData"] as? String,
                sessionIndex: body["sessionIndex"] as? String,
                delegatedSessionId: body["delegatedSessionId"] as? String,
                loggedIn: body["loggedIn"] as? Bool ?? false,
                clientVersion: body["clientVersion"] as? String
            ))
        case "state":
            var state = PageState()
            state.videoId = body["videoId"] as? String
            state.title = body["title"] as? String
            state.artist = body["artist"] as? String
            state.album = body["album"] as? String
            state.artwork = (body["artwork"] as? String).flatMap(URL.init(string:))
            state.playlistId = body["playlistId"] as? String
            state.duration = (body["duration"] as? NSNumber)?.doubleValue ?? 0
            state.position = (body["position"] as? NSNumber)?.doubleValue ?? 0
            state.playing = body["playing"] as? Bool ?? false
            state.ad = body["ad"] as? Bool ?? false
            state.volume = (body["volume"] as? NSNumber)?.doubleValue ?? 1
            // Until the song asked for after a sleep plays, it shows where it will start.
            if !state.playing, let seek = pendingSeek, seek.videoId == state.videoId { state.position = seek.position }
            onState?(state)
            noteIdle(!state.playing)
            if state.playing, !state.ad {
                // The song asked for after a sleep has started: put it back where it was.
                let seek = pendingSeek
                pendingSeek = nil
                if let seek, seek.videoId == state.videoId { self.seek(to: seek.position) }
                if let volume = pendingVolume { setVolume(volume) }
            }
        case "queue":
            guard let text = body["items"] as? String else { return }
            let data = Data(text.utf8)
            Task {
                let items = await Task.detached { () -> [QueueItem] in
                    guard let json = try? EncoreJSON(data: data) else { return [] }
                    return WatchParser.queue(json)
                }.value
                onQueue?(items)
                // The woken song's queue is here: the changes asked for meanwhile can go in.
                if commandsWaitForQueue, !items.isEmpty { runPendingCommands() }
            }
        default:
            break
        }
    }

    // MARK: - Navigation

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation?) {
        hasDocument = true
        acceptingNewDocument = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
        logger.notice("Page loaded: \(webView.url?.host() ?? "?", privacy: .public)")
        noteIdle(true)
        if let endpoint = pendingPlay {
            pendingPlay = nil
            let holding = holdsPlayback
            holdsPlayback = false
            Task { await play(endpoint, holding: holding) }
        } else if !commandsWaitForQueue {
            runPendingCommands()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: Error) {
        logger.error("Page failed: \(error.localizedDescription, privacy: .public)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: Error) {
        logger.error("Page failed to start: \(error.localizedDescription, privacy: .public)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        logger.error("Page process ended; reloading")
        hasDocument = false
        loadHome()
    }
}
