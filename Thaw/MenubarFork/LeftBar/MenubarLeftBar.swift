//
//  MenubarLeftBar.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import MenuBarModel
import SwiftUI

/// Where a widget sits: among the menu bar's items on the right, as a helper's
/// status item, or on the left after the app's menus, in a panel of Menubar's own.
nonisolated enum MenubarWidgetPosition: String {
    case left
    case right
}

/// What a widget shows on the left side for one display.
enum MenubarLeftBarContent {
    case tiles(segments: [MenubarWidgetSegment], colors: MenubarWidgetColors?, menu: [MenubarWidgetMenuEntry])
    case image(NSImage, menu: [MenubarWidgetMenuEntry])
}

/// Widgets placed on the left side of the menu bar.
///
/// macOS only gives status items the right side, so these are drawn in a
/// panel per display, just above the menu bar, at that display's own distance
/// from its left edge (Settings › Menubar Widgets), so they stay put whichever
/// app is in front.
/// The real menu bar stays as it is. Each display's panel shows that
/// display's own content (its own desktops, for Workspaces).
@MainActor
final class MenubarLeftBar {
    struct Entry {
        /// The content for a display, full or folded to fit.
        var content: (_ screen: NSScreen, _ compact: Bool) -> MenubarLeftBarContent?
        var onEvent: (MenubarWidgetEvent) -> Void
    }

    private var entries: [MenubarWidgetKind: Entry] = [:]
    private var panels: [CGDirectDisplayID: NSPanel] = [:]
    private var shades: [CGDirectDisplayID: NSAppearance.Name] = [:]
    private var observers: [any NSObjectProtocol] = []
    /// What each display's panel was last laid out from, so an unchanged
    /// refresh costs a comparison instead of new views.
    private var laidOutFrom: [CGDirectDisplayID: String] = [:]

    /// Why each display's panel last showed or hid, for Copy Diagnostics.
    private(set) var decisions: [CGDirectDisplayID: String] = [:]
    private let log = DiagLog(category: "MenubarLeftBar")

    /// decisions as lines, one per display.
    var decisionLines: [String] {
        decisions.sorted { $0.key < $1.key }.map { "display \($0.key): \($0.value)" }
    }

    /// The distance every display used before each had its own, in points.
    /// A display without its own distance still uses it.
    static let distanceKey = "menubarLeftBarDistance"
    /// Each display's own distance from its left edge, in points, by the
    /// display's UUID. Kept while a display is unplugged.
    static let distancesKey = "menubarLeftBarDistances"
    /// Hears a distance changed in Settings, which runs in its own process.
    private var distanceWatch: DefaultsWatch?

    /// The distances saved for each display, by the display's UUID.
    static var savedDistances: [String: Double] {
        (UserDefaults.standard.dictionary(forKey: distancesKey) ?? [:]).compactMapValues { ($0 as? NSNumber)?.doubleValue }
    }

    static func saveDistances(_ distances: [String: Double]) {
        UserDefaults.standard.set(distances, forKey: distancesKey)
    }

    /// The distance for the display with UUID display.
    static func distance(forDisplay display: String?) -> CGFloat {
        MenubarLeftBarPlacement.distance(
            forDisplay: display,
            saved: savedDistances,
            shared: UserDefaults.standard.object(forKey: distanceKey) as? Double
        )
    }

    func set(_ kind: MenubarWidgetKind, _ entry: Entry) {
        entries[kind] = entry
        startIfNeeded()
        refresh()
    }

    func remove(_ kind: MenubarWidgetKind) {
        entries[kind] = nil
        refresh()
    }

    // MARK: Lifetime

