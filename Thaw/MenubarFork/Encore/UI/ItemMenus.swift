//
//  ItemMenus.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import SwiftUI

extension View {
    /// Gives a song, album, playlist or artist its right-click menu: the
    /// entries of YouTube's own ⋮ menu for it. Without entries the widget's
    /// menu shows instead. queueItem marks a song in Up next.
    @ViewBuilder
    func itemMenu(_ entries: [ItemMenuEntry], itemId: String, title: String, link: URL?, queueItem: QueueItem? = nil) -> some View {
        if entries.isEmpty {
            self
        } else {
            contextMenu {
                ItemMenu(entries: entries, itemId: itemId, title: title, link: link, queueItem: queueItem)
            }
        }
    }

    /// The right-click menu of a song, album, playlist or artist in a list.
    func itemMenu(_ item: MediaItem) -> some View {
        itemMenu(item.menu.filter(\.isForLists), itemId: item.id, title: item.title, link: item.link)
    }
}

extension ItemMenuEntry {
    /// Remove from queue belongs to Up next only.
    var isForLists: Bool {
        if case .removeFromQueue = action.effect { return false }
        return true
    }
}

private struct ItemMenu: View {
    @Environment(EncoreModel.self) private var app
    let entries: [ItemMenuEntry]
    let itemId: String
    let title: String
    let link: URL?
    let queueItem: QueueItem?

    var body: some View {
        ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
            let action = app.side(of: entry)
            Button {
                app.perform(entry, itemId: itemId, title: title, link: link, queueItem: queueItem)
            } label: {
                if let symbol = action.symbol {
                    Label(action.title, systemImage: symbol)
                } else {
                    Text(action.title)
                }
            }
        }
    }
}

/// Save to playlist, over the widget: your playlists, each ticked if it has
/// the item already. A click adds it or takes it out.
struct PlaylistPickerView: View {
    @Environment(EncoreModel.self) private var app
    let picker: PlaylistPicker

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .contentShape(Rectangle())
                .onTapGesture { app.playlistPicker = nil }
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Save to playlist").font(.system(size: 17, weight: .bold))
                    Text(picker.title).font(.system(size: 12)).foregroundStyle(EncoreTheme.secondary).lineLimit(1)
                }
                content
                if let error = picker.error {
                    Text(error).font(.system(size: 12)).foregroundStyle(EncoreTheme.accent).lineLimit(2)
                }
                HStack {
                    Spacer()
                    PillButton(title: "Done", prominent: true) { app.playlistPicker = nil }
                }
            }
            .padding(18)
            .frame(width: 340)
            .frame(maxHeight: 460)
            .background(RoundedRectangle(cornerRadius: 14).fill(EncoreTheme.surface).shadow(color: .black.opacity(0.5), radius: 18, y: 8))
        }
    }

    @ViewBuilder
    private var content: some View {
        switch picker.state {
        case .loading:
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 80)
        case let .failed(message):
            MessageView(systemImage: "text.badge.plus", title: "Couldn't load your playlists", detail: message,
                        actionTitle: "Try Again") { Task { await picker.load() } }
                .frame(height: 200)
        case .loaded:
            if picker.choices.isEmpty {
                Text("You have no playlists to save to yet.")
                    .font(.system(size: 13))
                    .foregroundStyle(EncoreTheme.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(picker.choices) { choice in
                            PlaylistChoiceRow(choice: choice, isChanging: picker.changing.contains(choice.id)) {
                                Task { await picker.toggle(choice) }
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct PlaylistChoiceRow: View {
    let choice: PlaylistChoice
    let isChanging: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                RemoteImage(url: choice.thumbnail)
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                Text(choice.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Spacer(minLength: 6)
                if isChanging {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: choice.contains ? "checkmark.circle.fill" : "plus.circle")
                        .font(.system(size: 16))
                        .foregroundStyle(choice.contains ? Color.white : EncoreTheme.secondary)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Color.white.opacity(0.06) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isChanging || (choice.contains ? choice.remove : choice.add) == nil)
        .onHover { hovering = $0 }
        .help(choice.contains ? "Remove from this playlist" : "Add to this playlist")
    }
}

/// A short message at the bottom of the widget, such as "Song will play next".
struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.black)
            .lineLimit(2)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Capsule().fill(Color.white))
            .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
    }
}
