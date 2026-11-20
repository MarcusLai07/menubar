//
//  MenubarDesk.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import Observation

/// Menubar's widgets on the desktop: Service Status, Connection and Timeline.
///
/// Unlike the menu bar widgets, these are drawn by the app itself, in
/// windows of its own just above the desktop icons. Their settings live in
/// the app's defaults, where the Settings process changes them; this hears
/// those changes and shows, updates or closes each widget.
@MainActor
@Observable
final class MenubarDesk {
    static let serviceStatusKey = "menubarDeskServiceStatus"
    static let servicesKey = "menubarDeskServices"
    static let connectionKey = "menubarDeskConnection"
    static let encoreKey = "menubarDeskEncore"
    /// Written by the main app: whether the YouTube Music player runs, shown or hidden.
    static let encoreRunningKey = "menubarDeskEncoreRunning"
    static let timelineKey = "menubarDeskTimeline"
    static let timelineEdgeKey = "menubarDeskTimelineEdge"
    static let timelineDisplayKey = "menubarDeskTimelineDisplay"
    static let timelineHoursKey = "menubarDeskTimelineHours"
    static let timelineTitlesKey = "menubarDeskTimelineTitles"
    static let timelineHiddenCalendarsKey = "menubarDeskTimelineHiddenCalendars"

    @ObservationIgnored private let look = DeskLook()
    @ObservationIgnored private var serviceStatus: ServiceStatusWidget?
    @ObservationIgnored private var connection: ConnectionCheckWidget?
    @ObservationIgnored private var timeline: DayTimelineWidget?
    @ObservationIgnored private var encore: EncoreWidget?
    @ObservationIgnored private var observers: [NSKeyValueObservation] = []
    @ObservationIgnored private var screenObserver: (any NSObjectProtocol)?
    @ObservationIgnored private weak var appState: AppState?

    var showsServiceStatus: Bool {
        get { bool(Self.serviceStatusKey, \.showsServiceStatus) }
        set { set(newValue, Self.serviceStatusKey, \.showsServiceStatus) }
    }

    /// The services Service Status shows, as ids from ServiceStatusModel.catalog.
    var serviceIDs: Set<String> {
        get {
            access(keyPath: \.serviceIDs)
            return ServiceStatusModel.ids(from: UserDefaults.standard.string(forKey: Self.servicesKey))
        }
        set { set(ServiceStatusModel.string(from: newValue), Self.servicesKey, \.serviceIDs) }
    }

    var showsConnection: Bool {
        get { bool(Self.connectionKey, \.showsConnection) }
        set { set(newValue, Self.connectionKey, \.showsConnection) }
    }

    var showsEncore: Bool {
        get { bool(Self.encoreKey, \.showsEncore) }
        set { set(newValue, Self.encoreKey, \.showsEncore) }
    }

    var showsTimeline: Bool {
        get { bool(Self.timelineKey, \.showsTimeline) }
        set { set(newValue, Self.timelineKey, \.showsTimeline) }
    }

    var timelineEdge: TimelineEdge {
        get {
            access(keyPath: \.timelineEdge)
            return UserDefaults.standard.string(forKey: Self.timelineEdgeKey).flatMap(TimelineEdge.init(rawValue:)) ?? .left
        }
        set { set(newValue.rawValue, Self.timelineEdgeKey, \.timelineEdge) }
    }

    /// The display the timeline runs down, by UUID; nil is the main display.
    var timelineDisplay: String? {
        get {
            access(keyPath: \.timelineDisplay)
            return UserDefaults.standard.string(forKey: Self.timelineDisplayKey)
        }
        set {
            withMutation(keyPath: \.timelineDisplay) {
                UserDefaults.standard.set(newValue, forKey: Self.timelineDisplayKey)
            }
            apply()
        }
    }

    var timelineHours: TimelineHours {
        get {
            access(keyPath: \.timelineHours)
            return UserDefaults.standard.string(forKey: Self.timelineHoursKey).flatMap(TimelineHours.init(rawValue:)) ?? .waking
        }
        set { set(newValue.rawValue, Self.timelineHoursKey, \.timelineHours) }
    }

    /// Off shows every event as Busy, for sharing the screen.
    var timelineShowsTitles: Bool {
        get {
            access(keyPath: \.timelineShowsTitles)
            return UserDefaults.standard.object(forKey: Self.timelineTitlesKey) as? Bool ?? true
        }
        set { set(newValue, Self.timelineTitlesKey, \.timelineShowsTitles) }
    }

