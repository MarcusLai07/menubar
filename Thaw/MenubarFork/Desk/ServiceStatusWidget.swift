//
//  ServiceStatusWidget.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import Observation
import SwiftUI

/// What the Service Status card shows.
@MainActor
@Observable
final class ServiceStatusBoard {
    struct Row: Identifiable {
        var service: StatusService
        var health: ServiceHealth = .unknown
        var description: String?
        var history: [ServiceHealth] = []

        var id: String {
            service.id
        }
    }

    var rows: [Row] = []
}

/// Service Status: whether the services you pick are up, read from their
/// public status pages every five minutes while the card can be seen. Each
/// row keeps a strip of its recent checks; clicking a row opens its page.
@MainActor
final class ServiceStatusWidget {
    static let interval: Duration = .seconds(300)
    static let defaultWidth: CGFloat = 320

    private let board = ServiceStatusBoard()
    private let look: DeskLook
    private let menu: () -> [NSMenuItem]
    private var panel: DeskPanel?
    private var task: Task<Void, Never>?
    private var lastCheck: ContinuousClock.Instant?
    /// The saved place the card was last put at, or saved from a drag.
    private var placedFrom: String?
    /// No cookies, cache or saved credentials: only the public pages.
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpAdditionalHeaders = ["User-Agent": "Menubar"]
        return URLSession(configuration: configuration)
    }()

    /// menu gives the entries every desktop widget shares.
    init(look: DeskLook, menu: @escaping () -> [NSMenuItem]) {
        self.look = look
        self.menu = menu
    }

    static func height(rows: Int) -> CGFloat {
        CGFloat(70 + max(rows, 1) * 24)
    }

    /// The card's size: what it was resized to, or as tall as its rows.
    static func size(rows: Int) -> CGSize {
        DeskDisplays.cardSize(.serviceStatus, fallback: CGSize(width: defaultWidth, height: height(rows: rows)))
    }

    /// Shows the card with services, keeping each one's history.
    func show(_ services: [StatusService], isMoving: Bool) {
        let old = Dictionary(uniqueKeysWithValues: board.rows.map { ($0.id, $0) })
        let changed = services.map(\.id) != board.rows.map(\.id)
        board.rows = services.map { old[$0.id] ?? ServiceStatusBoard.Row(service: $0) }
        let size = Self.size(rows: services.count)
        if let panel {
            // A taller or shorter card keeps its top-left corner at its place.
            place(force: panel.frame.size != size)
        } else {
            makePanel(size: size)
        }
        panel?.setMoving(isMoving)
        if changed {
            lastCheck = nil
            restart()
        }
    }

    func setMoving(_ moving: Bool) {
        panel?.setMoving(moving)
    }

    /// Puts the card at its saved place when that was changed somewhere
    /// else, such as Settings' map, or always with force, as after the
    /// displays change.
    func place(force: Bool) {
        guard let panel else { return }
        let stored = UserDefaults.standard.string(forKey: DeskCardKind.serviceStatus.placeKey)
        guard force || stored != placedFrom else { return }
        placedFrom = stored
        let size = Self.size(rows: board.rows.count)
        panel.setFrame(DeskDisplays.cardFrame(.serviceStatus, size: size))
    }

    func close() {
        task?.cancel()
        task = nil
        panel?.close()
        panel = nil
    }

    private func makePanel(size: CGSize) {
        placedFrom = UserDefaults.standard.string(forKey: DeskCardKind.serviceStatus.placeKey)
        let host = DeskHostingView(rootView: ServiceStatusView(board: board, look: look))
        // Fill the panel instead of pinning it to the content's height, so a drag
        // on the top or bottom edge resizes the card and its content reflows.
        host.sizingOptions = []
        host.contextMenu = { [weak self] in self?.contextMenu() }
        let panel = DeskPanel(
            frame: DeskDisplays.cardFrame(.serviceStatus, size: size),
            isMovable: true,
            content: host,
            editEdges: .all,
            minSize: DeskCardKind.serviceStatus.minSize,
            maxSize: DeskCardKind.serviceStatus.maxSize
        )
        panel.onVisibilityChange = { [weak self] _ in self?.restart() }
        panel.onMoved = { [weak self] frame in
            self?.placedFrom = DeskDisplays.saveCard(.serviceStatus, frame: frame)
        }
        panel.onResized = { [weak self] frame in
            DeskDisplays.saveCardSize(.serviceStatus, frame.size)
            self?.placedFrom = DeskDisplays.saveCard(.serviceStatus, frame: frame)
        }
        self.panel = panel
    }

    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(DeskMenu.item(String(localized: "Check Now"), symbol: "arrow.clockwise") { [weak self] in
            self?.lastCheck = nil
            self?.restart()
        })
        menu.addItem(.separator())
        for item in self.menu() {
            menu.addItem(item)
        }
        return menu
    }

    // MARK: Checking

    /// Checks while the card can be seen: at once when the last check is due,
    /// then every interval. A covered card stops checking.
    private func restart() {
        task?.cancel()
        task = nil
        guard let panel, panel.isVisible, !board.rows.isEmpty else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let wait = self?.timeUntilDue() else { return }
                if wait > .zero {
                    try? await Task.sleep(for: wait)
                }
                guard !Task.isCancelled else { return }
                await self?.check()
            }
        }
    }

    private func timeUntilDue() -> Duration {
        guard let lastCheck else { return .zero }
        return max(.zero, Self.interval - (ContinuousClock.now - lastCheck))
    }

    private func check() async {
        lastCheck = ContinuousClock.now
        let services = board.rows.map(\.service)
        let session = session
        let readings = await withTaskGroup(of: (String, ServiceStatusModel.Reading?).self) { group in
            for service in services {
                group.addTask { await (service.id, Self.fetch(service, session: session)) }
            }
            var readings: [String: ServiceStatusModel.Reading?] = [:]
            for await (id, reading) in group {
                readings[id] = reading
            }
            return readings
        }
        // The list may have changed while the pages were read; only rows still shown take a result.
        for index in board.rows.indices {
            guard let reading = readings[board.rows[index].id] else { continue }
            let health = reading?.health ?? .unknown
            board.rows[index].health = health
            board.rows[index].description = reading?.description
            board.rows[index].history = ServiceStatusModel.appending(health, to: board.rows[index].history)
        }
    }

    private nonisolated static func fetch(_ service: StatusService, session: URLSession) async -> ServiceStatusModel.Reading? {
        guard let url = service.feedURL,
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200
        else {
            return nil
        }
        return ServiceStatusModel.read(data, feed: service.feed)
    }
}

