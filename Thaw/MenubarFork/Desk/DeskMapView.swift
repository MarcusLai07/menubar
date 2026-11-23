//
//  DeskMapView.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import ImageIO
import SwiftUI

/// One desktop widget as the map shows it.
struct DeskMapItem: Identifiable {
    enum Kind: Equatable {
        case card(DeskCardKind)
        case timeline
        case visualizer(MenubarVisualizerDeskWidget)
        /// Not a widget on the desktop: a marker for a display the Aurora fills.
        case aurora(String)
    }

    var kind: Kind
    var title: String
    var symbol: String
    var color: Color
    /// Where it is, in global points.
    var frame: CGRect

    var id: String {
        switch kind {
        case let .card(card): "card.\(card.rawValue)"
        case .timeline: "timeline"
        case let .visualizer(widget): "visualizer.\(widget.rawValue)"
        case let .aurora(display): "aurora.\(display)"
        }
    }

    /// The widget, for Settings' selection.
    var widget: DeskWidgetID {
        switch kind {
        case .card(.serviceStatus): .serviceStatus
        case .card(.connection): .connection
        case .card(.encore): .encore
        case .timeline: .timeline
        case .visualizer(.bars): .bars
        case .visualizer(.ring): .ring
        case .visualizer(.wave): .wave
        case .aurora: .aurora
        }
    }
}

/// Settings' map of the desktop widgets: every connected display, arranged
/// as in System Settings › Displays, with its wallpaper, menu bar and Dock,
/// and each widget that's on. Clicking a widget picks it to set up below;
/// dragging it moves it on the desktop.
struct DeskMapView: View {
    var desk: MenubarDesk
    var visualizer: MenubarVisualizer
    @Binding var selection: DeskWidgetID

    // Read from the app's settings, which the main app and drags on the
    // desktop also change, so the map follows them.
    @AppStorage(DeskCardKind.serviceStatus.placeKey) private var statusPlace: String?
    @AppStorage(DeskCardKind.connection.placeKey) private var connectionPlace: String?
    @AppStorage(DeskCardKind.encore.placeKey) private var encorePlace: String?
    @AppStorage(MenubarDesk.servicesKey) private var services: String?
    @AppStorage(MenubarDesk.timelineDisplayKey) private var timelineDisplay: String?
    @AppStorage(MenubarDesk.timelineEdgeKey) private var timelineEdge: String?
    @AppStorage(MenubarVisualizer.placesKey) private var visualizerPlaces: Data?

    @State private var displays = DeskDisplays.current()
    @State private var wallpapers: [String: NSImage] = [:]
    @State private var dragging: String?
    @State private var translation: CGSize = .zero
    /// Ticks each second, so places the Visualizer's helper saves show up.
    @State private var tick = 0

    static let height: CGFloat = 320
    private static let space = "deskMap"

    var body: some View {
        GeometryReader { proxy in
            let layout = DeskMapLayout(displays: displays.map(\.frame), fitting: proxy.size)
            ZStack(alignment: .topLeading) {
                ForEach(displays) { display in
                    DeskMapDisplay(display: display, wallpaper: wallpapers[display.id], layout: layout)
                }
                ForEach(items) { item in
                    itemView(item, layout: layout)
                }
            }
            .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
            // Drags are measured here, so the widget moving under the pointer doesn't move the measure.
            .coordinateSpace(.named(Self.space))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: Self.height)
        .task(id: displays.map(\.id)) {
            wallpapers = await DeskWallpapers.thumbnails(for: displays.map(\.id))
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                tick &+= 1
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            displays = DeskDisplays.current()
        }
    }

    // MARK: Items

