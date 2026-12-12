//
//  DeskCardHost.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import SwiftUI

/// What every card on the desktop shares: its panel at its saved place and
/// size, both saved again as it's dragged or resized, and a right-click menu
/// of its own entries over the ones every widget shares.
@MainActor
final class DeskCardHost {
    let kind: DeskCardKind
    private(set) var panel: DeskPanel?
    /// The saved place the card was last put at, or saved from a drag.
    private var placedFrom: String?

    init(_ kind: DeskCardKind) {
        self.kind = kind
    }

    /// Makes the panel around content. own gives the card's own menu entries,
    /// shared the ones every desktop widget has.
    @discardableResult
    func makePanel(
        _ content: DeskHostingView<some View>,
        size: CGSize,
        resizable: Bool = false,
        own: @escaping () -> [NSMenuItem] = { [] },
        shared: @escaping () -> [NSMenuItem]
    ) -> DeskPanel {
        placedFrom = UserDefaults.standard.string(forKey: kind.placeKey)
        // Fill the panel instead of pinning it to the content's height, so a drag
        // on the top or bottom edge resizes the card and its content reflows.
        content.sizingOptions = []
        content.contextMenu = {
            let menu = NSMenu()
            let entries = own()
            entries.forEach(menu.addItem)
            if !entries.isEmpty { menu.addItem(.separator()) }
            shared().forEach(menu.addItem)
            return menu
        }
        let panel = DeskPanel(
            frame: DeskDisplays.cardFrame(kind, size: size),
            isMovable: true,
            content: content,
            resizable: resizable,
            editEdges: .all,
            minSize: kind.minSize,
            maxSize: kind.maxSize
        )
        panel.onMoved = { [weak self] frame in self?.saved(frame) }
        panel.onResized = { [weak self] frame in
            guard let self else { return }
            DeskDisplays.saveCardSize(kind, frame.size)
            saved(frame)
        }
        self.panel = panel
        return panel
    }

    private func saved(_ frame: CGRect) {
        placedFrom = DeskDisplays.saveCard(kind, frame: frame)
    }

    /// Puts the card at its saved place when that was changed somewhere else,
    /// such as Settings' map, or always with force, as after the displays change.
    func place(size: CGSize, force: Bool) {
        guard let panel else { return }
        let stored = UserDefaults.standard.string(forKey: kind.placeKey)
        guard force || stored != placedFrom else { return }
        placedFrom = stored
        panel.setFrame(DeskDisplays.cardFrame(kind, size: size))
    }

    func close() {
        panel?.close()
        panel = nil
    }
}

/// Runs a card's check while the card can be seen: at once when the last one
/// is due, then every interval. A covered card stops checking.
@MainActor
final class DeskPoller {
    private let interval: () -> Duration
    private let check: () async -> Void
    private var task: Task<Void, Never>?
    private var lastCheck: ContinuousClock.Instant?

    convenience init(every interval: Duration, check: @escaping () async -> Void) {
        self.init(every: { interval }, check: check)
    }

    /// interval is asked again after each check, so a card can slow down or speed up.
    init(every interval: @escaping () -> Duration, check: @escaping () async -> Void) {
        self.interval = interval
        self.check = check
    }

    /// Starts over while running is true, as when the card is shown or uncovered.
    func restart(running: Bool) {
        task?.cancel()
        task = nil
        guard running else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let wait = self?.timeUntilDue() else { return }
                if wait > .zero {
                    try? await Task.sleep(for: wait)
                }
                guard !Task.isCancelled, let self else { return }
                lastCheck = ContinuousClock.now
                await check()
            }
        }
    }

    /// Checks at once, then every interval from now.
    func checkNow(running: Bool) {
        lastCheck = nil
        restart(running: running)
    }

    func stop() {
        restart(running: false)
    }

    private func timeUntilDue() -> Duration {
        guard let lastCheck else { return .zero }
        return max(.zero, interval() - (ContinuousClock.now - lastCheck))
    }
}
