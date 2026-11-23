//
//  MenubarWidget.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import OSLog

/// One entry in a widget's menu. Must match the other side's copy.
struct MenubarWidgetMenuEntry: Codable, Equatable {
    /// Reported back when the entry is chosen. Entries without one are inert.
    var id: String?
    var title: String?
    var isChecked: Bool?
    var isEnabled: Bool?
    var isSeparator: Bool?

    enum CodingKeys: String, CodingKey {
        case id, title
        case isChecked = "checked"
        case isEnabled = "enabled"
        case isSeparator = "separator"
    }
}

/// What the Menubar fork shows in one of its own items. Must match
/// MenubarWidgetSnapshot in the app (Thaw/MenubarFork/Widgets/MenubarWidgetChannel.swift).
///
/// Every field is optional so either side can add one without breaking the other.
struct MenubarWidgetSnapshot: Codable, Equatable {
    var title: String?
    var symbol: String?
    /// Whether widget<N>.png holds a picture to draw.
    var hasImage: Bool?
    var isTemplate: Bool?
    var toolTip: String?
    /// With entries, a click opens this menu; without, clicks go back to the app.
    var menu: [MenubarWidgetMenuEntry]?
    /// With tiles, a click reports the tile and a right-click opens the menu.
    var segments: [MenubarWidgetSegment]?
    /// The theme's tile colours; nil draws tiles in the menu bar's own colours.
    var colors: MenubarWidgetColors?
    /// Takes the item out of the menu bar while the widget has nothing to show.
    var isHidden: Bool?
    /// The visualizer's settings; only the visualizer widget reads them.
    var visualizer: MenubarVisualizerOptions?

    enum CodingKeys: String, CodingKey {
        case title, symbol, toolTip, menu, segments, colors, visualizer
        case isHidden = "hidden"
        case hasImage = "image"
        case isTemplate = "template"
    }
}

/// Names and files shared with the app. Must match the app's copy
/// (MenubarWidgetKind and MenubarWidgetChannel).
enum MenubarWidgetChannel {
    /// The widget roles scripts/wrap-extra-helpers.sh builds a bundle for.
    static let widgets: Set<String> = ["workspaces", "lights", "visualizer"]

    /// The widget in <app id>.extra.<widget>, or nil for any other bundle.
    static func widgetID(bundleIdentifier: String) -> String? {
        guard let range = bundleIdentifier.range(of: ExtraRole.bundleInfix, options: .backwards) else {
            return nil
        }
        let role = String(bundleIdentifier[range.upperBound...])
        return widgets.contains(role) ? role : nil
    }

    /// Permanent: the agent keys the item's position on it.
    static func autosaveName(widget: String) -> String {
        "Menubar.\(widget.capitalized)"
    }

    static func snapshotFile(parent: String, widget: String) -> URL {
        SlotStandInChannel.folder(parent: parent).appending(path: "\(widget).json")
    }

    static func imageFile(parent: String, widget: String) -> URL {
        SlotStandInChannel.folder(parent: parent).appending(path: "\(widget).png")
    }

    static func updateName(parent: String, widget: String) -> Notification.Name {
        Notification.Name("\(parent).extra.\(widget).update")
    }

    /// Clicks and menu choices, with userInfo `widget`, `kind` ("click",
    /// "segment" or "menu"), and the click's details.
    static func eventName(parent: String) -> Notification.Name {
        Notification.Name("\(parent).extra.widget.event")
    }

    static func read(parent: String, widget: String) -> MenubarWidgetSnapshot? {
        guard let data = try? Data(contentsOf: snapshotFile(parent: parent, widget: widget)) else { return nil }
        return try? JSONDecoder().decode(MenubarWidgetSnapshot.self, from: data)
    }
}

/// Publishes one of the Menubar fork's own items. The app decides what it
/// shows; this draws it, reports clicks and menu choices, and exits with the app.
@MainActor
final class MenubarWidgetHost: NSObject, NSMenuDelegate {
    /// Tallest picture drawn, so an item never outgrows the menu bar.
    private static let maxImageHeight: CGFloat = 22
    /// The running widget. The helper process is the widget, so it lives as long.
    private static var current: MenubarWidgetHost?

