//
//  WidgetRoot.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import SwiftUI

/// Everything inside the widget panel.
struct WidgetRoot: View {
    @Environment(EncoreModel.self) private var app

    /// The widget zooms with its window. Within the clamp it's a true zoom
    /// (everything keeps its proportions); past the clamp it stops scaling and
    /// the layout gets more or less room instead — so cards reflow rather than
    /// turning illegibly small or cartoonishly large.
    private static let referenceWidth: CGFloat = 560
    private static let minScale: CGFloat = 0.8
    private static let maxScale: CGFloat = 1.4

    static func contentScale(forWidth width: CGFloat) -> CGFloat {
        guard width > 0 else { return 1 }
        return min(max(width / referenceWidth, minScale), maxScale)
    }

    var body: some View {
        GeometryReader { geo in
            let scale = Self.contentScale(forWidth: geo.size.width)
            panelContent
                .frame(width: geo.size.width / scale, height: geo.size.height / scale, alignment: .topLeading)
                .scaleEffect(scale, anchor: .topLeading)
        }
        .background(EncoreTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: EncoreTheme.corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: EncoreTheme.corner, style: .continuous).strokeBorder(EncoreTheme.hairline))
        .environment(\.colorScheme, .dark)
        .tint(.white)
    }

    private var panelContent: some View {
        VStack(spacing: 0) {
            HeaderBar()
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 0) {
                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    MiniPlayer()
                }
                if app.showsNowPlaying {
                    NowPlayingView()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .zIndex(1)
                }
                if !app.search.suggestions.isEmpty {
                    SuggestionList()
                        .padding(.trailing, 14)
                        .padding(.top, 4)
                        .zIndex(2)
                }
            }
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder
    private var content: some View {
        switch app.currentRoute {
        case let .browse(endpoint, _):
            BrowseScreen(endpoint: endpoint).id(endpoint)
        case .search:
            SearchResultsView()
        case nil:
            switch app.tab {
            case .home: HomeView()
            case .explore: ExploreView()
            case .library: LibraryView()
            }
        }
    }
}

/// The top bar: back, tabs, search, and a menu. Drag it to move the widget.
struct HeaderBar: View {
    @Environment(EncoreModel.self) private var app

    var body: some View {
        HStack(spacing: 6) {
            if app.currentRoute != nil || app.showsNowPlaying {
                IconButton(systemImage: "chevron.left", size: 14) { withAnimation(.snappy) { app.back() } }
                    .help("Back")
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(EncoreTheme.accent)
                    .frame(width: 26)
            }
            ForEach(EncoreTab.allCases) { tab in
                let selected = app.tab == tab && app.currentRoute == nil && !app.showsNowPlaying
                Button { app.goTo(tab) } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 14, weight: selected ? .bold : .medium))
                        .foregroundStyle(selected ? Color.white : EncoreTheme.secondary)
                        .padding(.horizontal, 6)
                        .frame(height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 8)
            SearchField().frame(minWidth: 140, maxWidth: 260)
            Menu {
                if app.session.state == .signedIn {
                    Button("Sign Out") { Task { await app.signOut() } }
                } else {
                    if app.session.state == .expired {
                        Text("Your sign-in has expired")
                    }
                    ForEach(app.browserProfiles) { profile in
                        Button("Sign in with \(app.browserName) — \(profile.name)") { app.importFromBrowser(profile) }
                            .disabled(app.isImporting)
                    }
                    Button("Sign in with Google…") { app.showSignIn() }
                }
                Divider()
                Toggle("Float Above Windows", isOn: Binding(get: { app.floats }, set: { app.floats = $0 }))
                Button("Reload YouTube Music") { app.page.loadHome() }
                Button("Remove from Desktop") { MenubarFork.desk.showsEncore = false }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 15)).foregroundStyle(EncoreTheme.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(height: 50)
        .background(EncoreTheme.background)
        .overlay(alignment: .bottom) { Rectangle().fill(EncoreTheme.hairline).frame(height: 1) }
    }
}
