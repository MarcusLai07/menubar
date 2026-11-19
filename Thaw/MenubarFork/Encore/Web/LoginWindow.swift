//
//  LoginWindow.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import os
import WebKit

/// A visible Google sign-in window. It shares the hidden player page's
/// cookie store, so once you sign in here the player and the API calls are
/// signed in too. You type your own password; Encore never sees it.
@MainActor
final class LoginWindow: NSObject, WKNavigationDelegate, WKHTTPCookieStoreObserver, NSWindowDelegate {
    private let logger = Logger(subsystem: "com.marcuslai.Menubar", category: "login")
    private let window: NSWindow
    private let webView: WKWebView
    private let baseline: String?
    private var finished = false
    private var onFinish: ((Bool) -> Void)?

    /// Google's sign-in, continuing to YouTube Music.
    static var signInURL: URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let next = "https://music.youtube.com/"
        let target = "https://www.youtube.com/signin?action_handle_signin=true&app=desktop&hl=en&next="
            + (next.addingPercentEncoding(withAllowedCharacters: allowed) ?? next)
        let encoded = target.addingPercentEncoding(withAllowedCharacters: allowed) ?? target
        // swiftlint:disable:next force_unwrapping
        return URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&uilel=3&passive=true&hl=en&continue=\(encoded)")!
    }

    /// - Parameters:
    ///   - baseline: the SAPISID value before sign-in, so a stale session doesn't count as success.
    ///   - onFinish: called once with `true` when signed in, `false` if the window is closed first.
    init(baseline: String?, onFinish: @escaping (Bool) -> Void) {
        self.baseline = baseline
        self.onFinish = onFinish

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(source: EncoreScripts.loginGuard, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        config.userContentController = controller

        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 480, height: 680), configuration: config)
        webView.customUserAgent = PlayerPage.userAgent

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 680),
                          styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Sign in to YouTube Music"
        window.contentView = webView
        window.isReleasedWhenClosed = false
        window.center()
        super.init()

        webView.navigationDelegate = self
        window.delegate = self
        config.websiteDataStore.httpCookieStore.add(self)
    }

    func show() {
        webView.load(URLRequest(url: Self.signInURL))
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Detecting success

    nonisolated func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        Task { @MainActor in await self.checkSignedIn() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
        Task { await checkSignedIn() }
    }

    private func checkSignedIn() async {
        guard !finished else { return }
        let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        guard let sapisid = InnerTubeAuth.sapisid(in: cookies) else { return }
        let reachedMusic = webView.url?.host() == "music.youtube.com"
        guard sapisid != baseline || reachedMusic else { return }
        logger.notice("Signed in")
        finish(true)
    }

    private func finish(_ success: Bool) {
        guard !finished else { return }
        finished = true
        webView.configuration.websiteDataStore.httpCookieStore.remove(self)
        let callback = onFinish
        onFinish = nil
        if window.isVisible { window.close() }
        callback?(success)
    }

    func windowWillClose(_ notification: Notification) {
        if !finished { finish(false) }
    }
}
