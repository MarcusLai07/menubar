//
//  ConnectionCheckWidget.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import Network
import Observation
import SwiftUI

/// What the Connection card shows.
@MainActor
@Observable
final class ConnectionBoard {
    var reading: ConnectionReading?
    var isChecking = false
}

/// Connection: is it you or the internet? Times a ping to the router, a
/// question to the DNS server and a fetch of Apple's test page every 30
/// seconds while the card can be seen, every two minutes once it has been
/// online for a while, and at once when the network changes. Clicking the
/// card checks again.
@MainActor
final class ConnectionCheckWidget {
    static let defaultSize = CGSize(width: 340, height: 212)

    /// The card's size: what it was resized to, or its default.
    static var size: CGSize {
        DeskDisplays.cardSize(.connection, fallback: defaultSize)
    }

    private let board = ConnectionBoard()
    private let look: DeskLook
    private let menu: () -> [NSMenuItem]
    private let card = DeskCardHost(.connection)
    private lazy var poller = DeskPoller(every: { [weak self] in
        ConnectionCheckModel.interval(afterGoodRounds: self?.goodRounds ?? 0)
    }, check: { [weak self] in await self?.check() })
    private var pathMonitor: NWPathMonitor?
    /// The monitor reports the network it starts on; only later changes count.
    private var sawFirstPath = false
    /// The check waiting for a network change to settle. A burst of changes,
    /// as on wake, waits for the last.
    private var settling: Task<Void, Never>?
    /// Rounds in a row that found the Mac online, which slow the checks down.
    private var goodRounds = 0

    init(look: DeskLook, menu: @escaping () -> [NSMenuItem]) {
        self.look = look
        self.menu = menu
    }

    func show(isMoving: Bool) {
        if card.panel == nil {
            let view = ConnectionCheckView(board: board, look: look) { [weak self] in self?.checkNow() }
            let panel = card.makePanel(DeskHostingView(rootView: view), size: Self.size, own: { [weak self] in self?.menuEntries() ?? [] }, shared: menu)
            panel.onVisibilityChange = { [weak self] _ in self?.restart() }
            restart()
            watchNetwork()
        } else {
            // A size reset in Settings puts it back at its place at the new size.
            place(force: card.panel?.frame.size != Self.size)
        }
        card.panel?.setMoving(isMoving)
    }

    /// Puts the card at its saved place when that was changed somewhere
    /// else, such as Settings' map, or always with force, as after the
    /// displays change.
    func place(force: Bool) {
        card.place(size: Self.size, force: force)
    }

    func close() {
        poller.stop()
        settling?.cancel()
        settling = nil
        pathMonitor?.cancel()
        pathMonitor = nil
        card.close()
    }

    /// A network change (Wi-Fi to Ethernet, a new network, losing it) checks
    /// again once it has had two seconds to settle.
    private func watchNetwork() {
        sawFirstPath = false
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard sawFirstPath else {
                    sawFirstPath = true
                    return
                }
                goodRounds = 0
                settling?.cancel()
                settling = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(2))
                    guard !Task.isCancelled else { return }
                    self?.checkNow()
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "Menubar.Connection.path"))
        pathMonitor = monitor
    }

    private func menuEntries() -> [NSMenuItem] {
        [
            DeskMenu.item(String(localized: "Check Now"), symbol: "arrow.clockwise") { [weak self] in self?.checkNow() },
            DeskMenu.item(String(localized: "Network Settings…"), symbol: "network") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            },
        ]
    }

    // MARK: Checking

    /// Checks while the card can be seen; a covered card stops.
    private func restart() {
        poller.restart(running: card.panel?.isVisible == true)
    }

    private func checkNow() {
        poller.checkNow(running: card.panel?.isVisible == true)
    }

    private func check() async {
        board.isChecking = true
        let reading = await ConnectionProbes.read()
        board.isChecking = false
        // A restart while reading (the card covered, or Check Now) cancels this round.
        guard !Task.isCancelled else { return }
        board.reading = reading
        goodRounds = ConnectionCheckModel.verdict(for: reading).state == .good ? goodRounds + 1 : 0
    }
}

// MARK: - The card