// MARK: - The card

struct ServiceStatusView: View {
    var board: ServiceStatusBoard
    var look: DeskLook

    private var summary: String {
        ServiceStatusModel.summary(board.rows.map(\.health))
    }

    private var worst: ServiceHealth {
        board.rows.map(\.health).max() ?? .unknown
    }

    var body: some View {
        DeskCard(title: String(localized: "Service Status"), symbol: "server.rack", badge: summary, badgeColor: DeskColors.color(worst), look: look) {
            // A card resized shorter than its services scrolls through them.
            ScrollView(.vertical) {
                VStack(spacing: 6) {
                    ForEach(board.rows) { row in
                        ServiceStatusRow(row: row)
                    }
                }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

private struct ServiceStatusRow: View {
    var row: ServiceStatusBoard.Row

    var body: some View {
        Button {
            if let page = row.service.page {
                NSWorkspace.shared.open(page)
            }
        } label: {
            HStack(spacing: 10) {
                Text(row.service.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .frame(width: 92, alignment: .leading)
                ServiceHistoryStrip(history: row.history)
                    .frame(height: 14)
                Text(row.health.label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DeskColors.color(row.health))
                    .lineLimit(1)
                    .frame(width: 78, alignment: .trailing)
            }
            .frame(height: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(row.description ?? row.service.name)
    }
}

/// A service's recent checks, newest on the right: a short mark while it's
/// fine, taller and coloured while it isn't.
private struct ServiceHistoryStrip: View {
    var history: [ServiceHealth]

    var body: some View {
        Canvas { context, size in
            let slots = ServiceStatusModel.historyLength
            let step = size.width / CGFloat(slots)
            let barWidth = max(1.5, step * 0.45)
            let midY = size.height / 2
            context.fill(Path(CGRect(x: 0, y: midY - 0.25, width: size.width, height: 0.5)), with: .color(.secondary.opacity(0.35)))
            for (offset, health) in history.enumerated() {
                let x = CGFloat(slots - history.count + offset) * step + (step - barWidth) / 2
                let height: CGFloat = switch health {
                case .unknown: 1.5
                case .operational: 4
                case .maintenance, .degraded: size.height * 0.7
                case .outage: size.height
                }
                let rect = CGRect(x: x, y: midY - height / 2, width: barWidth, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .color(DeskColors.color(health)))
            }
        }
    }
}
