//
//  MakeRoom.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import Combine
import MenuBarModel

/// Make room when revealing: when hidden items won't fit beside the notch,
/// some shown apps are concealed for as long as the reveal lasts, so the
/// hidden items appear in the menu bar itself instead of the second bar.
///
/// Off unless the person turns it on. The concealing uses the section
/// controller's transient conceals, which leave the saved layout untouched.
@MainActor
final class MakeRoom {
    static let enabledKey = "MenubarMakeRoomWhenRevealing"
    /// Conceals are released if the reveal they made room for hasn't begun by then.
    private static let revealDeadline: Duration = .seconds(2)

    private weak var appState: AppState?
    /// Identifiers concealed for the current reveal.
    private var held: [String] = []
    private var revealWatch: AnyCancellable?
    /// Whether the reveal the current conceals are for has begun.
    private var revealStarted = false
    private var deadline: Task<Void, Never>?
    private let log = DiagLog(category: "MakeRoom")

    var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: Self.enabledKey)
    }

    func start(appState: AppState) {
        self.appState = appState
    }

    /// Called as section is about to be revealed when its items won't fit inline.
    ///
    /// - Returns: true when enough shown apps were concealed for the reveal to
    ///   fit, so it can go inline. false leaves the bar as it was, and the
    ///   reveal falls back to the second bar.
    func makeRoom(revealing section: MenuBarSectionName, on screen: NSScreen) -> Bool {
        guard isEnabled, let appState else {
            return false
        }
        // Each reveal starts from the person's own layout.
        releaseAll()
        guard let plan = identifiersToConceal(revealing: section, on: screen, appState: appState) else {
            return false
        }
        let controller = appState.menuBarManager.sectionController
        for identifier in plan {
            controller.concealItemTemporarily(identifier)
        }
        held = plan
        releaseWhenRevealEnds(appState: appState)
        return true
    }

    /// The shown items to conceal, or nil when there's nothing to do or not
    /// enough the plan may conceal.
    private func identifiersToConceal(
        revealing section: MenuBarSectionName,
        on screen: NSScreen,
        appState: AppState
    ) -> [String]? {
        let itemManager = appState.itemManager
        let revealed = section == .alwaysHidden
            ? itemManager.itemCache[.alwaysHidden] + itemManager.itemCache[.hidden]
            : itemManager.itemCache[.hidden]
        let shown = itemManager.itemCache[.visible].filter { $0.tag != .controlCenter }
        let capacity = MenuBarCapacitySnapshot.capture(
            on: screen,
            items: itemManager.managedItems,
            overflowControlBounds: appState.menuBarManager.sectionController.nativeOverflowControlBounds(on: screen.displayID)
        )
        let menus: MenuBarCapacitySnapshot.ApplicationMenus = appState.settings.advanced.hideApplicationMenus ? .hidden : .visible
        guard let available = capacity.availableWidth(applicationMenus: menus) else {
            return nil
        }

        let shortfall = MakeRoomPlan.shortfall(
            revealedWidths: revealed.map(\.bounds.width),
            shownWidths: shown.map(\.bounds.width),
            availableWidth: available,
            nominalItemWidth: OverflowDeficits.nominalStatusItemWidth
        )
        let keeps = MakeRoomPlan.keptBundles(
            appBundle: ThawMenuBarIdentity.bundleIdentifier,
            revealedBundles: Set(revealed.map { "\($0.tag.namespace)" })
        )
        let candidates = shown
            .filter { !$0.isControlItem && $0.canBeHidden }
            .map {
                MakeRoomCandidate(
                    bundle: "\($0.tag.namespace)",
                    identifier: $0.tag.tagIdentifier,
                    width: $0.bounds.width,
                    minX: $0.bounds.minX
                )
            }
        guard let plan = MakeRoomPlan.identifiersToConceal(shortfall: shortfall, candidates: candidates, keeping: keeps),
              !plan.isEmpty
        else {
            log.info("No room to make: short \(Int(shortfall)) pt with \(candidates.count) shown item(s)")
            return nil
        }
        log.info("Concealing \(plan.count) shown item(s) to free \(Int(shortfall)) pt: \(plan)")
        return plan
    }

    /// Puts every concealed item back.
    func releaseAll() {
        revealWatch = nil
        deadline?.cancel()
        deadline = nil
        guard !held.isEmpty, let controller = appState?.menuBarManager.sectionController else {
            held = []
            return
        }
        for identifier in held {
            controller.revealTransientlyConcealedItem(identifier)
        }
        log.info("Released \(held.count) concealed item(s)")
        held = []
    }

    /// Releases once the reveal ends, whatever ends it: a timer, a click
    /// away, a hotkey. If it never begins, the deadline releases instead.
    private func releaseWhenRevealEnds(appState: AppState) {
        revealStarted = false
        revealWatch = appState.menuBarManager.revealedSectionChanges
            .receive(on: DispatchQueue.main)
            .sink { [weak self] revealed in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if revealed != nil {
                        self.revealStarted = true
                        self.deadline?.cancel()
                    } else if self.revealStarted {
                        self.releaseAll()
                    }
                }
            }
        deadline = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.revealDeadline)
            guard let self, !Task.isCancelled, !revealStarted else { return }
            releaseAll()
        }
    }
}
