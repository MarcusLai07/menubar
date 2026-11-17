//
//  MenubarWidgets.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import MenuBarModel

/// Hands out the Menubar fork's own menu bar items.
///
/// On macOS 27 items hide and move per owning bundle, so each widget is a
/// helper app of its own (`<app id>.extra.widget<N>`, built by
/// scripts/wrap-extra-helpers.sh). A feature claims a widget, says what it
/// shows, and hears its clicks; releasing it quits the helper. The feature
/// keeps its widget number, and with it its place in the menu bar.
@MainActor
final class MenubarWidgets {
    /// Where a feature first appears; afterwards the person's placement wins.
    private static let firstSection = MenuBarSectionName.visible
    private static let assignmentsKey = "MenubarWidgetAssignments"
    private static let restartLimit = 3
    private static let restartWindow: Duration = .seconds(30)

    /// Adds a newly placed widget to the layout before its helper starts.
    /// Supplied by the app; nil in tests.
    var placeNewWidget: ((_ itemIdentifier: String) -> Void)?

    private let defaults: UserDefaults
    private let log = DiagLog(category: "MenubarWidgets")
    private var handlers: [Int: (MenubarWidgetEvent) -> Void] = [:]
    private var running: [Int: (app: NSRunningApplication, observation: NSKeyValueObservation)] = [:]
    private var restarts: [Int: [ContinuousClock.Instant]] = [:]
    private var lastWritten: [Int: (snapshot: Data, image: Data?)] = [:]
    private var eventObserver: (any NSObjectProtocol)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Starts listening for the helpers' clicks and menu choices.
    func start() {
        guard eventObserver == nil else { return }
        eventObserver = DistributedNotificationCenter.default().addObserver(
            forName: MenubarWidgetChannel.eventName,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let parsed = MenubarWidgetEvent.parse(notification.userInfo)
            MainActor.assumeIsolated {
                guard let parsed else { return }
                self?.handlers[parsed.widget]?(parsed.event)
            }
        }
    }

    // MARK: Claiming

    /// Gives feature its widget and starts its helper.
    ///
    /// - Parameters:
    ///   - feature: A stable name, such as "desktops". It keeps its widget for good.
    ///   - onEvent: Called on the main actor for each click or menu choice.
    /// - Returns: The widget number, or nil when every widget is taken or the
    ///   helper bundle is missing from this build.
    @discardableResult
    func claim(_ feature: String, onEvent: @escaping (MenubarWidgetEvent) -> Void) -> Int? {
        let stored = defaults.dictionary(forKey: Self.assignmentsKey) as? [String: Int] ?? [:]
        guard let assigned = MenubarWidgetAssignments.assign(feature, in: stored) else {
            log.error("No widget left for \(feature)")
            return nil
        }
        let (widget, assignments) = assigned
        guard FileManager.default.fileExists(atPath: MenubarWidgetChannel.bundleURL(widget: widget).path) else {
            log.error("Widget \(widget) is missing from this build")
            return nil
        }
        if assignments != stored {
            defaults.set(assignments, forKey: Self.assignmentsKey)
            placeNewWidget?(MenubarWidgetChannel.itemIdentifier(widget: widget))
        }
        handlers[widget] = onEvent
        Task { await self.open(widget) }
        return widget
    }

    /// The widget a feature was given, if it ever claimed one.
    func widgetNumber(for feature: String) -> Int? {
        (defaults.dictionary(forKey: Self.assignmentsKey) as? [String: Int])?[feature]
    }

    /// Quits the widget's helper. The feature keeps its number for next time.
    func release(_ widget: Int) {
        handlers[widget] = nil
        lastWritten[widget] = nil
        running[widget]?.observation.invalidate()
        running[widget]?.app.terminate()
        running[widget] = nil
    }

    // MARK: Content

    /// Shows snapshot, and image when given, in widget. Unchanged content
    /// isn't written again, so callers may update as often as their data changes.
    func update(_ widget: Int, snapshot: MenubarWidgetSnapshot, image: NSImage? = nil) {
        var snapshot = snapshot
        let png = image.flatMap(Self.pngData)
        snapshot.hasImage = png != nil
        guard let json = try? JSONEncoder().encode(snapshot) else { return }
        if let last = lastWritten[widget], last.snapshot == json, last.image == png {
            return
        }
        do {
            try FileManager.default.createDirectory(at: MenubarWidgetChannel.folder, withIntermediateDirectories: true)
            if let png {
                try png.write(to: MenubarWidgetChannel.imageFile(widget: widget), options: .atomic)
            }
            try json.write(to: MenubarWidgetChannel.snapshotFile(widget: widget), options: .atomic)
        } catch {
            log.error("Couldn't write widget \(widget): \(error.localizedDescription)")
            return
        }
        lastWritten[widget] = (json, png)
        DistributedNotificationCenter.default().postNotificationName(
            MenubarWidgetChannel.updateName(widget: widget),
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    /// PNG at 2x, which the helper draws at the image's point size.
    private static func pngData(_ image: NSImage) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0,
              let rep = NSBitmapImageRep(
                  bitmapDataPlanes: nil,
                  pixelsWide: Int(size.width * 2),
                  pixelsHigh: Int(size.height * 2),
                  bitsPerSample: 8,
                  samplesPerPixel: 4,
                  hasAlpha: true,
                  isPlanar: false,
                  colorSpaceName: .deviceRGB,
                  bytesPerRow: 0,
                  bitsPerPixel: 0
              )
        else {
            return nil
        }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    // MARK: Helpers

    /// Starts the helper, or adopts one already running, and starts it again
    /// if it exits while still claimed (a few times, then gives up).
    private func open(_ widget: Int) async {
        guard handlers[widget] != nil, running[widget] == nil else { return }
        let bundleID = MenubarWidgetChannel.bundleIdentifier(widget: widget)
        let app: NSRunningApplication
        if let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first(where: { !$0.isTerminated }) {
            app = existing
        } else {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            configuration.addsToRecentItems = false
            configuration.promptsUserIfNeeded = false
            configuration.arguments = ["--parent-pid", String(ProcessInfo.processInfo.processIdentifier)]
            do {
                app = try await NSWorkspace.shared.openApplication(
                    at: MenubarWidgetChannel.bundleURL(widget: widget),
                    configuration: configuration
                )
            } catch {
                log.error("Couldn't start widget \(widget): \(error.localizedDescription)")
                return
            }
        }
        guard handlers[widget] != nil else {
            app.terminate()
            return
        }
        let observation = app.observe(\.isTerminated, options: [.new]) { [weak self] app, _ in
            guard app.isTerminated else { return }
            Task { @MainActor in self?.exited(widget, pid: app.processIdentifier) }
        }
        running[widget] = (app, observation)
    }

    private func exited(_ widget: Int, pid: pid_t) {
        guard let entry = running[widget], entry.app.processIdentifier == pid else { return }
        entry.observation.invalidate()
        running[widget] = nil
        guard handlers[widget] != nil else { return }
        let now = ContinuousClock.now
        let recent = (restarts[widget] ?? []).filter { $0.duration(to: now) < Self.restartWindow }
        guard recent.count < Self.restartLimit else {
            log.error("Widget \(widget) keeps exiting; not starting it again")
            return
        }
        restarts[widget] = recent + [now]
        lastWritten[widget] = nil
        Task { await self.open(widget) }
    }
}
