//
//  DayTimelineWidget.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import EventKit
import Observation
import SwiftUI

/// What the timeline shows.
@MainActor
@Observable
final class TimelineBoard {
    enum Access {
        case granted
        case notAsked
        case denied
    }

    var events: [TimelineEvent] = []
    var now = Date()
    var hours: TimelineHours = .waking
    var edge: TimelineEdge = .left
    var showsTitles = true
    var access: Access = .notAsked
    /// The event the pointer is on, and the height its card is centred on.
    var hovered: TimelineEvent?
    var cardAnchorY: CGFloat = 0
    /// The pointer's height over the ruler, which magnifies the marks near it.
    var pointerY: CGFloat?
}

/// Reads today's events from the Mac's calendars: iCloud, Google, Exchange
/// and any other account added in System Settings. Declined events are left out.
@MainActor
final class TimelineCalendar {
    let store = EKEventStore()

    static var access: TimelineBoard.Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    func requestAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            store.requestFullAccessToEvents { granted, _ in
                continuation.resume(returning: granted)
            }
        }
    }

    func events(on day: Date, hiding hidden: Set<String>, calendar: Calendar) -> [TimelineEvent] {
        guard Self.access == .granted else { return [] }
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        let calendars = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        return store.events(matching: predicate).compactMap(Self.timelineEvent)
    }

    static func timelineEvent(_ event: EKEvent) -> TimelineEvent? {
        if event.attendees?.first(where: \.isCurrentUser)?.participantStatus == .declined {
            return nil
        }
        guard let start = event.startDate, let end = event.endDate else { return nil }
        let location = event.location.flatMap { $0.isEmpty ? nil : $0 }
        return TimelineEvent(
            // A repeating event's occurrences share an identifier.
            id: "\(event.eventIdentifier ?? UUID().uuidString)@\(Int(start.timeIntervalSince1970))",
            title: event.title ?? String(localized: "Untitled"),
            start: start,
            end: end,
            isAllDay: event.isAllDay,
            colorHex: event.calendar?.cgColor.flatMap(MenubarThemeColor.hex),
            calendar: event.calendar?.title ?? "",
            location: location,
            joinURL: DayTimelineModel.joinURL(in: [event.url?.absoluteString, location, event.notes])
        )
    }

    struct Choice: Identifiable, Equatable {
        var id: String
        var title: String
        var account: String
    }

    /// Every calendar, for the show and hide list in Settings.
    static func calendars(in store: EKEventStore) -> [Choice] {
        guard access == .granted else { return [] }
        return store.calendars(for: .event)
            .map { Choice(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "") }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
    }
}

/// Timeline: today's calendar as a ruler down one screen edge, from the top
/// of the screen to the bottom. Events sit at their times in their
/// calendars' colours, a line marks now, and pointing at the ruler opens a
/// card with the event and a Join button for video calls.
///
/// Only the ruler takes the pointer; the rest of the strip is clear, so
/// clicks there reach the desktop. It moves its line each minute while it
/// can be seen and reads the calendars again when they change.
@MainActor
final class DayTimelineWidget {
    struct Options: Equatable {
        /// The display's UUID; nil, or one not connected, is the main display.
        var display: String?
        var edge: TimelineEdge
        /// The strip's width, in points.
        var width: CGFloat
        var hours: TimelineHours
        var showsTitles: Bool
        var hiddenCalendars: Set<String>
    }

    private let board = TimelineBoard()
    private let look: DeskLook
    private let menu: () -> [NSMenuItem]
    private let calendarStore = TimelineCalendar()
    private var panel: DeskPanel?
    private var options: Options?
    private var ticker: Task<Void, Never>?
    private var hoverWatch: Timer?
    private var observers: [(NotificationCenter, any NSObjectProtocol)] = []
    private var loadedDay: Date?
    /// The read waiting for a burst of calendar changes to end.
    private var pendingReload: Task<Void, Never>?
    /// The calendars changed while the strip was covered; read them once it's seen.
    private var calendarIsStale = false

