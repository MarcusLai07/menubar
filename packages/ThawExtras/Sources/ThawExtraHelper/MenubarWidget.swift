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

    enum CodingKeys: String, CodingKey {
        case title, symbol, toolTip, menu
        case hasImage = "image"
        case isTemplate = "template"
    }
}

/// Names and files shared with the app. Must match the app's copy.
enum MenubarWidgetChannel {
    /// How many widget bundles scripts/wrap-extra-helpers.sh builds.
    static let count = 8
    static let rolePrefix = "widget"

    /// The widget number in <app id>.extra.widget<N>, or nil for any other bundle.
    static func widgetNumber(bundleIdentifier: String) -> Int? {
        guard let range = bundleIdentifier.range(of: ExtraRole.bundleInfix + rolePrefix, options: .backwards),
              let number = Int(bundleIdentifier[range.upperBound...]),
              (1 ... count).contains(number)
        else {
            return nil
        }
        return number
    }

    /// Permanent: the agent keys the item's position on it.
    static func autosaveName(widget: Int) -> String {
        "Menubar.Widget.\(widget)"
    }

    static func snapshotFile(parent: String, widget: Int) -> URL {
        SlotStandInChannel.folder(parent: parent).appending(path: "widget\(widget).json")
    }

    static func imageFile(parent: String, widget: Int) -> URL {
        SlotStandInChannel.folder(parent: parent).appending(path: "widget\(widget).png")
    }

    static func updateName(parent: String, widget: Int) -> Notification.Name {
        Notification.Name("\(parent).extra.widget\(widget).update")
    }

    /// Clicks and menu choices, with userInfo `widget`, `kind` ("click" or
    /// "menu"), and `right` and `x` (0…1 across the item) or `id`.
    static func eventName(parent: String) -> Notification.Name {
        Notification.Name("\(parent).extra.widget.event")
    }

    static func read(parent: String, widget: Int) -> MenubarWidgetSnapshot? {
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

    private let widget: Int
    private let parentBundleIdentifier: String
    private let statusItem: NSStatusItem
    private var snapshot: MenubarWidgetSnapshot?
    private let bundleIdentifier: String
    private var parent: NSRunningApplication?
    private var parentObservation: NSKeyValueObservation?
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "ThawExtraHelper", category: "widget")

    /// Starts the widget when this bundle is one. Returns false for every
    /// other bundle, which the stand-in roles handle.
    static func startIfWidget(bundleIdentifier: String) -> Bool {
        guard let widget = MenubarWidgetChannel.widgetNumber(bundleIdentifier: bundleIdentifier),
              let parentID = ExtraRole.parentBundleIdentifier(of: bundleIdentifier)
        else {
            return false
        }
        current = MenubarWidgetHost(widget: widget, parentBundleIdentifier: parentID, bundleIdentifier: bundleIdentifier)
        return true
    }

    private init(widget: Int, parentBundleIdentifier: String, bundleIdentifier: String) {
        self.widget = widget
        self.parentBundleIdentifier = parentBundleIdentifier
        self.bundleIdentifier = bundleIdentifier
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        // Named before the first visibility change, so the agent never
        // records an unnamed placeholder for it.
        let name = MenubarWidgetChannel.autosaveName(widget: widget)
        statusItem.autosaveName = name
        statusItem.behavior = []
        statusItem.button?.setAccessibilityIdentifier(name)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(clicked(_:))
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        exitWithParent()
        observe()
        reload()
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

    /// The app can hide its own bundles, as it does the stand-ins.
    @objc private func applyVisibility() {
        let isHidden = ExtraVisibilityChannel.hiddenBundles(parent: parentBundleIdentifier).contains(bundleIdentifier)
        guard statusItem.isVisible == isHidden else { return }
        statusItem.isVisible = !isHidden
    }

    @objc private func reload() {
        snapshot = MenubarWidgetChannel.read(parent: parentBundleIdentifier, widget: widget)
        guard let button = statusItem.button else { return }
        button.title = snapshot?.title ?? ""
        button.image = image()
        button.imagePosition = button.title.isEmpty ? .imageOnly : (button.image == nil ? .noImage : .imageLeading)
        button.toolTip = snapshot?.toolTip ?? snapshot?.title
        button.setAccessibilityLabel(snapshot?.toolTip ?? snapshot?.title ?? "Menubar")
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
        let width = max(sender.bounds.width, 1)
        let x = event.map { sender.convert($0.locationInWindow, from: nil).x / width } ?? 0.5
        post(["kind": "click", "right": event?.type == .rightMouseUp, "x": Double(min(max(x, 0), 1))])
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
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