    private var items: [DeskMapItem] {
        _ = tick
        var items: [DeskMapItem] = []
        // First, so the widgets on the same display are drawn over it.
        if visualizer.isAuroraOnDesktop || visualizer.isAwayScreenOn || visualizer.isOnLockScreen {
            for display in DeskPlacement.auroraDisplays(visualizer.auroraDisplays, in: displays) {
                let frame = DeskPlacement.auroraFrame(in: display)
                items.append(DeskMapItem(kind: .aurora(display.id), title: String(localized: "Aurora"), symbol: "sparkles", color: .indigo, frame: frame))
            }
        }
        if desk.showsTimeline, let display = DeskPlacement.timelineDisplay(timelineDisplay, in: displays) {
            let edge = timelineEdge.flatMap(TimelineEdge.init(rawValue:)) ?? .left
            let frame = DeskPlacement.edgeFrame(edge, width: desk.timelineWidth, in: display.visibleFrame)
            items.append(DeskMapItem(kind: .timeline, title: String(localized: "Timeline"), symbol: "calendar.day.timeline.left", color: .orange, frame: frame))
        }
        for widget in MenubarVisualizerDeskWidget.allCases where visualizer.desktopWidgets.contains(widget) {
            let frame = DeskVisualizerPlaces.frame(widget, displays: displays)
            items.append(DeskMapItem(kind: .visualizer(widget), title: widget.title, symbol: "waveform", color: .purple, frame: frame))
        }
        if desk.showsEncore {
            let frame = DeskPlacement.cardFrame(.encore, place: encorePlace, legacy: legacy(.encore), size: EncoreWidget.size, displays: displays)
            items.append(DeskMapItem(kind: .card(.encore), title: String(localized: "YouTube Music"), symbol: "music.note", color: .pink, frame: frame))
        }
        if desk.showsServiceStatus {
            let size = ServiceStatusWidget.size(rows: ServiceStatusModel.services(from: services).count)
            let frame = DeskPlacement.cardFrame(.serviceStatus, place: statusPlace, legacy: legacy(.serviceStatus), size: size, displays: displays)
            items.append(DeskMapItem(kind: .card(.serviceStatus), title: String(localized: "Service Status"), symbol: "server.rack", color: .blue, frame: frame))
        }
        if desk.showsConnection {
            let frame = DeskPlacement.cardFrame(.connection, place: connectionPlace, legacy: legacy(.connection), size: ConnectionCheckWidget.size, displays: displays)
            items.append(DeskMapItem(kind: .card(.connection), title: String(localized: "Connection"), symbol: "network", color: .teal, frame: frame))
        }
        return items
    }

    private func legacy(_ kind: DeskCardKind) -> String? {
        UserDefaults.standard.string(forKey: kind.legacyPlaceKey)
    }

    private func itemView(_ item: DeskMapItem, layout: DeskMapLayout) -> some View {
        let rect = layout.mapRect(item.frame)
        let isDragged = dragging == item.id
        return DeskMapWidget(item: item, size: rect.size, isDragged: isDragged, isSelected: selection == item.widget)
            .offset(x: rect.minX + (isDragged ? translation.width : 0), y: rect.minY + (isDragged ? translation.height : 0))
            .zIndex(isDragged ? 1 : 0)
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        dragging = item.id
                        selection = item.widget
                        translation = value.translation
                    }
                    .onEnded { value in
                        drop(item, at: CGPoint(x: rect.minX + value.translation.width, y: rect.minY + value.translation.height), size: rect.size, layout: layout)
                        dragging = nil
                        translation = .zero
                    }
            )
            .onTapGesture { selection = item.widget }
            .help(help(for: item.kind))
    }

    private func help(for kind: DeskMapItem.Kind) -> String {
        switch kind {
        case .timeline: String(localized: "Click to set up, or drag to another display or edge")
        case .aurora: String(localized: "Click to set up, or drag to the display the Aurora should fill")
        case .card, .visualizer: String(localized: "Click to set up, or drag to move")
        }
    }

    /// Saves where item was dropped, with its top-left corner at topLeft on the map.
    private func drop(_ item: DeskMapItem, at topLeft: CGPoint, size: CGSize, layout: DeskMapLayout) {
        let moved = layout.globalRect(topLeft: topLeft, size: item.frame.size)
        switch item.kind {
        case let .aurora(source):
            guard let display = DeskPlacement.display(for: moved, in: displays) else { return }
            visualizer.auroraDisplays = MenubarAuroraDisplays.moving(
                from: source, to: display.id, in: visualizer.auroraDisplays, main: displays.first?.id
            )
        case .timeline:
            let center = layout.globalPoint(CGPoint(x: topLeft.x + size.width / 2, y: topLeft.y + size.height / 2))
            guard let target = DeskPlacement.timelineDrop(at: center, displays: displays) else { return }
            desk.timelineDisplay = target.display
            desk.timelineEdge = target.edge
        case let .card(kind):
            dropCard(kind, at: moved)
        case let .visualizer(widget):
            guard let display = DeskPlacement.display(for: moved, in: displays) else { return }
            MenubarVisualizer.requestPlace(widget, frame: DeskPlacement.clamp(moved, into: display.visibleFrame))
        }
    }

    /// Saves a card's new place, kept inside the display it was dropped on.
    private func dropCard(_ kind: DeskCardKind, at moved: CGRect) {
        guard let display = DeskPlacement.display(for: moved, in: displays),
              let place = DeskPlacement.place(of: DeskPlacement.clamp(moved, into: display.visibleFrame), displays: [display])
        else {
            return
        }
        switch kind {
        case .serviceStatus: statusPlace = place.stored
        case .connection: connectionPlace = place.stored
        case .encore: encorePlace = place.stored
        }
    }
}

