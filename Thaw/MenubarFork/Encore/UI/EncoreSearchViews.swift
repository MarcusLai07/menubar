//
//  EncoreSearchViews.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import SwiftUI

/// The search box in the header.
struct SearchField: View {
    @Environment(EncoreModel.self) private var app
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var search = app.search
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(EncoreTheme.secondary)
            TextField("Search songs, albums, artists", text: $search.text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($focused)
                .onSubmit { app.runSearch(search.text) }
                .onChange(of: search.text) { search.textChanged() }
                .onExitCommand { search.clearSuggestions(); focused = false }
            if !search.text.isEmpty {
                Button { search.text = ""; search.clearSuggestions() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(EncoreTheme.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8).fill(focused ? EncoreTheme.chipHover : EncoreTheme.chip))
        .onChange(of: focused) { if !focused { Task { try? await Task.sleep(for: .milliseconds(200)); search.clearSuggestions() } } }
    }
}

/// The dropdown under the search box while typing.
struct SuggestionList: View {
    @Environment(EncoreModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(app.search.suggestions.enumerated()), id: \.offset) { _, suggestion in
                switch suggestion {
                case let .query(text):
                    SuggestionRow { app.runSearch(text) } label: {
                        Image(systemName: "magnifyingglass").foregroundStyle(EncoreTheme.secondary).frame(width: 32)
                        Text(text).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    }
                case let .item(item):
                    SuggestionRow { app.search.clearSuggestions(); app.open(item) } label: {
                        RemoteImage(url: item.thumbnail)
                            .frame(width: 32, height: 32)
                            .clipShape(item.kind == .artist ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 4)))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            Text(item.subtitleText).font(.system(size: 11)).foregroundStyle(EncoreTheme.secondary).lineLimit(1)
                        }
                    }
                }
            }
        }
        .padding(6)
        .frame(width: 340)
        .background(RoundedRectangle(cornerRadius: 12).fill(EncoreTheme.surface).shadow(color: .black.opacity(0.5), radius: 18, y: 8))
    }
}

private struct SuggestionRow<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) { label; Spacer(minLength: 0) }
                .padding(.horizontal, 6)
                .frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? EncoreTheme.raised : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Search results in YouTube's order, with filter chips and a Top result card.
struct SearchResultsView: View {
    @Environment(EncoreModel.self) private var app

    var body: some View {
        let search = app.search
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                if let chips = search.results?.chips, !chips.isEmpty {
                    ChipRow(chips: chips) { search.select($0) }
                }
                if search.isLoading {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.top, 30)
                } else if let error = search.error {
                    MessageView(systemImage: "exclamationmark.magnifyingglass", title: "Search failed", detail: error,
                                actionTitle: "Try Again") { app.runSearch(search.query, params: search.params) }
                } else if let results = search.results {
                    if let top = results.top { TopResultCard(top: top) }
                    ForEach(results.shelves) { ShelfView(shelf: $0) }
                    if results.top == nil, results.shelves.isEmpty {
                        MessageView(systemImage: "magnifyingglass", title: "No results for “\(search.query)”")
                    }
                    if results.continuation != nil || search.isLoadingMore {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity)
                            .onAppear { Task { await search.loadMore() } }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
    }
}

/// The big first result: the artist, album or song YouTube thinks you meant.
struct TopResultCard: View {
    @Environment(EncoreModel.self) private var app
    let top: TopResult

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                RemoteImage(url: top.item.thumbnail)
                    .frame(width: 96, height: 96)
                    .clipShape(top.item.kind == .artist ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 6)))
                    .onTapGesture { app.open(top.item) }
                    .itemMenu(top.item)
                VStack(alignment: .leading, spacing: 4) {
                    Text(top.item.title)
                        .font(.system(size: 22, weight: .bold))
                        .lineLimit(2)
                        .onTapGesture { app.open(top.item) }
                        .itemMenu(top.item)
                    LinkText(links: top.item.subtitle, font: .system(size: 13))
                    HStack(spacing: 8) {
                        if let play = top.item.playEndpoint {
                            PillButton(title: "Play", systemImage: "play.fill", prominent: true) { app.player.play(play) }
                        }
                        ForEach(top.actions, id: \.self) { action in
                            PillButton(title: action.text, systemImage: action.text == "Shuffle" ? "shuffle" : "dot.radiowaves.left.and.right") {
                                app.open(action.endpoint)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
            }
            if !top.rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(top.rows) { RowView(item: $0) }
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12).fill(EncoreTheme.surface))
    }
}
