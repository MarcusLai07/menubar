//
//  DesktopsStrip.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import Combine
import Observation

/// The desktops strip: your macOS desktops as tiles with their apps' icons,
/// in a Menubar widget. A click anywhere on a tile switches to that desktop,
/// and a right-click lists every window by desktop.
@MainActor
@Observable
final class DesktopsStrip {
    static let enabledKey = "menubarDesktopsEnabled"
    /// Whether new desktops get a shortcut without asking. Off until turned on.
    static let autoShortcutsKey = "menubarDesktopsAutoShortcuts"
    static let positionKey = "menubarWidgetPosition.workspaces"
    /// A backstop for windows opening, closing or moving between desktops,
    /// which macOS sends no notification for. It rests while the displays sleep.
    private static let fallbackInterval: TimeInterval = 10
    /// Notifications closer together than this share a read.
    private static let coalesceWindow: Duration = .milliseconds(300)

    /// Desktop numbers whose "Switch to Desktop" shortcut is on.
    private(set) var enabledShortcuts: Set<Int> = []
    private(set) var desktopNumbers: [Int] = []

    @ObservationIgnored private weak var widgets: MenubarWidgets?
    /// Whether the strip at this width fits the active menu bar beside the
    /// other items. Supplied by the app, which can measure the bar; nil assumes it fits.
    @ObservationIgnored var fitsMenuBar: ((CGFloat) -> Bool)?
    /// Draws the strip on the left side when it's placed there. Set by the app.
    @ObservationIgnored weak var leftBar: MenubarLeftBar?
    /// Where the strip is showing now, if it is.
    @ObservationIgnored private var shownAt: MenubarWidgetPosition?
    @ObservationIgnored private var desktops: [MacDesktop] = []
    @ObservationIgnored private weak var spaceChanges: SpaceChanges?
    @ObservationIgnored private var fallbackTimer: AnyCancellable?
    @ObservationIgnored private var spaceListWatch: Task<Void, Never>?
    @ObservationIgnored private var pendingRefresh: Task<Void, Never>?
    @ObservationIgnored private var pacing = DesktopsRefreshPacing(window: DesktopsStrip.coalesceWindow)
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var enabledWatch: DefaultsWatch?
    /// Desktops already tried automatically, so a write that doesn't take isn't retried every refresh.
    @ObservationIgnored private var autoSetUpTried: Set<Int> = []

    var isEnabled: Bool {
        get {
            access(keyPath: \.isEnabled)
            return UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        }
        set {
            withMutation(keyPath: \.isEnabled) {
                UserDefaults.standard.set(newValue, forKey: Self.enabledKey)
            }
            applyEnabled()
        }
    }

    var setsUpNewDesktops: Bool {
        get {
            access(keyPath: \.setsUpNewDesktops)
            return UserDefaults.standard.bool(forKey: Self.autoShortcutsKey)
        }
        set {
            withMutation(keyPath: \.setsUpNewDesktops) {
                UserDefaults.standard.set(newValue, forKey: Self.autoShortcutsKey)
            }
            if newValue {
                setUpShortcuts()
            }
        }
    }

    /// Right among the menu bar's items, or left after the app's menus.
    var position: MenubarWidgetPosition {
        get {
            access(keyPath: \.position)
            return UserDefaults.standard.string(forKey: Self.positionKey).flatMap(MenubarWidgetPosition.init(rawValue:)) ?? .right
        }
        set {
            withMutation(keyPath: \.position) {
                UserDefaults.standard.set(newValue.rawValue, forKey: Self.positionKey)
            }
            if isEnabled {
                hide()
                show()
            }
        }
    }

    /// Whether some desktop can't be switched to from the strip yet.
    var isMissingShortcuts: Bool {
        desktopNumbers.contains { !enabledShortcuts.contains($0) }
    }

    /// Called in the main app only. The General pane can run in a separate
    /// Settings process, where the strip just reports the shortcuts; this
    /// hears the switch flipped there. spaceChanges says when a desktop is
    /// added or removed, which NSWorkspace doesn't.
    func start(widgets: MenubarWidgets, spaceChanges: SpaceChanges? = nil) {
        self.widgets = widgets
        self.spaceChanges = spaceChanges
        enabledWatch = DefaultsWatch([Self.enabledKey]) { [weak self] in self?.applyEnabled() }
        applyEnabled()
    }

    // MARK: Showing

    private func applyEnabled() {
        if isEnabled {
            show()
        } else {
            hide()
        }
    }

