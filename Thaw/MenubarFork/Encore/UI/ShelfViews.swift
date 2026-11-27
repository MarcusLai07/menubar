//
//  ShelfViews.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import SwiftUI

/// One shelf: its title row, then cards, row columns, a list or buttons.
struct ShelfView: View {
    @Environment(EncoreModel.self) private var app
    let shelf: Shelf

    /// Its items, less any taken out here, as a song removed from the playlist.
    private var items: [MediaItem] {
        app.removedItems.isEmpty ? shelf.items : shelf.items.filter { !app.removedItems.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if shelf.title != nil || shelf.playAll != nil || shelf.more != nil {
                titleRow
            }
            switch shelf.style {
            case .cards:
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(items) { CardView(item: $0) }
                    }
                }
            case let .rows(perColumn):
                RowColumns(items: items, perColumn: perColumn)
            case .list:
                LazyVStack(spacing: 0) {
                    ForEach(items) { RowView(item: $0, showsTrackNumber: $0.trackNumber != nil) }
                }
            case .buttons:
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(items) { MoodButton(item: $0) }
                }
            }
        }
    }

    private var titleRow: some View {
        HStack(alignment: .center, spacing: 10) {
            if let thumbnail = shelf.thumbnail {
                RemoteImage(url: thumbnail).frame(width: 36, height: 36).clipShape(Circle())
            }
            VStack(alignment: .leading, spacing: 1) {
                if let strapline = shelf.strapline {
                    Text(strapline.uppercased())
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(EncoreTheme.secondary)
                }
                if let title = shelf.title {
                    Text(title).font(.system(size: 21, weight: .bold)).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let playAll = shelf.playAll {
                PillButton(title: "Play all") { app.player.play(playAll) }
            }
            if let more = shelf.more {
                PillButton(title: "More") { app.open(more, title: shelf.title) }
            }
        }
    }
}

/// Quick picks: columns of compact song rows, scrolled sideways.
struct RowColumns: View {
    let items: [MediaItem]
    let perColumn: Int

    var body: some View {
        GeometryReader { proxy in
            let width = min(max(proxy.size.width * 0.86, 260), 420)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(Array(stride(from: 0, to: items.count, by: perColumn)), id: \.self) { start in
                        VStack(spacing: 0) {
                            ForEach(items[start ..< min(start + perColumn, items.count)]) { item in
                                RowView(item: item, showsTrackNumber: false)
                            }
                        }
                        .frame(width: width)
                    }
                }
            }
            .scrollTargetBehavior(.viewAligned)
        }
        .frame(height: CGFloat(perColumn) * RowView.height)
    }
}

/// A square (or 16:9 / round) card with title and subtitle under it.
struct CardView: View {
    @Environment(EncoreModel.self) private var app
    let item: MediaItem
    @State private var hovering = false

    private var width: CGFloat { item.isWide ? 248 : 168 }
    private var imageHeight: CGFloat { item.isWide ? 140 : 168 }

    var body: some View {
        VStack(alignment: item.kind == .artist ? .center : .leading, spacing: 6) {
            ZStack {
                RemoteImage(url: item.thumbnail)
                    .frame(width: width, height: imageHeight)
                    .clipShape(item.kind == .artist ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 6)))
                if hovering, let play = item.playEndpoint {
                    PlayOverlayButton { app.player.play(play) }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { app.open(item) }

            Text(item.title)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(2)
                .multilineTextAlignment(item.kind == .artist ? .center : .leading)
                .onTapGesture { app.open(item) }
            if !item.subtitle.isEmpty {
                LinkText(links: item.subtitle, lineLimit: 2)
                    .multilineTextAlignment(item.kind == .artist ? .center : .leading)
            }
        }
        .frame(width: width, alignment: item.kind == .artist ? .center : .leading)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .itemMenu(item)
    }
}

struct PlayOverlayButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "play.fill")
                .font(.system(size: 16.8))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(.black.opacity(0.6)))
        }
        .buttonStyle(.plain)
    }
}

/// A list row: artwork (or track number), title, byline, duration.
struct RowView: View {
    static let height: CGFloat = 60
    @Environment(EncoreModel.self) private var app
    let item: MediaItem
    var showsTrackNumber = false
    @State private var hovering = false

    private var isCurrent: Bool { item.videoId != nil && item.videoId == app.player.track?.videoId }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if showsTrackNumber {
                    Text(item.trackNumber ?? "")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(EncoreTheme.secondary)
                        .frame(width: 32)
                        .opacity(hovering ? 0 : 1)
                } else {
                    RemoteImage(url: item.thumbnail)
                        .frame(width: 44, height: 44)
                        .clipShape(item.kind == .artist ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 4)))
                }
                // The speaker on the song playing now, or a play button while hovering a playable row.
                if isCurrent || (hovering && item.playEndpoint != nil) {
                    Image(systemName: isCurrent ? (app.player.isPlaying ? "speaker.wave.2.fill" : "speaker.fill") : "play.fill")
                        .font(.system(size: isCurrent ? 13 : 14))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(showsTrackNumber ? Color.clear : Color.black.opacity(0.55))
                }
            }
            .frame(width: showsTrackNumber ? 32 : 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 4))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(item.title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(isCurrent ? EncoreTheme.accent : .white)
                        .lineLimit(1)
                    if item.isExplicit {
                        Image(systemName: "e.square.fill").font(.system(size: 11)).foregroundStyle(EncoreTheme.tertiary)
                    }
                }
                if !item.subtitle.isEmpty {
                    LinkText(links: item.subtitle)
                }
            }
            Spacer(minLength: 6)
            if let duration = item.duration {
                Text(duration).font(.system(size: 13).monospacedDigit()).foregroundStyle(EncoreTheme.secondary)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: Self.height)
        .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Color.white.opacity(0.06) : .clear))
        .contentShape(Rectangle())
        .onTapGesture { app.open(item) }
        .onHover { hovering = $0 }
        .itemMenu(item)
    }
}

/// A Moods & genres button with its colour stripe.
struct MoodButton: View {
    @Environment(EncoreModel.self) private var app
    let item: MediaItem
    @State private var hovering = false

    var body: some View {
        Button { app.open(item.open, title: item.title) } label: {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(item.accent.map(EncoreTheme.color(argb:)) ?? EncoreTheme.accent)
                    .frame(width: 6)
                Text(item.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                Spacer(minLength: 0)
            }
            .frame(height: 46)
            .background(hovering ? EncoreTheme.raised : EncoreTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
