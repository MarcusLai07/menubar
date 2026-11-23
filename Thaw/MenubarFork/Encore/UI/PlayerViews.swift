//
//  PlayerViews.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import SwiftUI

/// The bar at the bottom of the widget while something is playing.
struct MiniPlayer: View {
    @Environment(EncoreModel.self) private var app

    var body: some View {
        let player = app.player
        if let track = player.track {
            VStack(spacing: 0) {
                ProgressLine()
                HStack(spacing: 12) {
                    Button { withAnimation(.snappy) { app.showsNowPlaying = true } } label: {
                        HStack(spacing: 12) {
                            RemoteImage(url: player.artwork)
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(track.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                    if player.isAd { AdBadge() }
                                }
                                Text(track.byline).font(.system(size: 12)).foregroundStyle(EncoreTheme.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Show Now Playing")

                    TransportButtons(size: 18)
                    VolumeSlider(compact: true)
                }
                .padding(.horizontal, 14)
                .frame(height: 64)
            }
            .background(EncoreTheme.surface)
        }
    }
}

struct AdBadge: View {
    var body: some View {
        Text("Ad")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.black)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 3).fill(Color.yellow))
    }
}

/// Previous, play/pause, next.
struct TransportButtons: View {
    @Environment(EncoreModel.self) private var app
    var size: CGFloat
    var large = false

    var body: some View {
        let player = app.player
        HStack(spacing: large ? 28 : 16) {
            IconButton(systemImage: "backward.fill", size: size) { player.previous() }
            Button { player.togglePlay() } label: {
                ZStack {
                    if large { Circle().fill(.white) }
                    if player.isStarting, !player.isPlaying {
                        ProgressView().controlSize(.small).tint(large ? .black : .white)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: large ? size * 1.1 : size * 1.25))
                            .foregroundStyle(large ? Color.black : Color.white)
                    }
                }
                .frame(width: large ? size * 3 : size * 1.8, height: large ? size * 3 : size * 1.8)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(player.isPlaying ? "Pause (Space)" : "Play (Space)")
            IconButton(systemImage: "forward.fill", size: size) { player.next() }
        }
    }
}

struct IconButton: View {
    let systemImage: String
    var size: CGFloat = 16
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size))
                .foregroundStyle(hovering ? .white : EncoreTheme.secondary)
                .frame(width: size * 1.9, height: size * 1.9)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// A thin red line across the top of the mini player.
struct ProgressLine: View {
    @Environment(EncoreModel.self) private var app

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            GeometryReader { proxy in
                let player = app.player
                let fraction = player.duration > 0 ? player.position(at: context.date) / player.duration : 0
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.white.opacity(0.12))
                    Rectangle().fill(player.isAd ? Color.yellow : EncoreTheme.accent)
                        .frame(width: proxy.size.width * min(max(fraction, 0), 1))
                }
            }
        }
        .frame(height: 2)
    }
}

/// A draggable progress bar with times, for Now Playing.
struct Scrubber: View {
    @Environment(EncoreModel.self) private var app
    @State private var dragFraction: Double?

    var body: some View {
        let player = app.player
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let position = player.position(at: context.date)
            let fraction = dragFraction ?? (player.duration > 0 ? position / player.duration : 0)
            VStack(spacing: 6) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18)).frame(height: 4)
                        Capsule().fill(player.isAd ? Color.yellow : EncoreTheme.accent)
                            .frame(width: proxy.size.width * min(max(fraction, 0), 1), height: 4)
                        Circle().fill(.white).frame(width: 12, height: 12)
                            .offset(x: proxy.size.width * min(max(fraction, 0), 1) - 6)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard !player.isAd else { return }
                                dragFraction = min(max(value.location.x / proxy.size.width, 0), 1)
                            }
                            .onEnded { _ in
                                if let dragFraction, player.duration > 0 { player.seek(to: dragFraction * player.duration) }
                                dragFraction = nil
                            }
                    )
                }
                .frame(height: 14)
                HStack {
                    Text(EncoreTheme.time(dragFraction.map { $0 * player.duration } ?? position))
                    Spacer()
                    Text(EncoreTheme.time(player.duration))
                }
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(EncoreTheme.secondary)
            }
        }
    }
}

/// The big view: artwork, clear title and byline, controls, Up next and
/// lyrics, arranged by NowPlayingLayout for the room the window gives it.
struct NowPlayingView: View {
    @Environment(EncoreModel.self) private var app

    enum Pane: String, CaseIterable, Identifiable {
        case upNext = "Up next", lyrics = "Lyrics"
        var id: String { rawValue }
    }

    @State private var pane: Pane = .upNext

