//
//  MenubarWidgets.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import MenuBarModel

/// Runs Menubar's own widgets as menu bar items.
///
/// On macOS 27 items hide and move per owning bundle, so each widget is a
/// helper app of its own (`<app id>.extra.<kind>`, built by
/// scripts/wrap-extra-helpers.sh and named after the widget). A feature
/// claims its widget, says what it shows, and hears its clicks; releasing it
/// quits the helper.
@MainActor
final class MenubarWidgets {
    /// Widgets that have been placed once; afterwards the person's placement wins.
    private static let placedKey = "MenubarWidgetsPlaced"
    private static let restartLimit = 3
    private static let restartWindow: Duration = .seconds(30)

    /// Adds a widget to the layout before its helper first starts. Supplied
    /// by the app; nil in tests.
    var placeNewWidget: ((_ itemIdentifier: String) -> Void)?

    private let defaults: UserDefaults
    private let log = DiagLog(category: "MenubarWidgets")
    private var handlers: [MenubarWidgetKind: (MenubarWidgetEvent) -> Void] = [:]
    private var running: [MenubarWidgetKind: (app: NSRunningApplication, observation: NSKeyValueObservation)] = [:]
    private var restarts: [MenubarWidgetKind: [ContinuousClock.Instant]] = [:]
    private var lastWritten: [MenubarWidgetKind: (snapshot: Data, image: Data?)] = [:]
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

    func isClaimed(_ kind: MenubarWidgetKind) -> Bool {
        handlers[kind] != nil
    }

    // MARK: Claiming

    /// Starts kind's helper and sends its clicks and menu choices to onEvent.
    ///
    /// - Returns: false when the helper is missing from this build.
    @discardableResult
    func claim(_ kind: MenubarWidgetKind, onEvent: @escaping (MenubarWidgetEvent) -> Void) -> Bool {
        guard FileManager.default.fileExists(atPath: MenubarWidgetChannel.bundleURL(kind).path) else {
            log.error("\(kind.name) is missing from this build")
            return false
        }
        var placed = Set(defaults.stringArray(forKey: Self.placedKey) ?? [])
        if placed.insert(kind.rawValue).inserted {
            defaults.set(Array(placed).sorted(), forKey: Self.placedKey)
            placeNewWidget?(MenubarWidgetChannel.itemIdentifier(kind))
        }
        handlers[kind] = onEvent
        Task { await self.open(kind) }
        return true
    }

    /// Quits kind's helper, taking it off the menu bar.
    func release(_ kind: MenubarWidgetKind) {
        handlers[kind] = nil
        lastWritten[kind] = nil
        running[kind]?.observation.invalidate()
        running[kind]?.app.terminate()
        running[kind] = nil
    }

    // MARK: Content

    /// Shows snapshot, and image when given, in kind's item. Unchanged
    /// content isn't written again, so callers may update as often as their data changes.
    func update(_ kind: MenubarWidgetKind, snapshot: MenubarWidgetSnapshot, image: NSImage? = nil) {
        var snapshot = snapshot
        let png = image.flatMap(Self.pngData)
        snapshot.hasImage = png != nil
        guard let json = try? JSONEncoder().encode(snapshot) else { return }
        if let last = lastWritten[kind], last.snapshot == json, last.image == png {
            return
        }
        do {
            try FileManager.default.createDirectory(at: MenubarWidgetChannel.folder, withIntermediateDirectories: true)
            if let png {
                try png.write(to: MenubarWidgetChannel.imageFile(kind), options: .atomic)
            }
            try json.write(to: MenubarWidgetChannel.snapshotFile(kind), options: .atomic)
        } catch {
            log.error("Couldn't write \(kind.name): \(error.localizedDescription)")
            return
        }
        lastWritten[kind] = (json, png)
        DistributedNotificationCenter.default().postNotificationName(
            MenubarWidgetChannel.updateName(kind),
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    /// PNG at 2x, which the helper draws at the image's point size.
    static func pngData(_ image: NSImage) -> Data? {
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

    // MARK: Cleanup

    /// Removes what the numbered widget slots of earlier builds left behind:
    /// their saved slots, the demo's switch, their data files, and their rows
    /// in the layout.
    static func removeNumberedWidgetLeftovers(defaults: UserDefaults = .standard, controller: (any MenuBarSectionControlling)?) {
        defaults.removeObject(forKey: "MenubarWidgetAssignments")
        defaults.removeObject(forKey: "MenubarWidgetDemo")
        let files = (try? FileManager.default.contentsOfDirectory(at: MenubarWidgetChannel.folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix("widget") {
            try? FileManager.default.removeItem(at: file)
        }
        guard let controller else { return }
        let stale = "\(ThawMenuBarIdentity.bundleIdentifier).extra.widget"
        for (section, order) in controller.sectionItemOrder where order.contains(where: { $0.hasPrefix(stale) }) {
            controller.setSectionOrder(order.filter { !$0.hasPrefix(stale) }, for: section)
        }
    }

    // MARK: Helpers

    /// Starts the helper, or adopts one already running, and starts it again
    /// if it exits while still claimed (a few times, then gives up).
    private func open(_ kind: MenubarWidgetKind) async {
        guard handlers[kind] != nil, running[kind] == nil else { return }
        let bundleID = MenubarWidgetChannel.bundleIdentifier(kind)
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
                app = try await NSWorkspace.shared.openApplication(at: MenubarWidgetChannel.bundleURL(kind), configuration: configuration)
            } catch {
                log.error("Couldn't start \(kind.name): \(error.localizedDescription)")
                return
            }
        }
        guard handlers[kind] != nil else {
            app.terminate()
            return
        }
        let observation = app.observe(\.isTerminated, options: [.new]) { [weak self] app, _ in
            guard app.isTerminated else { return }
            Task { @MainActor in self?.exited(kind, pid: app.processIdentifier) }
        }
        running[kind] = (app, observation)
    }

    private func exited(_ kind: MenubarWidgetKind, pid: pid_t) {
        guard let entry = running[kind], entry.app.processIdentifier == pid else { return }
        entry.observation.invalidate()
        running[kind] = nil
        guard handlers[kind] != nil else { return }
        let now = ContinuousClock.now
        let recent = (restarts[kind] ?? []).filter { $0.duration(to: now) < Self.restartWindow }
        guard recent.count < Self.restartLimit else {
            log.error("\(kind.name) keeps exiting; not starting it again")
            return
        }
        restarts[kind] = recent + [now]
        lastWritten[kind] = nil
        Task { await self.open(kind) }
    }
}