/// One display on the map: its wallpaper, the menu bar and Dock shaded, and its name.
private struct DeskMapDisplay: View {
    var display: DeskDisplay
    var wallpaper: NSImage?
    var layout: DeskMapLayout

    var body: some View {
        let rect = layout.mapRect(display.frame)
        let visible = layout.mapRect(display.visibleFrame)
        ZStack(alignment: .topLeading) {
            Group {
                if let wallpaper {
                    Image(nsImage: wallpaper).resizable().scaledToFill()
                } else {
                    LinearGradient(colors: [.indigo.opacity(0.7), .purple.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .frame(width: rect.width, height: rect.height)
            .clipped()
            // The parts widgets can't use: the menu bar and the Dock.
            Path { path in
                path.addRect(CGRect(origin: .zero, size: rect.size))
                path.addRect(visible.offsetBy(dx: -rect.minX, dy: -rect.minY))
            }
            .fill(.black.opacity(0.45), style: FillStyle(eoFill: true))
            Text(display.name)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.black.opacity(0.5), in: Capsule())
                .padding(6)
                // Bottom centre: the widgets start at the corners and edges.
                .frame(width: rect.width, height: rect.height, alignment: .bottom)
        }
        .frame(width: rect.width, height: rect.height)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white.opacity(0.35)))
        .offset(x: rect.minX, y: rect.minY)
    }
}

/// A widget on the map: a tinted box with its symbol, and its name when it fits.
private struct DeskMapWidget: View {
    var item: DeskMapItem
    var size: CGSize
    var isDragged: Bool
    var isSelected: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(item.color.opacity(isDragged ? 0.95 : 0.8))
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(.white.opacity(isDragged || isSelected ? 1 : 0.7), lineWidth: isDragged || isSelected ? 2 : 1)
            // The name when it fits whole, else just the symbol.
            ViewThatFits(in: .horizontal) {
                Label(item.title, systemImage: item.symbol)
                    .labelStyle(.titleAndIcon)
                    .fixedSize()
                Image(systemName: item.symbol)
            }
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 3)
        }
        .frame(width: max(size.width, 8), height: max(size.height, 8))
        // The one being set up below wears an accent ring outside its edge.
        .padding(isSelected ? 2 : 0)
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
            }
        }
        .padding(isSelected ? -2 : 0)
        .shadow(color: .black.opacity(isDragged ? 0.5 : 0.25), radius: isDragged ? 4 : 1.5)
        .contentShape(Rectangle())
    }
}

/// Small pictures of each display's wallpaper, made off the main thread.
enum DeskWallpapers {
    static func thumbnails(for displays: [String]) async -> [String: NSImage] {
        let urls: [(String, URL)] = await MainActor.run {
            NSScreen.screens.compactMap { screen in
                guard let id = MacDesktops.displayIdentifier(of: screen), displays.contains(id),
                      let url = NSWorkspace.shared.desktopImageURL(for: screen)
                else {
                    return nil
                }
                return (id, url)
            }
        }
        let pictures = await Task.detached(priority: .utility) {
            var pictures: [String: CGImage] = [:]
            for (id, url) in urls {
                if let picture = thumbnail(url) {
                    pictures[id] = picture
                }
            }
            return pictures
        }.value
        return pictures.mapValues { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
    }

    /// A picture no wider than 640 pixels. A folder of wallpapers, or a
    /// moving one that isn't a picture, gives nothing, and the map draws a gradient.
    nonisolated static func thumbnail(_ url: URL) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 640,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