    var timelineHiddenCalendars: Set<String> {
        get {
            access(keyPath: \.timelineHiddenCalendars)
            return Set(UserDefaults.standard.stringArray(forKey: Self.timelineHiddenCalendarsKey) ?? [])
        }
        set { set(newValue.sorted(), Self.timelineHiddenCalendarsKey, \.timelineHiddenCalendars) }
    }

    /// Shared with the Visualizer's desktop widgets, so one switch moves them all.
    var isMoving: Bool {
        get { bool(MenubarVisualizer.movingKey, \.isMoving) }
        set { set(newValue, MenubarVisualizer.movingKey, \.isMoving) }
    }

    private func bool(_ key: String, _ keyPath: KeyPath<MenubarDesk, Bool>) -> Bool {
        access(keyPath: keyPath)
        return UserDefaults.standard.bool(forKey: key)
    }

    private func set(_ value: Any, _ key: String, _ keyPath: KeyPath<MenubarDesk, some Any>) {
        withMutation(keyPath: keyPath) {
            UserDefaults.standard.set(value, forKey: key)
        }
        apply()
    }

    // MARK: Running

    /// Called in the main app only.
    func start(appState: AppState) {
        self.appState = appState
        observers = [
            observe(\.menubarDeskServiceStatus),
            observe(\.menubarDeskServices),
            observe(\.menubarDeskConnection),
            observe(\.menubarDeskEncore),
            observe(\.menubarDeskPlaceEncore),
            observe(\.menubarDeskTimeline),
            observe(\.menubarDeskTimelineEdge),
            observe(\.menubarDeskTimelineDisplay),
            observe(\.menubarDeskPlaceServiceStatus),
            observe(\.menubarDeskPlaceConnection),
            observe(\.menubarDeskTimelineHours),
            observe(\.menubarDeskTimelineTitles),
            observe(\.menubarDeskTimelineHiddenCalendars),
            observe(\.menubarVisualizerMoving),
            observe(\.menubarThemeWidgetColors),
        ]
        // A display plugged in, unplugged or rearranged: every widget goes back to its place.
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.serviceStatus?.place(force: true)
                self?.connection?.place(force: true)
                self?.encore?.place(force: true)
            }
        }
        apply()
    }

    private func observe(_ keyPath: KeyPath<UserDefaults, some Any>) -> NSKeyValueObservation {
        UserDefaults.standard.observe(keyPath) { [weak self] _, _ in
            Task { @MainActor in self?.apply() }
        }
    }

    /// Shows each widget that's on with the current settings and closes the rest.
    /// Does nothing until start, so the Settings process never draws widgets.
    private func apply() {
        guard appState != nil else { return }
        look.apply(MenubarThemes.widgetColors)
        let moving = isMoving
        if showsServiceStatus {
            let widget = serviceStatus ?? ServiceStatusWidget(look: look) { [weak self] in self?.menuItems(.serviceStatus) ?? [] }
            serviceStatus = widget
            widget.show(ServiceStatusModel.services(from: UserDefaults.standard.string(forKey: Self.servicesKey)), isMoving: moving)
        } else {
            serviceStatus?.close()
            serviceStatus = nil
        }
        if showsConnection {
            let widget = connection ?? ConnectionCheckWidget(look: look) { [weak self] in self?.menuItems(.connection) ?? [] }
            connection = widget
            widget.show(isMoving: moving)
        } else {
            connection?.close()
            connection = nil
        }
        if showsEncore {
            let widget = encore ?? EncoreWidget(look: look) { [weak self] in self?.menuItems(.encore) ?? [] }
            encore = widget
            widget.show(isMoving: moving)
        } else {
            // Hidden, not closed: the music pauses and the sign-in stays until Close YouTube Music.
            encore?.hide()
        }
        noteEncoreRunning()
        if showsTimeline {
            let widget = timeline ?? DayTimelineWidget(look: look) { [weak self] in self?.menuItems(.timeline) ?? [] }
            timeline = widget
            widget.show(DayTimelineWidget.Options(
                display: timelineDisplay,
                edge: timelineEdge,
                hours: timelineHours,
                showsTitles: timelineShowsTitles,
                hiddenCalendars: timelineHiddenCalendars
            ))
        } else {
            timeline?.close()
            timeline = nil
        }
    }

    // MARK: YouTube Music

    /// Stops the YouTube Music player for good, shown or hidden: its hidden
    /// page, its audio and its window. Switching it off only hides it.
    func closeEncore() {
        encore?.close()
        encore = nil
        noteEncoreRunning()
        if showsEncore { showsEncore = false }
    }

    /// Tells the Settings process, through the defaults, whether the player
    /// runs, so Privacy lists it while it's hidden too.
    private func noteEncoreRunning() {
        let running = encore != nil
        if UserDefaults.standard.bool(forKey: Self.encoreRunningKey) != running {
            UserDefaults.standard.set(running, forKey: Self.encoreRunningKey)
        }
    }

    /// Adds the fork's entries to the menu of Menubar's own menu bar icon, in
    /// a group of their own above the one that ends with Quit: Open YouTube
    /// Music while the player isn't on the desktop, and Close YouTube Music
    /// while it runs, shown or hidden. A hidden player gets both.
    func addingControlMenuItems(to menu: NSMenu) -> NSMenu {
        var items: [NSMenuItem] = []
        if !showsEncore {
            items.append(DeskMenu.item(String(localized: "Open YouTube Music")) { [weak self] in self?.showsEncore = true })
        }
        if encore != nil {
            items.append(DeskMenu.item(String(localized: "Close YouTube Music")) { [weak self] in self?.closeEncore() })
        }
        guard !items.isEmpty else { return menu }
        let index = menu.items.lastIndex(where: \.isSeparatorItem) ?? menu.items.count
        for item in items.reversed() {
            menu.insertItem(item, at: index)
        }
        menu.insertItem(.separator(), at: index)
        return menu
    }

    // MARK: Menus

    enum Widget {
        case serviceStatus
        case connection
        case timeline
        case encore
    }

    /// The entries at the end of every desktop widget's right-click menu.
    private func menuItems(_ widget: Widget) -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        if widget != .timeline {
            let move = DeskMenu.item(String(localized: "Move Desktop Widgets")) { [weak self] in self?.isMoving.toggle() }
            move.state = isMoving ? .on : .off
            items.append(move)
        }
        items.append(DeskMenu.item(String(localized: "Widget Settings…"), symbol: "gearshape") { [weak self] in
            guard let appState = self?.appState else { return }
            appState.navigationState.settingsNavigationIdentifier = .menubarDesktopWidgets
            appState.activate(withPolicy: appState.userWindowActivationPolicy)
            appState.openWindow(.settings)
        })
        items.append(DeskMenu.item(String(localized: "Remove from Desktop"), symbol: "xmark.circle") { [weak self] in
            switch widget {
            case .serviceStatus: self?.showsServiceStatus = false
            case .connection: self?.showsConnection = false
            case .timeline: self?.showsTimeline = false
            case .encore: self?.showsEncore = false
            }
        })
        return items
    }
}