    /// Refreshes come from app switches (the app menus' length), Space and
    /// screen changes, and each widget's own updates; there's no timer.
    private func startIfNeeded() {
        guard observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                // The menu bar can still show the last app's menus when this
                // arrives, so the menus' end is read again once it has switched.
                Task { @MainActor in
                    self?.refresh()
                    try? await Task.sleep(for: .milliseconds(400))
                    self?.refresh()
                }
            },
            workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.shades = [:]
                    self?.refresh()
                }
            },
            NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            },
        ]
        distanceWatch = DefaultsWatch([Self.distanceKey, Self.distancesKey]) { [weak self] in
            self?.refresh()
        }
    }

    private func stop() {
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
        distanceWatch = nil
        for panel in panels.values {
            panel.orderOut(nil)
        }
        panels = [:]
        laidOutFrom = [:]
    }

    // MARK: Drawing

    /// Lays out every display's panel again.
    func refresh() {
        guard !entries.isEmpty else {
            stop()
            return
        }
        var seen = Set<CGDirectDisplayID>()
        for screen in NSScreen.screens {
            seen.insert(screen.displayID)
            refresh(screen)
        }
        for (display, panel) in panels where !seen.contains(display) {
            panel.orderOut(nil)
            panels[display] = nil
            laidOutFrom[display] = nil
        }
    }

    private func refresh(_ screen: NSScreen) {
        let display = screen.displayID
        guard Self.menuBarShows(on: screen) else {
            panels[display]?.orderOut(nil)
            laidOutFrom[display] = nil
            note("hidden: the menu bar is hidden (full-screen app or auto-hide)", on: display)
            return
        }
        let ordered = MenubarWidgetKind.allCases.compactMap { kind in entries[kind].map { (kind, $0) } }
        let full = ordered.compactMap { kind, entry in entry.content(screen, false).map { (kind, $0, entry.onEvent) } }
        let compact = ordered.compactMap { kind, entry in entry.content(screen, true).map { (kind, $0, entry.onEvent) } }
        let height = screen.getMenuBarHeightEstimate()
        // Not Thaw's saved reading: one taken while an app was coming forward
        // can hold the last app's menus, and it's kept until the next switch.
        let menusEnd = screen.getApplicationMenuFrame(bypassCache: true)?.maxX
        let distance = Self.distance(forDisplay: MacDesktops.displayIdentifier(of: screen))
        let inputs = [
            full.map { Self.signature($0.1) }.joined(separator: "|"),
            "\(String(describing: menusEnd))", "\(screen.frame)", "\(height)", "\(distance)",
            shades[display]?.rawValue ?? "",
        ].joined(separator: "#")
        if inputs == laidOutFrom[display], panels[display]?.isVisible == true {
            return
        }
        laidOutFrom[display] = inputs
        let fullView = MenubarLeftBarView(items: full.map { .init(kind: $0.0, content: $0.1, onEvent: $0.2) })
        let compactView = MenubarLeftBarView(items: compact.map { .init(kind: $0.0, content: $0.1, onEvent: $0.2) })
        let fullWidth = NSHostingView(rootView: fullView).fittingSize.width
        let compactWidth = NSHostingView(rootView: compactView).fittingSize.width
        guard !full.isEmpty, let placement = MenubarLeftBarPlacement.place(
            screenFrame: screen.frame,
            menuBarHeight: height,
            appMenusMaxX: menusEnd,
            notchMinX: screen.frameOfNotch?.minX,
            distance: distance,
            fullWidth: fullWidth,
            compactWidth: compactWidth
        )
        else {
            panels[display]?.orderOut(nil)
            note(Self.hiddenReason(hasContent: !full.isEmpty, menusEnd: menusEnd, screen: screen), on: display)
            return
        }
        note("shown at \(Self.points(placement.frame.minX))–\(Self.points(placement.frame.maxX))\(placement.compact ? ", folded" : "")", on: display)
        let panel = panels[display] ?? makePanel()
        panels[display] = panel
        panel.appearance = shades[display].flatMap(NSAppearance.init(named:))
        panel.contentView = Self.host(placement.compact ? compactView : fullView, in: placement.frame.size)
        panel.setFrame(placement.frame, display: true)
        panel.orderFrontRegardless()
        readShadeIfNeeded(screen)
    }

    /// The tiles centred in the full height of the bar. Left to size the window,
    /// the hosting view shrinks the panel to the tiles' own 18 pt, pinned to the
    /// top of the screen, so they sit above the menu titles.
    private static func host(_ view: MenubarLeftBarView, in size: CGSize) -> NSView {
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        hosting.sizingOptions = []
        return hosting
    }

    private func note(_ decision: String, on display: CGDirectDisplayID) {
        guard decisions[display] != decision else { return }
        decisions[display] = decision
        log.info("Left side, display \(display): \(decision)")
    }

    private static func hiddenReason(hasContent: Bool, menusEnd: CGFloat?, screen: NSScreen) -> String {
        guard hasContent else { return "hidden: nothing to show on this display" }
        let limit = screen.frameOfNotch?.minX ?? screen.frame.midX
        return "hidden: no room, app menus end at \(points(menusEnd)) and the notch or middle at \(points(limit))"
    }

    private static func points(_ value: CGFloat?) -> String {
        value.map { "\(Int($0.rounded())) pt" } ?? "unknown"
    }

    /// What content shows, as text, for telling a change from a repeat.
    private static func signature(_ content: MenubarLeftBarContent) -> String {
        switch content {
        case let .tiles(segments, colors, menu):
            let tiles = segments.map { "\($0.id),\($0.title ?? ""),\($0.icons ?? []),\($0.isSelected == true)" }.joined(separator: ";")
            return "tiles:\(tiles):\(String(describing: colors)):\(menu.map { $0.title ?? "" })"
        case let .image(image, menu):
            return "image:\(image.size):\(menu.map { $0.title ?? "" })"
        }
    }

    private func makePanel() -> NSPanel {
        let panel = MenubarLeftBarPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        // Above the menu bar and Thaw's tint (both lower), below the menus that open from it.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        return panel
    }

    /// Whether display's menu bar is on screen: not under a full-screen app,
    /// and not set to hide itself.
    private static func menuBarShows(on screen: NSScreen) -> Bool {
        if UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["_HIHideMenuBar"] as? Bool == true {
            return false
        }
        guard let space = Bridging.getCurrentSpaceID(for: screen.displayID) else { return true }
        return !Bridging.isSpaceFullscreen(space)
    }

    /// The menu bar's icons are light or dark depending on the wallpaper;
    /// the panel matches them once it can read them (with Screen Recording).
    private func readShadeIfNeeded(_ screen: NSScreen) {
        let display = screen.displayID
        guard shades[display] == nil else { return }
        shades[display] = NSApp.effectiveAppearance.name
        Task { @MainActor [weak self] in
            guard let shade = await MenuBarIconShade.read(displayID: display) else { return }
            // Light icons sit on a dark bar, and dark icons on a light one.
            self?.shades[display] = shade == .light ? .darkAqua : .aqua
            self?.panels[display]?.appearance = NSAppearance(named: shade == .light ? .darkAqua : .aqua)
        }
    }
}

