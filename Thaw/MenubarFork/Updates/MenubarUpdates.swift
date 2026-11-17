//
//  MenubarUpdates.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import MenuBarModel
import Observation
import UserNotifications

/// Menubar's updater, in place of Thaw's (Sparkle), which follows Thaw's own releases.
///
/// It checks Menubar's GitHub repository for a newer release, once a day and
/// when asked. Installing downloads the zip, checks its checksum and that the
/// app in it is signed by the same developer as this copy, moves this copy to
/// the Trash, puts the new one in its place and restarts with Thaw's own restart.
///
/// It runs in the app. Settings runs in a process of its own, so it reads the
/// updater's state from a file and sends it commands as notifications.
@MainActor
@Observable
final class MenubarUpdates {
    static let automaticKey = "menubarUpdatesAutomatic"
    /// The version an automatic check last announced, so it's announced once.
    static let announcedKey = "menubarUpdatesAnnouncedVersion"
    /// Automatic checks run when the last one is older than this.
    static let checkInterval: TimeInterval = 20 * 3600

    private(set) var state = MenubarUpdateState()

    @ObservationIgnored private weak var appState: AppState?
    @ObservationIgnored private var commandObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var scheduler: NSBackgroundActivityScheduler?
    @ObservationIgnored private let log = DiagLog(category: "MenubarUpdates")

    static var checksAutomatically: Bool {
        UserDefaults.standard.object(forKey: automaticKey) as? Bool ?? true
    }

    func start(appState: AppState) {
        guard MenubarUpdateChannel.isConfigured, let current = MenubarUpdateChannel.currentVersion else {
            log.info("Updates aren't set up for this build")
            return
        }
        self.appState = appState
        publish((MenubarUpdateChannel.readState() ?? MenubarUpdateState()).resumed(current: current))
        commandObserver = DistributedNotificationCenter.default().addObserver(
            forName: MenubarUpdateChannel.command, object: nil, queue: .main
        ) { [weak self] note in
            let command = (note.userInfo?["command"] as? String).flatMap(MenubarUpdateChannel.Command.init)
            Task { @MainActor in
                switch command {
                case .check: await self?.check()
                case .install: await self?.install()
                case nil: break
                }
            }
        }
        scheduleChecks()
    }

    // MARK: Checking