    init(look: DeskLook, menu: @escaping () -> [NSMenuItem]) {
        self.look = look
        self.menu = menu
    }

    func show(_ options: Options) {
        let changed = options != self.options
        self.options = options
        board.edge = options.edge
        board.hours = options.hours
        board.showsTitles = options.showsTitles
        if panel == nil {
            makePanel()
            observe()
            askForAccessIfNeeded()
        } else {
            panel?.setFrame(stripFrame())
            panel?.setEditEdges(Self.innerEdge(options.edge))
        }
        if changed {
            reload()
        }
    }

    /// While widgets are being edited, the strip's inner edge takes a grip
    /// that sets its width; the strip itself stays on its display's edge.
    func setMoving(_ moving: Bool) {
        panel?.setMoving(moving)
    }

    /// The edge facing the middle of the display, the one that widens the strip.
    static func innerEdge(_ edge: TimelineEdge) -> DeskEdges {
        edge == .left ? .right : .left
    }

    func close() {
        ticker?.cancel()
        ticker = nil
        pendingReload?.cancel()
        pendingReload = nil
        stopHoverWatch()
        for (center, observer) in observers {
            center.removeObserver(observer)
        }
        observers = []
        panel?.close()
        panel = nil
        options = nil
    }

    private func stripFrame() -> CGRect {
        let display = DeskPlacement.timelineDisplay(options?.display, in: DeskDisplays.current())
        let area = display?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        return DeskPlacement.edgeFrame(board.edge, width: options?.width ?? TimelineGeometry.defaultWidth, in: area)
    }

    private func makePanel() {
        let host = DeskHostingView(rootView: DayTimelineView(board: board, look: look, allowAccess: { [weak self] in self?.allowAccess() }))
        host.contextMenu = { [weak self] in self?.contextMenu() }
        host.onPointer = { [weak self] point in self?.pointerMoved(point) }
        let widths = TimelineGeometry.widths
        let panel = DeskPanel(
            frame: stripFrame(),
            isMovable: false,
            content: host,
            editEdges: Self.innerEdge(board.edge),
            showsOutline: false,
            minSize: CGSize(width: widths.lowerBound, height: 0),
            maxSize: CGSize(width: widths.upperBound, height: 100_000)
        )
        panel.onVisibilityChange = { [weak self] _ in self?.visibilityChanged() }
        // Saved where Settings' Width slider saves it; MenubarDesk then puts the strip back on its edge.
        panel.onResized = { frame in
            UserDefaults.standard.set(Double(frame.width.rounded()), forKey: MenubarDesk.timelineWidthKey)
        }
        self.panel = panel
        visibilityChanged()
    }

    private func observe() {
        let center = NotificationCenter.default
        addObserver(center, .EKEventStoreChanged) { $0.calendarChanged() }
        addObserver(center, .NSSystemClockDidChange) { $0.tick() }
        addObserver(center, .NSSystemTimeZoneDidChange) { $0.tick() }
        addObserver(center, NSApplication.didChangeScreenParametersNotification) { $0.panel?.setFrame($0.stripFrame()) }
        addObserver(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification) { $0.tick() }
    }