extension UserDefaults {
    // By key path, so changes made in the Settings process can be observed.
    // Each is named after its key in MenubarDesk.
    @objc dynamic var menubarDeskServiceStatus: Bool {
        bool(forKey: MenubarDesk.serviceStatusKey)
    }

    @objc dynamic var menubarDeskServices: String? {
        string(forKey: MenubarDesk.servicesKey)
    }

    @objc dynamic var menubarDeskConnection: Bool {
        bool(forKey: MenubarDesk.connectionKey)
    }

    @objc dynamic var menubarDeskEncore: Bool {
        bool(forKey: MenubarDesk.encoreKey)
    }

    @objc dynamic var menubarDeskPlaceEncore: String? {
        string(forKey: DeskCardKind.encore.placeKey)
    }

    @objc dynamic var menubarDeskTimeline: Bool {
        bool(forKey: MenubarDesk.timelineKey)
    }

    @objc dynamic var menubarDeskTimelineEdge: String? {
        string(forKey: MenubarDesk.timelineEdgeKey)
    }

    @objc dynamic var menubarDeskTimelineDisplay: String? {
        string(forKey: MenubarDesk.timelineDisplayKey)
    }

    @objc dynamic var menubarDeskPlaceServiceStatus: String? {
        string(forKey: DeskCardKind.serviceStatus.placeKey)
    }

    @objc dynamic var menubarDeskPlaceConnection: String? {
        string(forKey: DeskCardKind.connection.placeKey)
    }

    @objc dynamic var menubarDeskTimelineHours: String? {
        string(forKey: MenubarDesk.timelineHoursKey)
    }

    @objc dynamic var menubarDeskTimelineTitles: Any? {
        object(forKey: MenubarDesk.timelineTitlesKey)
    }

    @objc dynamic var menubarDeskTimelineHiddenCalendars: [String]? {
        stringArray(forKey: MenubarDesk.timelineHiddenCalendarsKey)
    }
}
