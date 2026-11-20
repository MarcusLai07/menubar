//
//  PageViews.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import SwiftUI

/// A whole browse page: header, chips, shelves, and more as you scroll.
struct PageContent: View {
    @Environment(EncoreModel.self) private var app
    let model: BrowseModel
    var showsChips = true
    var banner: AnyView?

    var body: some View {
        if let page = model.page {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 30) {
                    if let banner { banner }
                    if let header = page.header { PageHeaderView(header: header) }
                    if showsChips, !page.chips.isEmpty {
                        ChipRow(chips: page.chips) { chip in Task { await model.select(chip) } }
                    }
                    if model.isLoading, page.shelves.isEmpty {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.top, 40)
                    }
                    ForEach(page.shelves) { ShelfView(shelf: $0) }
                    if model.canLoadMore || model.isLoadingMore {
                        ProgressView()
                            .controlSize(.small)
                            .frame(maxWidth: .infinity)
                            .onAppear { Task { await model.loadMore() } }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
            }
        } else if let error = model.error {
            MessageView(systemImage: "wifi.exclamationmark", title: "Couldn't load this page", detail: error,
                        actionTitle: "Try Again") { Task { await model.load(fresh: true) } }
        } else {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Any page reached by a browse endpoint: album, playlist, artist, mood, "More".
struct BrowseScreen: View {
    @Environment(EncoreModel.self) private var app
    let endpoint: Endpoint
    @State private var model: BrowseModel?

    var body: some View {
        Group {
            if let model { PageContent(model: model) } else { ProgressView().controlSize(.small) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: endpoint) {
            let fresh = BrowseModel(endpoint: endpoint, client: app.client)
            model = fresh
            await fresh.load()
        }
    }
}

/// The top of an album, playlist or artist page.
struct PageHeaderView: View {
    @Environment(EncoreModel.self) private var app
    let header: PageHeader
    @State private var expanded = false

    var body: some View {
        if header.isArtist { artist } else { detail }
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom, spacing: 18) {
                RemoteImage(url: header.thumbnail)
                    .frame(width: 168, height: 168)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 6) {
                    Text(header.title)
                        .font(.system(size: 26, weight: .bold))
                        .lineLimit(3)
                        .textSelection(.enabled)
                    if !header.strapline.isEmpty {
                        LinkText(links: header.strapline, font: .system(size: 15, weight: .semibold), color: .white)
                    }
                    if let subtitle = header.subtitle {
                        Text(subtitle).font(.system(size: 13)).foregroundStyle(EncoreTheme.secondary)
                    }
                    if let second = header.secondSubtitle {
                        Text(second).font(.system(size: 13)).foregroundStyle(EncoreTheme.secondary)
                    }
                }
            }
            buttons
            if let description = header.description, !description.isEmpty {
                Text(description)
                    .font(.system(size: 13))
                    .foregroundStyle(EncoreTheme.secondary)
                    .lineLimit(expanded ? nil : 3)
                    .onTapGesture { expanded.toggle() }
            }
        }
    }

    private var artist: some View {
        ZStack(alignment: .bottomLeading) {
            RemoteImage(url: header.thumbnail)
                .frame(height: 260)
                .frame(maxWidth: .infinity)
                .overlay(LinearGradient(colors: [.clear, EncoreTheme.background], startPoint: .center, endPoint: .bottom))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 10) {
                Text(header.title)
                    .font(.system(size: 34, weight: .heavy))
                    .lineLimit(2)
                    .shadow(radius: 8)
                if let subtitle = header.subtitle {
                    Text(subtitle).font(.system(size: 13)).foregroundStyle(EncoreTheme.secondary)
                }
                buttons
            }
            .padding(16)
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            if let play = header.play {
                PillButton(title: "Play", systemImage: "play.fill", prominent: true) { app.player.play(play) }
            }
            if let shuffle = header.shuffle {
                PillButton(title: "Shuffle", systemImage: "shuffle") { app.player.play(shuffle) }
            }
            if let radio = header.radio {
                PillButton(title: "Radio", systemImage: "dot.radiowaves.left.and.right") { app.player.play(radio) }
            }
        }
    }
}

// MARK: - Tabs

struct HomeView: View {
    @Environment(EncoreModel.self) private var app

    var body: some View {
        let showsBanner = app.session.state == .signedOut || app.session.state == .expired
        PageContent(model: app.home, banner: showsBanner ? AnyView(signInBanner) : nil)
            .task { await app.home.loadIfNeeded() }
    }

    private var signInBanner: some View {
        let expired = app.session.state == .expired
        return HStack(spacing: 12) {
            Image(systemName: "person.crop.circle").font(.system(size: 22))
            VStack(alignment: .leading, spacing: 2) {
                Text(expired ? "Your sign-in has expired" : "Sign in for your own Home")
                    .font(.system(size: 14, weight: .semibold))
                Text(expired
                    ? "YouTube no longer accepts it. Sign in again for your mixes and playlists."
                    : "Your mixes, Listen again and playlists, as on the website.")
                    .font(.system(size: 12)).foregroundStyle(EncoreTheme.secondary)
            }
            Spacer()
            PillButton(title: "Sign in", prominent: true) { app.showSignIn() }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(EncoreTheme.surface))
    }
}

/// A row of segment buttons over a page.
struct SegmentBar<Value: Hashable & Identifiable>: View {
    let values: [Value]
    let title: (Value) -> String
    @Binding var selection: Value

    var body: some View {
        ChipRow(chips: values.map { Chip(id: "\($0.id)", title: title($0), endpoint: nil, deselect: nil, isSelected: $0 == selection) }) { chip in
            if let value = values.first(where: { chip.id == "\($0.id)" }) { selection = value }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
    }
}

struct ExploreView: View {
    enum Section: String, CaseIterable, Identifiable {
        case explore = "Explore", releases = "New releases", charts = "Charts", moods = "Moods & genres"
        var id: String { rawValue }
        var endpoint: Endpoint {
            switch self {
            case .explore: .browse("FEmusic_explore")
            case .releases: .browse("FEmusic_new_releases")
            case .charts: .browse("FEmusic_charts")
            case .moods: .browse("FEmusic_moods_and_genres")
            }
        }
    }

    @State private var section: Section = .explore

    var body: some View {
        VStack(spacing: 0) {
            SegmentBar(values: Section.allCases, title: \.rawValue, selection: $section)
            BrowseScreen(endpoint: section.endpoint)
        }
    }
}

struct LibraryView: View {
    @Environment(EncoreModel.self) private var app

    enum Section: String, CaseIterable, Identifiable {
        case playlists = "Playlists", songs = "Songs", albums = "Albums", artists = "Artists", history = "History"
        var id: String { rawValue }
        var endpoint: Endpoint {
            switch self {
            case .playlists: .browse("FEmusic_liked_playlists")
            case .songs: .browse("FEmusic_liked_videos")
            case .albums: .browse("FEmusic_liked_albums")
            case .artists: .browse("FEmusic_library_corpus_track_artists")
            case .history: .browse("FEmusic_history")
            }
        }
    }

    @State private var section: Section = .playlists

    var body: some View {
        if app.session.state == .signedIn {
            VStack(spacing: 0) {
                SegmentBar(values: Section.allCases, title: \.rawValue, selection: $section)
                BrowseScreen(endpoint: section.endpoint)
            }
        } else {
            MessageView(systemImage: "music.note.list", title: "Your library",
                        detail: "Sign in to see your playlists, Liked Music, albums and artists.",
                        actionTitle: "Sign in") { app.showSignIn() }
        }
    }
}
