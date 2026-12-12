//
//  EncoreModel.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import Observation
import os
import SwiftUI
import WebKit

enum EncoreTab: String, CaseIterable, Identifiable {
    case home = "Home"
    case explore = "Explore"
    case library = "Library"
    var id: String { rawValue }
}

/// A page pushed on top of a tab.
enum EncoreRoute: Hashable {
    case browse(Endpoint, title: String?)
    case search(String)
}

/// Encore's root: services, navigation, and what the player widget shows. The
/// widget on the desktop owns the window; this owns the state and the hidden
/// music.youtube.com page that plays the audio and lends its request identity.
@MainActor
@Observable
final class EncoreModel {
    let session = Session()
    let page = PlayerPage()
    let client: InnerTubeClient
    let player: PlayerService
    let home: BrowseModel
    let search: EncoreSearchModel

    private(set) var tab: EncoreTab = .home
    private(set) var stack: [EncoreRoute] = []
    var showsNowPlaying = false

    /// The Save to playlist list, while it's open.
    var playlistPicker: PlaylistPicker?
    /// A short message at the bottom, as the website shows once something is done.
    private(set) var toast: String?
    /// Menu entries showing their other side since they ran here, such as a
    /// song added to liked songs, which now offers to remove it.
    private(set) var flippedEntries: Set<String> = []
    /// Items taken out of the list on screen, as a song removed from a playlist.
    private(set) var removedItems: Set<String> = []
    /// Whether any of the player can be seen. The widget sets it as its panel
    /// is covered and uncovered.
    var isOnScreen = true

    /// Whether the progress bars and lyrics should move: while a song plays
    /// where it can be seen. The music plays on while they rest.
    var showsMovingProgress: Bool {
        player.isPlaying && isOnScreen
    }

    /// Whether the player floats above other windows instead of sitting on the
    /// desktop behind them. The widget applies this to its panel's level.
    var floats: Bool = UserDefaults.standard.bool(forKey: EncoreModel.floatsKey) {
        didSet {
            UserDefaults.standard.set(floats, forKey: EncoreModel.floatsKey)
            onFloatsChanged(floats)
        }
    }

    static let floatsKey = "encoreFloatsAboveWindows"

    /// Set by the widget so keyboard shortcuts only fire while its panel is key.
    @ObservationIgnored var isPanelKey: () -> Bool = { false }
    /// Set by the widget so a float toggle moves the real panel.
    @ObservationIgnored var onFloatsChanged: (Bool) -> Void = { _ in }
    /// Set by the widget so dragging the ••• button moves its panel; called
    /// as the pointer moves, then once with true when it's let go.
    @ObservationIgnored var dragWindow: (_ ended: Bool) -> Void = { _ in }

    /// The default browser Encore can import a sign-in from, and its profiles
    /// that are signed in to YouTube.
    private(set) var signInBrowser: BrowserImport.Browser?
    private(set) var browserProfiles: [BrowserImport.Profile] = []
    private(set) var isImporting = false

    var browserName: String { signInBrowser?.name ?? "Browser" }

    @ObservationIgnored private var login: LoginWindow?
    @ObservationIgnored private var keyMonitor: Any?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(subsystem: "com.marcuslai.Menubar", category: "login")
    /// Set once the browser sign-in has been copied fresh, until a page loads
    /// signed in, so a sign-in YouTube refuses isn't copied over and over.
    @ObservationIgnored private var renewedImport = false
    @ObservationIgnored private var profileScan: Task<Void, Never>?

    init() {
        client = InnerTubeClient(session: session)
        player = PlayerService(page: page, client: client)
        home = BrowseModel(endpoint: .browse("FEmusic_home"), client: client)
        search = EncoreSearchModel(client: client)
    }

    /// Wires the page up and loads home. Called once when the widget appears.
    func start() {
        page.onContext = { [weak self] context in self?.contextArrived(context) }
        page.onState = { [weak self] state in self?.player.apply(state) }
        page.onQueue = { [weak self] items in self?.player.applyQueue(items) }
        // Nothing is browsed while the page sleeps, so its saved answers can go.
        page.onSleep = { [weak self] in
            self?.player.pageWentToSleep()
            self?.client.clearCache()
        }
        page.loadHome()
        installKeys()
        Task { await session.refresh() }
        refreshBrowserProfiles()
    }