    var body: some View {
        GeometryReader { proxy in
            let layout = NowPlayingLayout.fitting(proxy.size)
            Group {
                if layout.isBeside {
                    HStack(alignment: .top, spacing: 24) {
                        song(layout)
                            .frame(width: layout.songWidth)
                        panes
                    }
                } else {
                    VStack(spacing: NowPlayingLayout.gap) {
                        song(layout)
                        panes
                    }
                }
            }
            .padding(NowPlayingLayout.padding)
        }
        .background(EncoreTheme.background)
    }

    @ViewBuilder
    private func song(_ layout: NowPlayingLayout) -> some View {
        if let cover = layout.cover {
            largeSong(cover: cover)
        } else {
            compactSong
        }
    }

    private var closeButton: some View {
        IconButton(systemImage: "chevron.down", size: 15) { withAnimation(.snappy) { app.showsNowPlaying = false } }
            .help("Close Now Playing")
    }

    /// The big cover over a centred title, with the controls under it.
    @ViewBuilder
    private func largeSong(cover: CGFloat) -> some View {
        let player = app.player
        VStack(spacing: 14) {
            HStack {
                closeButton
                Spacer()
            }
            if let track = player.track {
                RemoteImage(url: player.artwork)
                    .frame(width: cover, height: cover)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .shadow(color: .black.opacity(0.6), radius: 24, y: 10)

                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        Text(track.title)
                            .font(.system(size: 24, weight: .bold))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .textSelection(.enabled)
                        if player.isAd { AdBadge() }
                    }
                    byline(track, size: 15, lineLimit: 2)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)

                Scrubber()
                TransportButtons(size: 20, large: true)
                VolumeSlider()
            } else {
                MessageView(systemImage: "music.note", title: "Nothing playing", detail: "Pick a song from Home or search.")
            }
        }
    }

    /// A small cover beside the title, then the scrubber, then the buttons
    /// and the volume on one line, so Up next and Lyrics keep the room.
    private var compactSong: some View {
        let player = app.player
        return VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                if let track = player.track {
                    RemoteImage(url: player.artwork)
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(track.title)
                                .font(.system(size: 17, weight: .bold))
                                .lineLimit(2)
                                .textSelection(.enabled)
                            if player.isAd { AdBadge() }
                        }
                        byline(track, size: 13, lineLimit: 1)
                    }
                    .frame(minHeight: 64)
                } else {
                    Text("Nothing playing")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(EncoreTheme.secondary)
                }
                Spacer(minLength: 0)
                closeButton
            }
            if player.track != nil {
                Scrubber()
                HStack(spacing: 16) {
                    TransportButtons(size: 15, large: true)
                    Spacer(minLength: 0)
                    VolumeSlider()
                        .frame(minWidth: 110, maxWidth: 200)
                }
            }
        }
    }

    /// The byline, with artist and album links when Up next has them.
    @ViewBuilder
    private func byline(_ track: PlayerService.Track, size: CGFloat, lineLimit: Int) -> some View {
        if let links = currentByline, !links.isEmpty {
            LinkText(links: links, font: .system(size: size), lineLimit: lineLimit)
        } else {
            Text(track.byline)
                .font(.system(size: size))
                .foregroundStyle(EncoreTheme.secondary)
                .lineLimit(lineLimit)
                .textSelection(.enabled)
        }
    }

    /// The byline with artist and album links, from the matching Up next entry.
    private var currentByline: [EncoreLink]? {
        guard let videoId = app.player.track?.videoId else { return nil }
        return app.player.upNext?.queue.first { $0.videoId == videoId }?.byline
    }

    private var panes: some View {
        VStack(spacing: 12) {
            SegmentBar(values: Pane.allCases, title: \.rawValue, selection: $pane)
                .padding(.horizontal, -20)
                .padding(.top, -14)
            switch pane {
            case .upNext: UpNextList()
            case .lyrics: LyricsPane()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The volume: a slider between a quiet and a loud speaker, or, compact for
/// the mini player's bar, a speaker that shows the level beside a short slider.
struct VolumeSlider: View {
    @Environment(EncoreModel.self) private var app
    var compact = false

    var body: some View {
        let level = Binding(get: { app.player.volume }, set: { app.player.setVolume($0) })
        if compact {
            HStack(spacing: 6) {
                Image(systemName: Self.symbol(for: app.player.volume))
                    .font(.system(size: 12))
                    .foregroundStyle(EncoreTheme.secondary)
                    .frame(width: 20, alignment: .leading)
                Slider(value: level, in: 0 ... 1)
                    .controlSize(.small)
                    .tint(.white)
                    .frame(width: 76)
            }
            .help("Volume")
        } else {
            HStack(spacing: 8) {
                Image(systemName: "speaker.fill").font(.system(size: 11)).foregroundStyle(EncoreTheme.secondary)
                Slider(value: level, in: 0 ... 1)
                    .controlSize(.small)
                    .tint(.white)
                Image(systemName: "speaker.wave.3.fill").font(.system(size: 11)).foregroundStyle(EncoreTheme.secondary)
            }
            .frame(maxWidth: 260)
        }
    }

    /// The speaker for a volume from 0 to 1: struck through when silent, then one to three waves.
    static func symbol(for volume: Double) -> String {
        switch volume {
        case ..<0.005: "speaker.slash.fill"
        case ..<0.34: "speaker.wave.1.fill"
        case ..<0.67: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }
}

struct UpNextList: View {
    @Environment(EncoreModel.self) private var app

    var body: some View {
        let player = app.player
        if let queue = player.upNext?.queue, !queue.isEmpty {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(queue) { item in
                            QueueRow(item: item, isCurrent: item.videoId == player.track?.videoId)
                                .id(item.id)
                        }
                        if player.upNext?.continuation != nil {
                            ProgressView().controlSize(.small).padding()
                                .onAppear { Task { await player.loadMoreUpNext() } }
                        }
                    }
                }
                .onAppear { scrollToCurrent(reader, queue: queue) }
                .onChange(of: player.track?.videoId) { scrollToCurrent(reader, queue: queue) }
            }
        } else if let error = player.upNextError {
            MessageView(systemImage: "list.bullet", title: "Couldn't load Up next", detail: error)
        } else if player.track == nil {
            Spacer()
        } else {
            ProgressView().controlSize(.small).frame(maxHeight: .infinity)
        }
    }

    private func scrollToCurrent(_ reader: ScrollViewProxy, queue: [QueueItem]) {
        guard let current = queue.first(where: { $0.videoId == app.player.track?.videoId }) else { return }
        withAnimation { reader.scrollTo(current.id, anchor: .top) }
    }
}

struct QueueRow: View {
    @Environment(EncoreModel.self) private var app
    let item: QueueItem
    let isCurrent: Bool
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RemoteImage(url: item.thumbnail).frame(width: 40, height: 40)
                if isCurrent {
                    Image(systemName: app.player.isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                        .font(.system(size: 12))
                        .frame(width: 40, height: 40)
                        .background(Color.black.opacity(0.55))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isCurrent ? EncoreTheme.accent : .white)
                    .lineLimit(1)
                Text(item.bylineText).font(.system(size: 12)).foregroundStyle(EncoreTheme.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let duration = item.duration {
                Text(duration).font(.system(size: 12).monospacedDigit()).foregroundStyle(EncoreTheme.secondary)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 54)
        .background(RoundedRectangle(cornerRadius: 6).fill(isCurrent ? Color.white.opacity(0.08) : hovering ? Color.white.opacity(0.05) : .clear))
        .contentShape(Rectangle())
        .onTapGesture { if !isCurrent { app.player.jump(to: item) } }
        .onHover { hovering = $0 }
    }
}

struct LyricsPane: View {
    @Environment(EncoreModel.self) private var app

    var body: some View {
        let player = app.player
        Group {
            switch player.lyricsState {
            case .loaded:
                if let lyrics = player.lyrics {
                    if lyrics.isTimed { TimedLyrics(lyrics: lyrics) } else { PlainLyrics(lyrics: lyrics) }
                }
            case .unavailable:
                MessageView(systemImage: "text.quote", title: "No lyrics for this song")
            case let .failed(message):
                MessageView(systemImage: "text.quote", title: "Couldn't load lyrics", detail: message,
                            actionTitle: "Try Again") { Task { await player.loadLyrics() } }
            case .idle, .loading:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: player.track?.videoId) { await player.loadLyrics() }
    }
}

private struct PlainLyrics: View {
    let lyrics: Lyrics

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { _, line in
                    Text(line.text.isEmpty ? " " : line.text)
                        .font(.system(size: 16, weight: .medium))
                        .textSelection(.enabled)
                }
                if let source = lyrics.source {
                    Text(source).font(.system(size: 11)).foregroundStyle(EncoreTheme.tertiary).padding(.top, 12)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        }
    }
}

private struct TimedLyrics: View {
    @Environment(EncoreModel.self) private var app
    let lyrics: Lyrics

    var body: some View {
        let player = app.player
        ScrollViewReader { reader in
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                let nowMs = Int(player.position(at: context.date) * 1000)
                let current = lyrics.lines.lastIndex { ($0.startMs ?? .max) <= nowMs }
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                            Text(line.text.isEmpty ? "♪" : line.text)
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(index == current ? Color.white : EncoreTheme.tertiary)
                                .id(index)
                                .onTapGesture { if let start = line.startMs { player.seek(to: Double(start) / 1000) } }
                        }
                        if let source = lyrics.source {
                            Text(source).font(.system(size: 11)).foregroundStyle(EncoreTheme.tertiary).padding(.top, 12)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                }
                .onChange(of: current) { _, line in
                    if let line { withAnimation(.easeOut(duration: 0.3)) { reader.scrollTo(line, anchor: .center) } }
                }
            }
        }
    }
}