    private func addObserver(_ center: NotificationCenter, _ name: Notification.Name, action: @escaping @MainActor @Sendable (DayTimelineWidget) -> Void) {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self {
                    action(self)
                }
            }
        }
        observers.append((center, observer))
    }

    // MARK: Calendar

    private func askForAccessIfNeeded() {
        board.access = TimelineCalendar.access
        guard board.access == .notAsked else { return }
        Task { [weak self] in
            guard let self else { return }
            _ = await calendarStore.requestAccess()
            reload()
        }
    }

    /// From the strip's own button: asks when macOS hasn't yet, otherwise
    /// opens the Calendars privacy settings, where access is turned on.
    private func allowAccess() {
        if TimelineCalendar.access == .notAsked {
            askForAccessIfNeeded()
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Calendar sync sends changes in bursts, so they're read a second after the
    /// last. While the strip is covered they wait until it can be seen.
    private func calendarChanged() {
        guard let panel, panel.isVisible else {
            calendarIsStale = true
            return
        }
        pendingReload?.cancel()
        pendingReload = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.reload()
        }
    }

    private func reload() {
        calendarIsStale = false
        pendingReload?.cancel()
        pendingReload = nil
        board.access = TimelineCalendar.access
        board.now = Date()
        loadedDay = Calendar.current.startOfDay(for: board.now)
        board.events = calendarStore.events(on: board.now, hiding: options?.hiddenCalendars ?? [], calendar: .current)
        if let hovered = board.hovered, !board.events.contains(where: { $0.id == hovered.id }) {
            clearHover()
        }
    }

    // MARK: Time

    /// Moves the line to now, and reads the calendars again on a new day.
    private func tick() {
        let now = Date()
        if loadedDay != Calendar.current.startOfDay(for: now) {
            reload()
        } else {
            board.now = now
        }
    }

    /// Ticks on each minute while the strip can be seen.
    private func visibilityChanged() {
        ticker?.cancel()
        ticker = nil
        guard let panel, panel.isVisible else { return }
        if calendarIsStale {
            reload()
        } else {
            tick()
        }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                let second = Calendar.current.component(.second, from: Date())
                try? await Task.sleep(for: .seconds(60 - second))
                guard !Task.isCancelled else { return }
                self?.tick()
            }
        }
    }

    // MARK: Pointer

    private var geometry: TimelineGeometry {
        TimelineGeometry(edge: board.edge, size: panel?.frame.size ?? .zero)
    }

    private var scale: TimelineScale {
        let allDay = board.events.count(where: \.isAllDay)
        return geometry.scale(day: board.now, hours: board.hours, calendar: .current, allDayCount: allDay)
    }

    /// On the ruler, the event at the pointer's time gets its card. On the
    /// card, it stays. A pointer that leaves is caught by the hover watch.
    private func pointerMoved(_ point: CGPoint?) {
        guard let point else { return }
        if board.hovered != nil, geometry.cardFrame(atY: board.cardAnchorY).contains(point) {
            return
        }
        guard geometry.isInBand(point.x) else { return }
        board.pointerY = point.y
        let shown = DayTimelineModel.shown(board.events, in: scale)
        let event = DayTimelineModel.event(atY: point.y, in: shown, scale: scale, tolerance: 8)
        if event?.id != board.hovered?.id {
            board.hovered = event
            board.cardAnchorY = event.map { max(scale.y($0.start), scale.top) } ?? point.y
        }
        startHoverWatch()
    }

    /// Clicks pass through the clear parts of the strip, and so may the
    /// pointer leaving it, so where it went is checked a few times a second
    /// while a card shows, and the card closes once it's off the ruler and card.
    private func startHoverWatch() {
        guard hoverWatch == nil else { return }
        hoverWatch = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPointer() }
        }
    }

    private func stopHoverWatch() {
        hoverWatch?.invalidate()
        hoverWatch = nil
    }

    private func checkPointer() {
        guard let frame = panel?.frame else { return clearHover() }
        let mouse = NSEvent.mouseLocation
        let point = CGPoint(x: mouse.x - frame.minX, y: frame.maxY - mouse.y)
        let onCard = board.hovered != nil && geometry.cardFrame(atY: board.cardAnchorY).contains(point)
        let onRuler = geometry.isInBand(point.x) && point.y >= 0 && point.y <= frame.height
        if !onCard, !onRuler {
            clearHover()
        }
    }

    private func clearHover() {
        stopHoverWatch()
        board.hovered = nil
        board.pointerY = nil
    }

    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(DeskMenu.item(String(localized: "Open Calendar"), symbol: "calendar") {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
        })
        menu.addItem(.separator())
        for item in self.menu() {
            menu.addItem(item)
        }
        return menu
    }
}