/// The left side's panel, which answers Accessibility hit tests itself.
///
/// Thaw probes the menu bar with Accessibility hit tests off the main thread,
/// to find macOS's overflow arrow. A probe that lands on this panel is served
/// in this process, on that thread, while it holds Accessibility's lock, and
/// SwiftUI's hit test inside the panel waits for the main thread. When the main
/// thread is itself waiting for that lock, as during Thaw's menu bar read after
/// waking from sleep, neither moves again and Menubar stops responding. So the
/// probe stops at the window, without touching SwiftUI or the main thread.
final class MenubarLeftBarPanel: NSPanel {
    nonisolated override func accessibilityHitTest(_: NSPoint) -> Any? {
        self
    }
}

/// Where the left-side panel goes, kept apart from AppKit so it can be tested.
nonisolated enum MenubarLeftBarPlacement {
    /// Room kept after the last app menu.
    static let gapAfterMenus: CGFloat = 14
    /// Room kept before the notch.
    static let notchClearance: CGFloat = 10
    /// Clears most apps' menus on a wide display.
    static let defaultDistance: CGFloat = 640
    static let distanceRange: ClosedRange<CGFloat> = 200 ... 1400

    /// A display's distance: its own once set, otherwise the one shared by
    /// every display before each had its own, otherwise the default.
    static func distance(forDisplay display: String?, saved: [String: Double], shared: Double?) -> CGFloat {
        if let display, let own = saved[display] {
            return CGFloat(own)
        }
        return shared.map { CGFloat($0) } ?? defaultDistance
    }

    /// The panel's frame, and whether it had to fold to fit. Nil when it would
    /// cover the app's menus even folded.
    ///
    /// It sits distance from the display's left edge whichever app is in
    /// front, so it doesn't jump on app switches. It moves left only to stay
    /// short of the notch (or the middle of a display without one), so on a
    /// notched display it rests against the notch. When the app's menus reach
    /// it, it folds to numbers if that clears them (folded, it rests closer to
    /// the notch), and otherwise hides until a shorter app comes forward.
    static func place(
        screenFrame: CGRect,
        menuBarHeight: CGFloat,
        appMenusMaxX: CGFloat?,
        notchMinX: CGFloat?,
        distance: CGFloat,
        fullWidth: CGFloat,
        compactWidth: CGFloat
    ) -> (frame: CGRect, compact: Bool)? {
        let limit = notchMinX.map { $0 - notchClearance } ?? screenFrame.midX
        let menusEnd = (appMenusMaxX ?? screenFrame.minX + 60) + gapAfterMenus
        let y = screenFrame.maxY - menuBarHeight
        for (width, compact) in [(fullWidth, false), (compactWidth, true)] {
            let x = min(screenFrame.minX + distance, limit - width)
            if x >= menusEnd {
                return (CGRect(x: x, y: y, width: width, height: menuBarHeight), compact)
            }
        }
        return nil
    }
}
