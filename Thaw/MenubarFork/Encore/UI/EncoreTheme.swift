//
//  EncoreTheme.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import ImageIO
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

/// Downloads artwork at the size it's drawn and keeps recent copies, so
/// scrolling back doesn't fetch it again. What it keeps is capped by decoded
/// size: a 40-point row holds a 128-pixel copy, not a 544-pixel one.
@MainActor
final class ImageStore {
    static let shared = ImageStore()
    /// The pixel sizes artwork is fetched at, so nearby sizes share a copy.
    private static let sides = [64, 128, 256, 384, 544, 720, 1080]
    private let memory = NSCache<NSURL, CGImage>()
    private var inflight: [URL: Task<CGImage?, Never>] = [:]
    private let session: URLSession

    private init() {
        memory.totalCostLimit = 32 << 20
        let config = URLSessionConfiguration.default
        // The decoded copies above are the memory cache; downloads stay on disk.
        config.urlCache = URLCache(memoryCapacity: 0, diskCapacity: 200 << 20)
        config.requestCachePolicy = .returnCacheDataElseLoad
        session = URLSession(configuration: config)
    }

    /// The copy of `url` to fetch for artwork drawn `pixels` across.
    static func sized(_ url: URL, pixels: CGFloat) -> (url: URL, side: Int) {
        let side = sides.first { CGFloat($0) >= pixels } ?? sides[sides.count - 1]
        return (ItemParser.resized(url, to: side), side)
    }

    func cached(_ url: URL) -> CGImage? {
        memory.object(forKey: url as NSURL)
    }

    func image(for url: URL, side: Int) async -> CGImage? {
        if let hit = cached(url) { return hit }
        if let running = inflight[url] { return await running.value }
        let session = self.session
        let task = Task<CGImage?, Never> {
            guard let (data, _) = try? await session.data(from: url) else { return nil }
            return await Task.detached(priority: .utility) { Self.decode(data, side: side) }.value
        }
        inflight[url] = task
        let image = await task.value
        inflight[url] = nil
        if let image { memory.setObject(image, forKey: url as NSURL, cost: image.bytesPerRow * image.height) }
        return image
    }

    /// Decodes straight to at most `side` pixels, without the full-size picture.
    private nonisolated static func decode(_ data: Data, side: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

struct RemoteImage: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    @Environment(\.displayScale) private var scale
    @State private var extent: CGFloat = 0
    @State private var image: CGImage?

    /// The copy to fetch for the size this is drawn at, once it's laid out.
    private var source: (url: URL, side: Int)? {
        guard let url, extent > 0 else { return nil }
        return ImageStore.sized(url, pixels: extent * scale)
    }

    var body: some View {
        let source = source
        ZStack {
            Rectangle().fill(EncoreTheme.raised)
            if let shown = image ?? source.flatMap({ ImageStore.shared.cached($0.url) }) {
                Image(decorative: shown, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            }
        }
        .clipped()
        // On screen, so Encore's zoom (WidgetRoot.contentScale) counts too.
        .onGeometryChange(for: CGFloat.self) { proxy in
            let drawn = proxy.frame(in: .global).size
            return max(drawn.width, drawn.height)
        } action: { extent = $0 }
        .task(id: source?.url) {
            guard let source else { image = nil; return }
            image = await ImageStore.shared.image(for: source.url, side: source.side)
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
