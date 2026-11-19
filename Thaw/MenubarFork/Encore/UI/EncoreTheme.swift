//
//  EncoreTheme.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import SwiftUI

/// YouTube Music's web look: near-black page, dark grey surfaces, white and
/// grey text, pill chips, red progress.
enum EncoreTheme {
    static let background = Color(red: 0.012, green: 0.012, blue: 0.012)
    static let surface = Color(white: 0.129)
    static let raised = Color(white: 0.18)
    static let chip = Color.white.opacity(0.1)
    static let chipHover = Color.white.opacity(0.2)
    static let secondary = Color.white.opacity(0.7)
    static let tertiary = Color.white.opacity(0.5)
    static let hairline = Color.white.opacity(0.08)
    static let accent = Color(red: 1, green: 0, blue: 0.2)
    static let corner: CGFloat = 16

    static func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600, minutes = (total % 3600) / 60, secs = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }

    /// A mood button's stripe colour, which YouTube sends as ARGB.
    static func color(argb: UInt32) -> Color {
        Color(
            red: Double((argb >> 16) & 0xFF) / 255,
            green: Double((argb >> 8) & 0xFF) / 255,
            blue: Double(argb & 0xFF) / 255
        )
    }
}

/// Downloads and keeps artwork, so scrolling back doesn't fetch it again.
@MainActor
final class ImageStore {
    static let shared = ImageStore()
    private let memory = NSCache<NSURL, NSImage>()
    private var inflight: [URL: Task<NSImage?, Never>] = [:]
    private let session: URLSession

    private init() {
        memory.countLimit = 400
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 200 << 20)
        config.requestCachePolicy = .returnCacheDataElseLoad
        session = URLSession(configuration: config)
    }

    func cached(_ url: URL?) -> NSImage? {
        url.flatMap { memory.object(forKey: $0 as NSURL) }
    }

    func image(for url: URL) async -> NSImage? {
        if let hit = memory.object(forKey: url as NSURL) { return hit }
        if let running = inflight[url] { return await running.value }
        let session = self.session
        let task = Task<NSImage?, Never> {
            guard let (data, _) = try? await session.data(from: url) else { return nil }
            return await Task.detached(priority: .utility) { NSImage(data: data) }.value
        }
        inflight[url] = task
        let image = await task.value
        inflight[url] = nil
        if let image { memory.setObject(image, forKey: url as NSURL) }
        return image
    }
}

struct RemoteImage: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Rectangle().fill(EncoreTheme.raised)
            if let shown = image ?? ImageStore.shared.cached(url) {
                Image(nsImage: shown)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            }
        }
        .clipped()
        .task(id: url) {
            guard let url else { image = nil; return }
            image = await ImageStore.shared.image(for: url)
        }
    }
}

/// White text that underlines on hover, for artist and album links.
struct LinkText: View {
    @Environment(EncoreModel.self) private var app
    let links: [EncoreLink]
    var font: Font = .system(size: 13)
    var color: Color = EncoreTheme.secondary
    var lineLimit = 1

    var body: some View {
        Text(links.map(\.text).joined())
            .font(font)
            .foregroundStyle(color)
            .lineLimit(lineLimit)
            .overlay(alignment: .leading) {
                // Taps on the line open its first link (the artist, usually).
                if let target = links.first(where: { $0.endpoint?.kind == .browse }) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { app.open(target.endpoint, title: target.text) }
                        .help("Open \(target.text)")
                }
            }
    }
}

struct PillButton: View {
    let title: String
    var systemImage: String?
    var prominent = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .foregroundStyle(prominent ? Color.black : Color.white)
            .background(
                Capsule().fill(prominent ? Color.white.opacity(hovering ? 0.85 : 1) : (hovering ? EncoreTheme.chipHover : EncoreTheme.chip))
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct ChipRow: View {
    let chips: [Chip]
    let select: (Chip) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(chips) { chip in
                    Button { select(chip) } label: {
                        Text(chip.title)
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .foregroundStyle(chip.isSelected ? Color.black : Color.white)
                            .background(RoundedRectangle(cornerRadius: 8).fill(chip.isSelected ? Color.white : EncoreTheme.chip))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct MessageView: View {
    let systemImage: String
    let title: String
    var detail: String?
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage).font(.system(size: 28)).foregroundStyle(EncoreTheme.tertiary)
            Text(title).font(.system(size: 15, weight: .semibold))
            if let detail {
                Text(detail).font(.system(size: 13)).foregroundStyle(EncoreTheme.secondary).multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                PillButton(title: actionTitle, prominent: true, action: action).padding(.top, 4)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
