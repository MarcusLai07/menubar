//
//  MenubarUpdatesCard.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import SwiftUI
import ThawUI

/// About's update card in the fork, in place of Thaw's: where Menubar stands,
/// Install when there's a newer release, and the daily check.
///
/// Settings may run in a process of its own, so this reads the updater's
/// state from its file and sends it commands; the updater runs in the app.
struct MenubarUpdatesCard: View {
    @State private var state = MenubarUpdateChannel.readState() ?? MenubarUpdateState()
    @State private var showsNotes = false
    @AppStorage(MenubarUpdates.automaticKey) private var checksAutomatically = true

    private let current = MenubarUpdateChannel.currentVersion
    private let repository = MenubarUpdateChannel.repository

    var body: some View {
        if current != nil, let repository {
            VStack(spacing: 8) {
                card
                footnote(repository)
            }
            .onAppear { state = MenubarUpdateChannel.readState() ?? state }
            .onReceive(DistributedNotificationCenter.default().publisher(for: MenubarUpdateChannel.stateChanged).receive(on: RunLoop.main)) { _ in
                state = MenubarUpdateChannel.readState() ?? state
            }
        } else {
            Text("This build has no update source. Releases are set up in Extras/Menubar.xcconfig.")
                .font(.callout)
                .foregroundStyle(ThawInk.supporting)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var card: some View {
        VStack(spacing: 0) {
            row {
                status
            } control: {
                if state.release != nil, [.available, .failed].contains(state.phase) {
                    Button("Install and Restart") { MenubarUpdateChannel.send(.install) }
                        .buttonStyle(.settingsGlass)
                }
            }
            if let notes = state.release?.body?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                DisclosureGroup("What's new", isExpanded: $showsNotes) {
                    Text(Self.markdown(notes))
                        .font(.callout)
                        .foregroundStyle(ThawInk.supporting)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
            Divider()
            row {
                Text("Check every day")
            } control: {
                Toggle("Check every day", isOn: $checksAutomatically)
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            Divider()
            row {
                Text(lastCheckText)
                    .foregroundStyle(ThawInk.supporting)
            } control: {
                Button("Check Now") { MenubarUpdateChannel.send(.check) }
                    .buttonStyle(.settingsGlass)
                    .disabled(state.isBusy)
            }
        }
        .font(.callout)
        .background(.quinary, in: RoundedRectangle(cornerRadius: ThawRadius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: ThawRadius.card, style: .continuous)
                .strokeBorder(.separator.opacity(0.5), lineWidth: 0.5)
        }
    }

    @ViewBuilder
    private var status: some View {
        let version = state.release?.version?.description ?? ""
        switch state.phase {
        case .idle:
            Label("Not checked yet", systemImage: "arrow.triangle.2.circlepath")
        case .checking:
            busy("Checking…")
        case .upToDate:
            Label("Menubar is up to date", systemImage: "checkmark.circle.fill")
                .symbolRenderingMode(.multicolor)
        case .available:
            Label("Menubar \(version) is available", systemImage: "arrow.down.circle.fill")
                .foregroundStyle(.tint)
        case .downloading:
            busy("Downloading \(version)…")
        case .installing:
            busy("Installing \(version)…")
        case .failed:
            Label(state.failure ?? String(localized: "Something went wrong."), systemImage: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.multicolor)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func busy(_ title: LocalizedStringKey) -> some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            Text(title)
        }
    }

    private var lastCheckText: LocalizedStringKey {
        guard let date = state.lastCheck else { return "Not checked yet" }
        return "Last checked \(date.formatted(date: .abbreviated, time: .shortened))"
    }

    private func footnote(_ repository: String) -> some View {
        VStack(spacing: 2) {
            Text("Releases come from \(repository) on GitHub, through the GitHub CLI's sign-in, and must be signed by the same developer as this copy.")
            if !MenubarUpdateChannel.isReleaseBuild {
                Text("This copy was built on this Mac, not downloaded as a release.")
            }
            if let url = URL(string: "https://github.com/\(repository)/releases") {
                Link("All Releases", destination: url)
            }
        }
        .font(.footnote)
        .foregroundStyle(ThawInk.supporting)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(@ViewBuilder label: () -> some View, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            label()
            Spacer(minLength: 12)
            control()
                .labelsHidden()
                .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private static func markdown(_ notes: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: notes, options: options)) ?? AttributedString(notes)
    }
}

/// The Privacy pane's network section in the fork: the update check, and
/// the desktop widgets that go online while they're on.
struct MenubarPrivacyNetworkNote: View {
    @AppStorage(MenubarUpdates.automaticKey) private var checksAutomatically = true
    @AppStorage(MenubarDesk.serviceStatusKey) private var showsServiceStatus = false
    @AppStorage(MenubarDesk.connectionKey) private var showsConnection = false
    @AppStorage(MenubarDesk.encoreKey) private var showsEncore = false
    /// Switched off, the player is only hidden, and its page stays online until it's closed.
    @AppStorage(MenubarDesk.encoreRunningKey) private var encoreRuns = false

    private var encoreGoesOnline: Bool {
        showsEncore || encoreRuns
    }

    private var widgetsGoOnline: Bool {
        showsServiceStatus || showsConnection || encoreGoesOnline
    }

    var body: some View {
        if let repository = MenubarUpdateChannel.repository, MenubarUpdateChannel.currentVersion != nil {
            Toggle(isOn: $checksAutomatically) {
                Text("Check for Menubar updates every day")
            }
            .annotation {
                Text("Asks api.github.com for the newest release of \(repository), and downloads it from GitHub when you install it. The requests carry the GitHub CLI's sign-in, because the repository is private. Checking now and installing, in About, happen only when you click them.")
            }
        } else if !widgetsGoOnline {
            Text("This build of \(Constants.displayName) makes no network calls.")
                .foregroundStyle(ThawInk.supporting)
        }
        if showsServiceStatus {
            LabeledContent("Service Status") {
                Text("On the desktop").foregroundStyle(ThawInk.supporting)
            }
            .annotation {
                Text("Reads the public status page of each service you pick, every five minutes while you can see it, with no cookies or sign-in.")
            }
        }
        if showsConnection {
            LabeledContent("Connection") {
                Text("On the desktop").foregroundStyle(ThawInk.supporting)
            }
            .annotation {
                Text("Every 30 seconds while you can see it: a ping to your router, a question about apple.com to your DNS server, and a visit to captive.apple.com, the page macOS itself loads to spot Wi-Fi sign-in pages.")
            }
        }
        if encoreGoesOnline {
            LabeledContent("YouTube Music") {
                Text(showsEncore ? "On the desktop" : "Hidden, still running").foregroundStyle(ThawInk.supporting)
            }
            .annotation {
                Text("A hidden music.youtube.com page plays the audio and loads what the website loads. Home, search, your library and lyrics come from YouTube Music's web API, and cover art from YouTube's image servers. When you're signed in, these carry your YouTube sign-in. Sign in with Google opens Google's own sign-in page. Switching the player off only hides it; Close YouTube Music, in \(Constants.displayName)'s menu, stops all of this.")
            }
        }
        if widgetsGoOnline {
            Text("Nothing else goes out. Turn the desktop widgets off in Desktop Widgets.")
                .foregroundStyle(ThawInk.supporting)
        } else if MenubarUpdateChannel.repository != nil {
            Text("Nothing else goes out.")
                .foregroundStyle(ThawInk.supporting)
        }
    }
}