    /// A check soon after launch when one is due, and a daily one while it runs,
    /// left to macOS to fit in when it costs the least.
    private func scheduleChecks() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(45))
            await self?.checkIfDue()
        }
        let scheduler = NSBackgroundActivityScheduler(identifier: "\(Bundle.main.bundleIdentifier ?? "Menubar").updates")
        scheduler.repeats = true
        scheduler.interval = 24 * 3600
        scheduler.tolerance = 3 * 3600
        scheduler.qualityOfService = .utility
        scheduler.schedule { [weak self] completion in
            Task { @MainActor in await self?.checkIfDue() }
            completion(.finished)
        }
        self.scheduler = scheduler
    }

    private func checkIfDue() async {
        guard Self.checksAutomatically, !state.isBusy else { return }
        if let lastCheck = state.lastCheck, Date.now.timeIntervalSince(lastCheck) < Self.checkInterval {
            return
        }
        await check()
        announceIfNew()
    }

    /// Checks GitHub for a newer release.
    func check() async {
        guard !state.isBusy, let repository = MenubarUpdateChannel.repository, let current = MenubarUpdateChannel.currentVersion
        else {
            return
        }
        var checking = state
        checking.phase = .checking
        publish(checking)
        do {
            let latest = try await MenubarGitHub.signedIn(to: repository).latestRelease()
            publish(.checked(latest: latest, current: current, at: .now))
            log.info("Checked \(repository): newest is \(latest.tagName), this copy is \(current)")
        } catch {
            fail(error, keeping: nil)
            log.error("Update check failed: \(error.localizedDescription)")
        }
    }

    /// Posts a notification for a release an automatic check found, once per release.
    private func announceIfNew() {
        guard state.phase == .available, let version = state.release?.version?.description, UserDefaults.standard.string(forKey: Self.announcedKey) != version, let appState
        else {
            return
        }
        UserDefaults.standard.set(version, forKey: Self.announcedKey)
        Task { @MainActor in
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            // A click on it lands in Thaw's handler for update notifications, which asks here.
            appState.userNotificationManager.addRequest(
                with: .updateCheck,
                title: String(localized: "Menubar \(version) is available"),
                body: String(localized: "Click to see what's new and install it.")
            )
        }
    }

    // MARK: Installing

    /// Downloads, checks and installs the release a check found, then restarts.
    func install() async {
        guard !state.isBusy, let release = state.release, let version = release.version, let repository = MenubarUpdateChannel.repository, let appState
        else {
            return
        }
        let folder = URL.cachesDirectory
            .appending(path: Bundle.main.bundleIdentifier ?? "Menubar")
            .appending(path: "Updates/\(version)")
        var working = state
        working.phase = .downloading
        working.failure = nil
        publish(working)
        do {
            guard let asset = release.appArchive else {
                throw MenubarGitHub.Failure.noArchive(version: version.description)
            }
            let github = await MenubarGitHub.signedIn(to: repository)
            let archive = try await github.download(asset, into: folder)
            working.phase = .installing
            publish(working)
            let requirement = try MenubarUpdateInstaller.runningRequirement()
            let bundleIdentifier = Bundle.main.bundleIdentifier ?? ""
            let app = try await Task.detached(priority: .userInitiated) {
                try MenubarUpdateInstaller.checkDigest(of: archive, expected: asset.digest)
                let app = try MenubarUpdateInstaller.unpack(archive, into: folder.appending(path: "Unpacked"))
                try MenubarUpdateInstaller.verify(app, bundleIdentifier: bundleIdentifier, version: version, requirement: requirement)
                return app
            }.value
            let trashed = try MenubarUpdateInstaller.replace(Bundle.main.bundleURL, with: app)
            log.info("Installed Menubar \(version); the previous copy is at \(trashed?.path ?? "?")")
            try? FileManager.default.removeItem(at: folder)
            appState.restartSelf()
        } catch {
            fail(error, keeping: release)
            log.error("Update install failed: \(error.localizedDescription)")
            try? FileManager.default.removeItem(at: folder)
        }
    }

    // MARK: From Thaw's menu and notification

    /// Thaw's "Check for Updates…" in its menu, and a click on the update
    /// notification: check, then say what was found, with the choice to install.
    func checkInteractively() {
        Task { @MainActor in
            if state.phase != .available {
                await check()
            }
            NSApp.activate()
            switch state.phase {
            case .available:
                guard let release = state.release else { return }
                if MenubarUpdatesAlert.offer(release) {
                    await install()
                    if state.phase == .failed {
                        MenubarUpdatesAlert.failed(state.failure)
                    }
                }
            case .failed:
                MenubarUpdatesAlert.failed(state.failure)
            default:
                MenubarUpdatesAlert.upToDate()
            }
        }
    }

    // MARK: State

    private func fail(_ error: any Error, keeping release: MenubarRelease?) {
        var failed = state
        failed.phase = .failed
        failed.release = release ?? state.release
        failed.failure = error.localizedDescription
        publish(failed)
    }

    private func publish(_ state: MenubarUpdateState) {
        self.state = state
        MenubarUpdateChannel.write(state)
    }
}

/// The alerts for checks started from Thaw's menu or a notification.
@MainActor
enum MenubarUpdatesAlert {
    /// Offers release; true to install it.
    static func offer(_ release: MenubarRelease) -> Bool {
        let alert = NSAlert()
        let version = release.version?.description ?? release.tagName
        alert.messageText = String(localized: "Menubar \(version) is available")
        alert.informativeText = String(localized: "You have \(MenubarUpdateChannel.currentVersion?.description ?? "?"). Installing moves this copy to the Trash and restarts Menubar.")
        if let notes = release.body?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            alert.accessoryView = notesView(notes)
        }
        alert.addButton(withTitle: String(localized: "Install and Restart"))
        alert.addButton(withTitle: String(localized: "Later"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func upToDate() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Menubar is up to date")
        alert.informativeText = String(localized: "\(MenubarUpdateChannel.currentVersion?.description ?? "This copy") is the newest release.")
        alert.runModal()
    }

    static func failed(_ reason: String?) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Couldn't update Menubar")
        alert.informativeText = reason ?? String(localized: "Something went wrong.")
        alert.runModal()
    }

    /// The release notes, as Markdown, in a small scrolling box.
    private static func notesView(_ notes: String) -> NSView {
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 0, width: 380, height: 160)
        scroll.borderType = .bezelBorder
        if let text = scroll.documentView as? NSTextView {
            text.isEditable = false
            text.drawsBackground = false
            text.textContainerInset = NSSize(width: 4, height: 6)
            let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            let styled = (try? AttributedString(markdown: notes, options: options)).map { NSAttributedString($0) }
                ?? NSAttributedString(string: notes)
            let body = NSMutableAttributedString(attributedString: styled)
            body.addAttributes(
                [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.labelColor],
                range: NSRange(location: 0, length: body.length)
            )
            text.textStorage?.setAttributedString(body)
        }
        return scroll
    }
}