    private let widget: String
    private let parentBundleIdentifier: String
    /// The widget's item. The visualizer has one only while its bars are on (see keepsItem).
    private var statusItem: NSStatusItem?
    private var snapshot: MenubarWidgetSnapshot?
    private let bundleIdentifier: String
    private var parent: NSRunningApplication?
    private var parentObservation: NSKeyValueObservation?
    /// Where the tiles sit, while the widget draws tiles.
    private var segmentLayout: MenubarWidgetSegmentLayout?
    private var appearanceObservation: NSKeyValueObservation?
    /// The appearance the tiles were last drawn for, so they're redrawn only
    /// when the menu bar really turns light or dark.
    private var drawnDark: Bool?
    /// Draws the visualizer widget's live bars itself, while they're in the menu bar; nil for every other widget.
    private var visualizer: VisualizerItem?
    /// The visualizer's sound, shared by its bars, desktop widgets and Aurora; nil for every other widget.
    private var visualizerEngine: VisualizerEngine?
    /// The visualizer's desktop widgets, sharing the bars' audio.
    private var visualizerDesk: VisualizerDesk?
    /// The Aurora across the screen while the Mac sits untouched, and on the
    /// lock screen; sharing the bars' audio too.
    private var visualizerScreens: VisualizerScreens?
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "ThawExtraHelper", category: "widget")

    /// Starts the widget when this bundle is one. Returns false for every
    /// other bundle, which the stand-in roles handle.
    static func startIfWidget(bundleIdentifier: String) -> Bool {
        guard let widget = MenubarWidgetChannel.widgetID(bundleIdentifier: bundleIdentifier),
              let parentID = ExtraRole.parentBundleIdentifier(of: bundleIdentifier)
        else {
            return false
        }
        current = MenubarWidgetHost(widget: widget, parentBundleIdentifier: parentID, bundleIdentifier: bundleIdentifier)
        return true
    }

    private init(widget: String, parentBundleIdentifier: String, bundleIdentifier: String) {
        self.widget = widget
        self.parentBundleIdentifier = parentBundleIdentifier
        self.bundleIdentifier = bundleIdentifier
        super.init()
        if widget == Self.visualizerWidget {
            // Its item comes with the first snapshot that has the bars on.
            let engine = VisualizerEngine()
            visualizerEngine = engine
            visualizerDesk = VisualizerDesk(engine: engine)
            visualizerScreens = VisualizerScreens(engine: engine)
        } else {
            addStatusItem()
        }
        exitWithParent()
        // Read first, so a widget that starts hidden never flashes in.
        reload()
        observe()
    }

    private func observe() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(
            self,
            selector: #selector(reload),
            name: MenubarWidgetChannel.updateName(parent: parentBundleIdentifier, widget: widget),
            object: nil
        )
        center.addObserver(
            self,
            selector: #selector(applyVisibility),
            name: ExtraVisibilityChannel.notification(parent: parentBundleIdentifier),
            object: nil
        )
        applyVisibility()
    }

    /// Hidden while the app's hide list names this bundle, as for the
    /// stand-ins, or while the widget itself has nothing to show.
    @objc private func applyVisibility() {
        guard let statusItem else { return }
        let isHidden = ExtraVisibilityChannel.hiddenBundles(parent: parentBundleIdentifier).contains(bundleIdentifier)
            || snapshot?.isHidden == true
        visualizer?.setShown(!isHidden)
        guard statusItem.isVisible == isHidden else { return }
        statusItem.isVisible = !isHidden
    }

    nonisolated static let visualizerWidget = "visualizer"

    /// Whether the widget has an item in the menu bar. The visualizer's helper keeps
    /// running for its desktop widgets and the Aurora with the bars off, and a hidden
    /// item would still be listed in Thaw's bar and Layout, so it has none then.
    nonisolated static func keepsItem(widget: String, snapshot: MenubarWidgetSnapshot?) -> Bool {
        widget != visualizerWidget || snapshot?.isHidden != true
    }

    /// Puts the item in the menu bar, or takes it off, as the snapshot asks.
    private func matchItemToSnapshot() {
        let keeps = Self.keepsItem(widget: widget, snapshot: snapshot)
        if keeps, statusItem == nil {
            addStatusItem()
        } else if !keeps, let statusItem {
            visualizer?.stop()
            visualizer = nil
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    private func addStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // Named before the first visibility change, so the agent never
        // records an unnamed placeholder for it.
        let name = MenubarWidgetChannel.autosaveName(widget: widget)
        item.autosaveName = name
        item.behavior = []
        item.button?.setAccessibilityIdentifier(name)
        item.button?.target = self
        item.button?.action = #selector(clicked(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
        if let visualizerEngine {
            visualizer = VisualizerItem(statusItem: item, engine: visualizerEngine)
        }
    }

    @objc private func reload() {
        let previous = snapshot
        snapshot = MenubarWidgetChannel.read(parent: parentBundleIdentifier, widget: widget)
        matchItemToSnapshot()
        applyVisibility()
        // A new menu alone (a window title changed) leaves the tiles as drawn.
        if let snapshot, let previous, segmentLayout != nil,
           snapshot.segments == previous.segments, snapshot.colors == previous.colors, isDark == drawnDark
        {
            return
        }
        // The desktop widgets and the Aurora follow the snapshot with or without the bars.
        visualizerDesk?.apply(snapshot?.visualizer, colors: snapshot?.colors)
        visualizerScreens?.apply(snapshot?.visualizer, colors: snapshot?.colors)
        guard let button = statusItem?.button else { return }
        button.toolTip = snapshot?.toolTip ?? snapshot?.title
        button.setAccessibilityLabel(snapshot?.toolTip ?? snapshot?.title ?? "Menubar")
        if let visualizer {
            // The bars are layers of the button's own; no title or picture.
            visualizer.apply(snapshot?.visualizer, colors: snapshot?.colors)
            attachMenu()
            return
        }
        if let segments = snapshot?.segments, !segments.isEmpty {
            // Tiles open the menu by hand on a right-click, so it stays detached.
            segmentLayout = MenubarWidgetSegmentRenderer.layout(segments)
            button.title = ""
            button.imagePosition = .imageOnly
            statusItem?.menu = nil
            drawSegments()
            observeAppearance(of: button)
            return
        }
        segmentLayout = nil
        button.title = snapshot?.title ?? ""
        button.image = image()
        button.imagePosition = button.title.isEmpty ? .imageOnly : (button.image == nil ? .noImage : .imageLeading)
        attachMenu()
    }

    /// A click opens the snapshot's menu when it has one; otherwise clicks go back to the app.
    private func attachMenu() {
        guard let statusItem else { return }
        if let entries = snapshot?.menu, !entries.isEmpty {
            if statusItem.menu == nil {
                let menu = NSMenu()
                menu.delegate = self
                statusItem.menu = menu
            }
        } else {
            statusItem.menu = nil
        }
    }

    private func image() -> NSImage? {
        var image: NSImage?
        if snapshot?.hasImage == true {
            image = NSImage(contentsOf: MenubarWidgetChannel.imageFile(parent: parentBundleIdentifier, widget: widget))
        }
        if image == nil, let symbol = snapshot?.symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: snapshot?.toolTip)
        }
        if image == nil, snapshot?.title?.isEmpty ?? true {
            image = NSImage(systemSymbolName: "square.dashed", accessibilityDescription: nil)
        }
        if let image, image.size.height > Self.maxImageHeight {
            image.size = NSSize(width: image.size.width * Self.maxImageHeight / image.size.height, height: Self.maxImageHeight)
        }
        image?.isTemplate = snapshot?.hasImage == true ? snapshot?.isTemplate ?? false : true
        return image
    }

    // MARK: Events

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp
        if let layout = segmentLayout {
            if isRightClick {
                openMenu()
            } else if let x = clickX(in: sender),
                      let hit = layout.hit(x - (sender.bounds.width - layout.width) / 2)
            {
                post(["kind": "segment", "id": hit.id, "icon": hit.icon ?? -1])
            }
            return
        }
        let x = (clickX(in: sender) ?? sender.bounds.midX) / max(sender.bounds.width, 1)
        post(["kind": "click", "right": isRightClick, "x": Double(min(max(x, 0), 1))])
    }

    /// Where along the button the click landed. macOS 27 hands a status
    /// item's click over as if at the button's centre, so this reads the
    /// pointer instead.
    private func clickX(in sender: NSStatusBarButton) -> CGFloat? {
        guard let window = sender.window else { return nil }
        let mouse = NSEvent.mouseLocation
        let frame = window.convertToScreen(sender.convert(sender.bounds, to: nil))
        return MenubarWidgetSegmentLayout.clickX(
            mouse: mouse,
            buttonFrame: frame,
            buttonScreen: window.screen?.frame ?? NSScreen.screens.first { $0.frame.contains(frame.origin) }?.frame,
            mouseScreen: NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }?.frame
        )
    }

    /// Opens the menu under the item, as a click on a menu item would.
    private func openMenu() {
        guard let statusItem, !(snapshot?.menu ?? []).isEmpty else { return }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    func menuDidClose(_: NSMenu) {
        // Tiles take left clicks again once the menu they opened is gone.
        if segmentLayout != nil {
            statusItem?.menu = nil
        }
    }

    /// The tiles are drawn in the menu bar's colours; they're redrawn when it
    /// switches between light and dark.
    ///
    /// Setting the button's image makes it report its appearance again, so
    /// redrawing on every report never stops (it ran a core flat out). Only a
    /// real switch between light and dark redraws, from the tiles already read.
    private func observeAppearance(of button: NSStatusBarButton) {
        guard appearanceObservation == nil else { return }
        appearanceObservation = button.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.segmentLayout != nil, self.isDark != self.drawnDark else { return }
                self.drawSegments()
            }
        }
    }

    private var isDark: Bool {
        statusItem?.button?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    /// Draws the tiles from the snapshot already read.
    private func drawSegments() {
        guard let segments = snapshot?.segments, let layout = segmentLayout, let button = statusItem?.button else { return }
        drawnDark = isDark
        button.image = MenubarWidgetSegmentRenderer.image(segments, layout: layout, colors: snapshot?.colors)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        if let line = visualizer?.statusLine {
            // Only the helper knows whether it hears anything.
            let status = NSMenuItem(title: line, action: nil, keyEquivalent: "")
            status.isEnabled = false
            menu.addItem(status)
            menu.addItem(.separator())
        }
        for entry in snapshot?.menu ?? [] {
            if entry.isSeparator == true {
                menu.addItem(.separator())
                continue
            }
            let item = NSMenuItem(title: entry.title ?? "", action: #selector(chose(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = entry.id
            item.state = entry.isChecked == true ? .on : .off
            item.isEnabled = (entry.isEnabled ?? true) && entry.id != nil
            menu.addItem(item)
        }
    }

    @objc private func chose(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        post(["kind": "menu", "id": id])
    }

    private func post(_ info: [String: Any]) {
        DistributedNotificationCenter.default().postNotificationName(
            MenubarWidgetChannel.eventName(parent: parentBundleIdentifier),
            object: nil,
            userInfo: info.merging(["widget": widget]) { current, _ in current },
            deliverImmediately: true
        )
    }

    // MARK: Lifetime

    /// The widget must not outlive the app that drives it. Watches the
    /// process named by --parent-pid, as the stand-ins do, falling back to
    /// the parent bundle for a helper started by hand.
    private func exitWithParent() {
        let arguments = CommandLine.arguments
        let pidArgument = arguments.firstIndex(of: "--parent-pid").flatMap { index in
            arguments.indices.contains(index + 1) ? pid_t(arguments[index + 1]) : nil
        }
        let candidate = pidArgument.flatMap(NSRunningApplication.init(processIdentifier:))
            ?? NSRunningApplication.runningApplications(withBundleIdentifier: parentBundleIdentifier).first { !$0.isTerminated }
        guard let parent = candidate, parent.bundleIdentifier == parentBundleIdentifier else {
            logger.notice("\(self.parentBundleIdentifier, privacy: .public) is not running; exiting")
            NSApp.terminate(nil)
            return
        }
        self.parent = parent
        parentObservation = parent.observe(\.isTerminated, options: [.initial, .new]) { app, _ in
            guard app.isTerminated else { return }
            Task { @MainActor in NSApp.terminate(nil) }
        }
    }
}