    private func show() {
        guard shownAt == nil, let widgets else { return }
        switch position {
        case .right:
            widgets.claim(.workspaces) { [weak self] event in
                self?.handle(event)
            }
        case .left:
            leftBar?.set(.workspaces, MenubarLeftBar.Entry(
                content: { [weak self] screen, compact in self?.leftContent(for: screen, compact: compact) },
                onEvent: { [weak self] event in self?.handle(event) }
            ))
        }
        shownAt = position
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ]
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.requestRefresh() }
            }
        }
        if let changes = spaceChanges?.changes() {
            spaceListWatch = Task { [weak self] in
                for await change in changes where change == .spaceList {
                    self?.requestRefresh()
                }
            }
        }
        fallbackTimer = IdleGate.shared.repeating(every: Self.fallbackInterval, tolerance: 1) { [weak self] in
            self?.requestRefresh()
        } tick: { [weak self] in
            self?.requestRefresh()
        }
        refresh()
    }

    private func hide() {
        fallbackTimer?.cancel()
        fallbackTimer = nil
        spaceListWatch?.cancel()
        spaceListWatch = nil
        pendingRefresh?.cancel()
        pendingRefresh = nil
        pacing = DesktopsRefreshPacing(window: Self.coalesceWindow)
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        observers = []
        widgets?.release(.workspaces)
        leftBar?.remove(.workspaces)
        shownAt = nil
    }

    /// Reads again after a notification or the backstop: at once when the last
    /// read is long enough ago, otherwise once when it is.
    private func requestRefresh() {
        guard let delay = pacing.request(at: .now) else { return }
        guard delay > .zero else {
            refresh()
            return
        }
        pendingRefresh?.cancel()
        pendingRefresh = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    /// Reads the desktops and shortcuts again, and redraws the strip.
    func refresh() {
        pacing.didRead(at: .now)
        desktops = MacDesktops.read()
        desktopNumbers = desktops.compactMap(\.number)
        enabledShortcuts = Set(MacDesktops.shortcuts().keys)
        setUpNewDesktopsIfAllowed()
        if shownAt == .left {
            leftBar?.refresh()
            return
        }
        guard shownAt == .right, let widgets else { return }
        // On a crowded bar the app icons fold away, leaving the desktop numbers.
        let full = DesktopsStripModel.segments(for: desktops)
        let fits = fitsMenuBar?(DesktopsStripModel.estimatedWidth(of: full)) ?? true
        widgets.update(.workspaces, snapshot: MenubarWidgetSnapshot(
            toolTip: String(localized: "Desktops"),
            menu: DesktopsStripModel.menu(for: desktops, missingShortcuts: isMissingShortcuts),
            segments: fits ? full : DesktopsStripModel.compact(full),
            colors: MenubarThemes.widgetColors
        ))
    }

    /// The left side's strip for one display: that display's desktops only,
    /// since each display has a panel of its own there.
    private func leftContent(for screen: NSScreen, compact: Bool) -> MenubarLeftBarContent? {
        let own = DesktopsStripModel.desktops(desktops, onDisplay: MacDesktops.displayIdentifier(of: screen))
        guard !own.isEmpty else { return nil }
        let segments = DesktopsStripModel.segments(for: own)
        return .tiles(
            segments: compact ? DesktopsStripModel.compact(segments) : segments,
            colors: MenubarThemes.widgetColors,
            menu: DesktopsStripModel.menu(for: own, missingShortcuts: isMissingShortcuts)
        )
    }

    // MARK: Shortcuts

    /// Gives every desktop without a "Switch to Desktop" shortcut one on ⌃⌥⌘.
    func setUpShortcuts() {
        MacDesktops.setUpShortcuts(for: desktopNumbers)
        refresh()
    }

    /// New desktops get their shortcut on their own once the person has said so,
    /// in the main app only, and each desktop is tried once per launch.
    private func setUpNewDesktopsIfAllowed() {
        guard widgets != nil, setsUpNewDesktops else { return }
        let missing = desktopNumbers.filter { !enabledShortcuts.contains($0) && !autoSetUpTried.contains($0) }
        guard !missing.isEmpty else { return }
        autoSetUpTried.formUnion(missing)
        let stillMissing = MacDesktops.setUpShortcuts(for: missing)
        enabledShortcuts.formUnion(Set(missing).subtracting(stillMissing))
    }

    // MARK: Clicks

    private func handle(_ event: MenubarWidgetEvent) {
        switch event {
        case let .segment(id, _):
            perform(DesktopsStripModel.action(forTile: id, in: desktops))
        case let .menu(id):
            performMenu(id)
        case .click:
            return
        }
    }

    private func perform(_ action: DesktopsStripModel.Action) {
        switch action {
        case let .switchTo(desktop):
            if !MacDesktops.switchTo(desktop: desktop) {
                // Without its shortcut there's no clean way in; Mission Control is the next best.
                MacDesktops.openMissionControl()
            }
        case let .activate(bundleIdentifier):
            MacDesktops.activate(bundleIdentifier)
        case .none:
            return
        }
    }

    private func performMenu(_ id: String) {
        if id.hasPrefix("activate:") {
            MacDesktops.activate(String(id.dropFirst("activate:".count)))
        } else if id == "setupShortcuts" {
            setUpShortcuts()
        } else if id == "keyboardSettings" {
            MacDesktops.openKeyboardSettings()
        } else if id == "missionControl" {
            MacDesktops.openMissionControl()
        }
    }
}