    /// Stops everything: the hidden page (and its audio) and the key monitor.
    /// Called when the widget is taken off the desktop.
    func stop() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        login = nil
        profileScan?.cancel()
        profileScan = nil
        page.close()
        client.invalidate()
    }

    private func contextArrived(_ context: PageContext) {
        let first = client.context == nil
        let accountChanged = client.context.map { $0.loggedIn != context.loggedIn || $0.delegatedSessionId != context.delegatedSessionId } ?? false
        client.update(context: context)
        if first || accountChanged { Task { await home.load(fresh: true) } }
        Task { await pageSaid(signedIn: context.loggedIn) }
    }

    /// Takes YouTube's word on the sign-in from each page. A sign-in copied
    /// from a browser goes stale once that browser renews its Google cookies:
    /// YouTube then serves the page signed out while the old cookies are still
    /// here. Encore copies the browser's fresh ones once and reloads; if that
    /// doesn't help, the sign-in shows as expired.
    private func pageSaid(signedIn: Bool) async {
        if signedIn {
            renewedImport = false
        } else if !renewedImport, !isImporting, let source = BrowserImport.Source.saved {
            renewedImport = true
            if await session.sapisid() != nil, await renewImport(from: source) { return }
        }
        await session.pageLoaded(signedIn: signedIn)
    }

    /// Copies the cookies again from the browser profile Encore was signed in
    /// from, then reloads the page. False when that profile can't be read.
    private func renewImport(from source: BrowserImport.Source) async -> Bool {
        guard let found = await source.resolve() else { return false }
        logger.notice("YouTube refused the browser sign-in; copying it again")
        isImporting = true
        defer { isImporting = false }
        do {
            try await BrowserImport.importCookies(
                from: found.profile, browser: found.browser, into: WKWebsiteDataStore.default().httpCookieStore
            )
        } catch {
            logger.error("Couldn't copy the browser sign-in again: \(error.localizedDescription, privacy: .public)")
            return false
        }
        client.clearCache()
        page.loadHome()
        return true
    }

    // MARK: - Navigation

    var currentRoute: EncoreRoute? { stack.last }

    func push(_ route: EncoreRoute) {
        showsNowPlaying = false
        removedItems.removeAll()
        if stack.last != route { stack.append(route) }
    }

    func back() {
        if playlistPicker != nil {
            playlistPicker = nil
        } else if showsNowPlaying {
            showsNowPlaying = false
        } else if !stack.isEmpty {
            removedItems.removeAll()
            stack.removeLast()
        }
    }

    func goTo(_ tab: EncoreTab) {
        showsNowPlaying = false
        removedItems.removeAll()
        self.tab = tab
        stack.removeAll()
    }

    /// Does what a tap on the website would: play, or open the page.
    func open(_ endpoint: Endpoint?, title: String? = nil) {
        guard let endpoint else { return }
        switch endpoint.kind {
        case .watch, .watchPlaylist:
            player.play(endpoint)
        case .browse:
            push(.browse(endpoint, title: title))
        case .search:
            if let query = endpoint.query { runSearch(query, params: endpoint.params) }
        }
    }

    func open(_ item: MediaItem) {
        if let open = item.open, open.kind == .browse {
            push(.browse(open, title: item.title))
        } else {
            player.play(item.playEndpoint ?? item.open)
        }
    }

    func runSearch(_ query: String, params: String? = nil) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        search.submit(trimmed, params: params)
        if case .search = stack.last { stack[stack.count - 1] = .search(trimmed) } else { push(.search(trimmed)) }
    }

    // MARK: - Item menus

    /// The side of an entry to show now.
    func side(of entry: ItemMenuEntry) -> ItemAction {
        flippedEntries.contains(entry.key) ? entry.flipped ?? entry.action : entry.action
    }

    /// Carries out an entry of an item's right-click menu, as its entry in
    /// the website's ⋮ menu would. itemId names the item in the list it's
    /// shown in, link is its address for Share, and queueItem the Up next
    /// song it belongs to, if any.
    func perform(_ entry: ItemMenuEntry, itemId: String, title: String, link: URL?, queueItem: QueueItem? = nil) {
        let action = side(of: entry)
        switch action.effect {
        case let .open(endpoint):
            open(endpoint)
        case let .queue(command):
            player.addToQueue(command)
            if let toast = action.toast { show(toast) }
        case let .removeFromQueue(command):
            guard let queueItem else { return }
            player.remove(queueItem, with: command)
        case let .account(command):
            Task {
                do {
                    try await client.perform(command)
                } catch {
                    show("Couldn't \(action.title.lowercased()): \(error.localizedDescription)")
                    return
                }
                if entry.flipped != nil { flippedEntries.formSymmetricDifference([entry.key]) }
                if action.removesItem { removedItems.insert(itemId) }
                if let toast = action.toast { show(toast) }
            }
        case let .saveToPlaylist(videoIds, playlistId):
            let picker = PlaylistPicker(title: title, videoIds: videoIds, playlistId: playlistId, client: client)
            playlistPicker = picker
            Task { await picker.load() }
        case .share:
            guard let link else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(link.absoluteString, forType: .string)
            show("Link copied")
        }
    }

    /// Shows a message at the bottom for a few seconds.
    func show(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    // MARK: - Account

    func showSignIn() {
        guard login == nil else { return }
        Task {
            let baseline = await session.sapisid()
            // The model lives as long as the widget, so a strong capture is fine here.
            let window = LoginWindow(baseline: baseline) { success in
                self.login = nil
                guard success else { return }
                // Signed in with Google here, so the browser's sign-in is no longer the one in use.
                BrowserImport.Source.saved = nil
                self.session.didSignIn()
                self.client.clearCache()
                self.page.loadHome()
                Task { await self.session.refresh() }
            }
            login = window
            window.show()
        }
    }

    func signOut() async {
        await session.signOut()
        BrowserImport.Source.saved = nil
        client.clearCache()
        page.loadHome()
        refreshBrowserProfiles()
    }

    /// Finds the default browser and its YouTube-signed-in profiles (no prompt).
    private func refreshBrowserProfiles() {
        let browser = BrowserImport.Browser.default
        signInBrowser = browser
        profileScan?.cancel()
        guard let browser else {
            browserProfiles = []
            return
        }
        profileScan = Task { [weak self] in
            let profiles = await BrowserImport.signedInProfiles(browser)
            guard !Task.isCancelled else { return }
            self?.browserProfiles = profiles
        }
    }

    /// Signs in by copying a browser profile's YouTube cookies into Encore.
    func importFromBrowser(_ profile: BrowserImport.Profile) {
        guard !isImporting, let browser = signInBrowser else { return }
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                let count = try await BrowserImport.importCookies(
                    from: profile, browser: browser, into: WKWebsiteDataStore.default().httpCookieStore
                )
                // Just copied fresh, so a page that still comes back signed out isn't worth another copy.
                renewedImport = true
                session.didSignIn()
                client.clearCache()
                page.loadHome()
                await session.refresh()
                if session.state == .signedIn {
                    BrowserImport.Source.saved = BrowserImport.Source(browser: browser.name, profile: profile.id)
                } else {
                    showImportAlert(title: "Imported, but not signed in",
                                    message: "Menubar copied \(count) cookies from \(browser.name) (\(profile.name)), but YouTube didn't accept the session. Try signing in with Google instead.")
                }
            } catch {
                showImportAlert(title: "Couldn't sign in with \(browser.name)", message: error.localizedDescription)
            }
        }
    }

    private func showImportAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    // MARK: - Keys

    /// Space plays and pauses, arrows seek, Escape goes back, while the widget
    /// is the key window and you aren't typing in a field.
    private func installKeys() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isPanelKey(),
                  !(NSApp.keyWindow?.firstResponder is NSTextView),
                  event.modifierFlags.isDisjoint(with: [.command, .control, .option])
            else { return event }
            switch event.keyCode {
            case 49: self.player.togglePlay() // space
            case 123: self.player.skip(by: -10) // ←
            case 124: self.player.skip(by: 10) // →
            case 53: self.back() // escape
            default: return event
            }
            return nil
        }
    }
}
