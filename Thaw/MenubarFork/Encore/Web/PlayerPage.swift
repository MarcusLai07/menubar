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

/// Owns the one hidden music.youtube.com page for the life of the app. It
/// plays the audio (Premium audio is copy-protected and only plays in
/// YouTube's own web player), lends its identity to the native API calls,
/// and takes transport commands.
@MainActor
final class PlayerPage: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    /// A current Safari identity: Google is happier signing in, and YouTube
    /// serves the normal desktop web player.
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Safari/605.1.15"
    static let home = URL(string: "https://music.youtube.com/")!

    private let logger = Logger(subsystem: "com.marcuslai.Menubar", category: "page")
    let webView: WKWebView
    private let hostWindow: NSWindow

    /// The document whose messages are trusted. A new one is accepted only
    /// after a navigation commits, so late messages from an old page are dropped.
    private var documentId: String?
    private var acceptingNewDocument = true
    private var hasDocument = false

    var onContext: ((PageContext) -> Void)?
    var onState: ((PageState) -> Void)?
    /// The page's own queue: what will really play next.
    var onQueue: (([QueueItem]) -> Void)?

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsAirPlayForMediaPlayback = true
        config.preferences.isElementFullscreenEnabled = false

        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(source: EncoreScripts.playerBridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController = controller

        // A desktop-sized page, so YouTube serves its normal layout and player.
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1280, height: 800), configuration: config)
        webView.customUserAgent = Self.userAgent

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
        hostWindow.contentView?.addSubview(webView)

        super.init()
        controller.add(self, name: "encore")
        webView.navigationDelegate = self
        hostWindow.orderFrontRegardless()
    }

    /// Loads (or reloads) the YouTube Music home page.
    func loadHome() {
        acceptingNewDocument = true
        webView.load(URLRequest(url: Self.home))
    }

    /// Tears the page down: stops the audio and removes its hidden window.
    /// Used when the widget is taken off the desktop.
    func close() {
        onContext = nil
        onState = nil
        onQueue = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "encore")
        webView.navigationDelegate = nil
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
        hostWindow.orderOut(nil)
        hostWindow.contentView = nil
        hostWindow.close()
    }

    // MARK: - Commands

    /// Plays an item the way clicking it on the website would.
    func play(_ endpoint: Endpoint) async {
        let route = await call("return window.__encore ? window.__encore.play(endpoint) : 'missing';",
                               ["endpoint": endpoint.raw]) as? String
        guard route == "fallback" || route == "missing" || route == nil else { return }

        // The router wasn't there: open the watch page in the same tab.
        guard var components = URLComponents(string: "https://music.youtube.com/watch") else { return }
        var items: [URLQueryItem] = []
        if let videoId = endpoint.videoId { items.append(URLQueryItem(name: "v", value: videoId)) }
        if let list = endpoint.playlistId { items.append(URLQueryItem(name: "list", value: list)) }
        guard !items.isEmpty else { return }
        components.queryItems = items
        guard let url = components.url else { return }
        logger.notice("Router unavailable (\(route ?? "nil", privacy: .public)); opening the watch page")
        acceptingNewDocument = true
        if hasDocument {
            // Replacing the location keeps one document alive; repeated load() calls grow WebKit's memory.
            _ = await call("window.location.replace(url); return true;", ["url": url.absoluteString])
        } else {
            webView.load(URLRequest(url: url))
        }
    }

    func resume() { Task { _ = await call("return window.__encore?.resume();") } }
    func pause() { Task { _ = await call("return window.__encore?.pause();") } }
    func next() { Task { _ = await call("return window.__encore?.next();") } }
    func previous() { Task { _ = await call("return window.__encore?.previous();") } }
    func seek(to seconds: Double) { Task { _ = await call("return window.__encore?.seek(t);", ["t": seconds]) } }
    func setVolume(_ fraction: Double) { Task { _ = await call("return window.__encore?.setVolume(v);", ["v": fraction]) } }
    func refreshContext() { Task { _ = await call("return window.__encore?.refreshContext();") } }

    @discardableResult
    private func call(_ body: String, _ arguments: [String: Any] = [:]) async -> Any? {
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
            onState?(state)
        case "queue":
            guard let text = body["items"] as? String else { return }
            let data = Data(text.utf8)
            Task {
                let items = await Task.detached { () -> [QueueItem] in
                    guard let json = try? EncoreJSON(data: data) else { return [] }
                    return WatchParser.queue(json)
                }.value
                onQueue?(items)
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