struct ConnectionCheckView: View {
    var board: ConnectionBoard
    var look: DeskLook
    var onClick: () -> Void

    var body: some View {
        let reading = board.reading
        let verdict = reading.map(ConnectionCheckModel.verdict(for:))
        DeskCard(title: String(localized: "Connection"), symbol: "network", badge: linkBadge(reading?.link), badgeColor: .secondary, look: look) {
            // A card resized shorter drops the four steps first, then the line under the verdict.
            ViewThatFits(in: .vertical) {
                VStack(alignment: .leading, spacing: 12) {
                    verdictView(verdict, showsDetail: true)
                    Spacer(minLength: 0)
                    if let reading {
                        ConnectionSteps(reading: reading)
                    }
                }
                verdictView(verdict, showsDetail: true)
                verdictView(verdict, showsDetail: false)
            }
        }
        .opacity(board.isChecking && reading == nil ? 0.7 : 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: onClick)
    }

    /// The big verdict, such as Online, with the line under it when there's room.
    private func verdictView(_ verdict: ConnectionVerdict?, showsDetail: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verdict?.title ?? String(localized: "Checking…"))
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(verdict.map { $0.state == .good ? Color.primary : DeskColors.color($0.state) } ?? .secondary)
                .lineLimit(1)
            if showsDetail {
                Text(verdict?.detail ?? " ")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func linkBadge(_ link: ConnectionLink?) -> String? {
        guard let link else { return nil }
        return switch link {
        case let .wifi(rssi): String(localized: "Wi-Fi · \(ConnectionCheckModel.strength(rssi: rssi))")
        case .wired: String(localized: "Wired")
        case .none: String(localized: "No network")
        }
    }
}

/// The four steps from the Mac to the internet, joined by a line.
private struct ConnectionSteps: View {
    var reading: ConnectionReading

    var body: some View {
        let steps = ConnectionCheckModel.steps(for: reading)
        ZStack(alignment: .top) {
            Rectangle()
                .fill(.secondary.opacity(0.35))
                .frame(height: 1)
                .padding(.horizontal, 40)
                .offset(y: 16)
            // The gaps can close up, so at its narrowest the card still fits the four steps.
            HStack(alignment: .top) {
                ConnectionStep(symbol: linkSymbol, title: linkTitle, value: linkValue, state: steps.link)
                Spacer(minLength: 0)
                ConnectionStep(symbol: "wifi.router", title: String(localized: "Router"), value: ConnectionCheckModel.milliseconds(reading.routerMs), state: steps.router)
                Spacer(minLength: 0)
                ConnectionStep(symbol: "server.rack", title: String(localized: "DNS"), value: ConnectionCheckModel.milliseconds(reading.dnsMs), state: steps.dns)
                Spacer(minLength: 0)
                ConnectionStep(symbol: "globe", title: String(localized: "Internet"), value: internetValue, state: steps.internet)
            }
        }
    }

    private var linkSymbol: String {
        switch reading.link {
        case .wifi: ConnectionCheckModel.isWeak(reading.link) ? "wifi.exclamationmark" : "wifi"
        case .wired: "cable.connector.horizontal"
        case .none: "wifi.slash"
        }
    }

    private var linkTitle: String {
        if case .wifi = reading.link {
            return String(localized: "Wi-Fi")
        }
        return String(localized: "Link")
    }

    private var linkValue: String {
        switch reading.link {
        case let .wifi(rssi): ConnectionCheckModel.strength(rssi: rssi)
        case .wired: String(localized: "Wired")
        case .none: String(localized: "None")
        }
    }

    private var internetValue: String {
        switch reading.internet {
        case let .reached(ms): ConnectionCheckModel.milliseconds(ms)
        case .signInPage: String(localized: "Sign-in")
        case .failed: "-"
        }
    }
}

private struct ConnectionStep: View {
    var symbol: String
    var title: String
    var value: String
    var state: ConnectionStepState

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 32, height: 32)
                    .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                Circle()
                    .fill(DeskColors.color(state))
                    .frame(width: 8, height: 8)
                    .offset(x: 2, y: 2)
            }
            Text(title)
                .font(.system(size: 9, weight: .semibold))
                .textCase(.uppercase)
                .kerning(0.6)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(width: 64)
    }
}
