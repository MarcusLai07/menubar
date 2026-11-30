//
//  MenubarDesktopWidgetsPane.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import EventKit
import SwiftUI
import ThawUI

/// Settings › Desktop Widgets: a map of the displays to place the widgets
/// on, an Edit Widgets button to move and resize them on the desktop itself,
/// tiles to switch each widget on or off, and below, the chosen widget's
/// size, look and own settings. The menu bar's widgets have their own page,
/// Menubar Widgets.
struct MenubarDesktopWidgetsPane: View {
    @Bindable private var desk = MenubarFork.desk
    @Bindable private var visualizer = MenubarFork.visualizer
    /// Follows edit mode wherever it's turned on or off: here, from a
    /// widget's menu, or with Done or Esc on the desktop.
    @AppStorage(MenubarVisualizer.movingKey) private var isEditing = false
    @State private var selection: DeskWidgetID = .serviceStatus

    private var anyOn: Bool {
        DeskWidgetID.allCases.contains { isOn($0) }
    }

    var body: some View {
        ThawForm {
            ThawSection("Arrange") {
                if anyOn {
                    DeskMapView(desk: desk, visualizer: visualizer, selection: $selection)
                        .annotation("Click a widget to set it up, or drag it to move it, onto any display. Drop the Timeline near the left or right edge of a display, and the Aurora on the display it should fill. The shaded parts are the menu bar and the Dock. Each set of displays keeps its own layout, so the widgets go back to where you left them when you plug into another monitor.")
                } else {
                    Text("Switch on a widget below, and it shows up here to place.")
                        .foregroundStyle(ThawInk.supporting)
                }
                LabeledContent("On the desktop") {
                    Button(isEditing ? "Done Editing" : "Edit Widgets") { isEditing.toggle() }
                        .buttonStyle(.settingsGlass)
                }
                .annotation("Drag the widgets on the desktop itself, and resize them by the handles on their edges. Click Done, or press Esc, when you've finished: until then, clicking a widget moves it.")
            }
            ThawSection("Widgets") {
                DeskWidgetTiles(selection: $selection, isOn: isOn, setOn: setOn)
                    .annotation("Switch a widget on or off, and click it to set it up below.")
            }
            DeskWidgetInspector(id: selection, isOn: isOn(selection), desk: desk, visualizer: visualizer)
            ThawSection("Live wallpaper") {
                MenubarLiveWallpaperSettings(wallpaper: MenubarFork.liveWallpaper)
            }
        }
        .onAppear {
            if !isOn(selection), let first = DeskWidgetID.allCases.first(where: isOn) {
                selection = first
            }
        }
    }

    private func isOn(_ id: DeskWidgetID) -> Bool {
        switch id {
        case .serviceStatus: desk.showsServiceStatus
        case .connection: desk.showsConnection
        case .timeline: desk.showsTimeline
        case .encore: desk.showsEncore
        case .bars, .ring, .wave: id.visualizer.map(visualizer.desktopWidgets.contains) ?? false
        case .aurora: visualizer.isAuroraOnDesktop || visualizer.isAwayScreenOn || visualizer.isOnLockScreen
        }
    }

    private func setOn(_ id: DeskWidgetID, _ on: Bool) {
        switch id {
        case .serviceStatus: desk.showsServiceStatus = on
        case .connection: desk.showsConnection = on
        case .timeline: desk.showsTimeline = on
        case .encore: desk.showsEncore = on
        case .bars, .ring, .wave:
            guard let widget = id.visualizer else { return }
            if on {
                visualizer.desktopWidgets.insert(widget)
            } else {
                visualizer.desktopWidgets.remove(widget)
            }
        case .aurora:
            // On: behind the windows and on the lock screen. Off: everywhere.
            // Its own section switches each place, the away screen too.
            visualizer.isAuroraOnDesktop = on
            visualizer.isOnLockScreen = on
            if !on {
                visualizer.isAwayScreenOn = false
            }
        }
        if on { selection = id }
    }
}

extension DeskWidgetID {
    var title: String {
        switch self {
        case .serviceStatus: String(localized: "Service Status")
        case .connection: String(localized: "Connection")
        case .timeline: String(localized: "Timeline")
        case .encore: String(localized: "YouTube Music")
        case .bars, .ring, .wave: visualizer?.title ?? rawValue
        case .aurora: String(localized: "Aurora")
        }
    }

    /// Also its symbol and colour on Settings' map.
    var symbol: String {
        switch self {
        case .serviceStatus: "server.rack"
        case .connection: "network"
        case .timeline: "calendar.day.timeline.left"
        case .encore: "music.note"
        case .bars, .ring, .wave: "waveform"
        case .aurora: "sparkles"
        }
    }

    var color: Color {
        switch self {
        case .serviceStatus: .blue
        case .connection: .teal
        case .timeline: .orange
        case .encore: .pink
        case .bars, .ring, .wave: .purple
        case .aurora: .indigo
        }
    }
}

/// The Timeline's own settings, and which calendars it reads.
struct MenubarTimelineSettings: View {
    @Bindable var desk: MenubarDesk
    @State private var access = TimelineCalendar.access
    @State private var calendars: [TimelineCalendar.Choice] = []
    @State private var displays = DeskDisplays.current()

    /// Stage Manager is on and its strip of recent apps stays on screen.
    private var stageManagerStrip: Bool {
        let manager = UserDefaults(suiteName: "com.apple.WindowManager")
        return manager?.bool(forKey: "GloballyEnabled") == true && manager?.bool(forKey: "AutoHide") != true
    }

    var body: some View {
        Picker("Display", selection: Binding(
            get: { desk.timelineDisplay ?? "" },
            set: { desk.timelineDisplay = $0.isEmpty ? nil : $0 }
        )) {
            Text("Main display").tag("")
            ForEach(displays) { Text($0.name).tag($0.id) }
            if let saved = desk.timelineDisplay, !displays.contains(where: { $0.id == saved }) {
                Text("A display that isn't connected").tag(saved)
            }
        }
        .pickerStyle(.menu)
        .annotation("When its display isn't connected, the Timeline shows on the main display.")
        Picker("Edge", selection: $desk.timelineEdge) {
            ForEach(TimelineEdge.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
        if desk.timelineEdge == .left, stageManagerStrip {
            Text("Stage Manager is on, and its strip of recent apps covers the left edge. The right edge, or another display, keeps the Timeline clear.")
                .font(.callout)
                .foregroundStyle(ThawInk.supporting)
        }
        LabeledContent("Width") {
            HStack(spacing: 8) {
                Slider(
                    value: Binding(get: { Double(desk.timelineWidth) }, set: { desk.timelineWidth = CGFloat($0) }),
                    in: Double(TimelineGeometry.widths.lowerBound) ... Double(TimelineGeometry.widths.upperBound),
                    step: 20
                )
                .frame(width: 200)
                Text(verbatim: "\(Int(desk.timelineWidth)) pt")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .annotation("Wider shows more of each event's title.")
        Picker("Hours", selection: $desk.timelineHours) {
            ForEach(TimelineHours.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
        Toggle("Show event titles", isOn: $desk.timelineShowsTitles)
            .annotation("Off shows every event as Busy, for when you share your screen.")
        LabeledContent("Calendars") {
            if access == .granted {
                calendarList
            } else {
                HStack(spacing: 8) {
                    Text(access == .denied ? "No access to your calendars" : "Not allowed yet")
                        .foregroundStyle(.secondary)
                    Button("Open Privacy Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Calendars") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.settingsGlass)
                }
            }
        }
        .annotation("Events come from every account in the Calendar app, read on your Mac. Declined events are left out.")
        .task {
            // Access can change in System Settings while this is open.
            while !Task.isCancelled {
                refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            displays = DeskDisplays.current()
        }
    }

    private var calendarList: some View {
        LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 4) {
            ForEach(calendars) { calendar in
                Toggle(isOn: Binding(
                    get: { !desk.timelineHiddenCalendars.contains(calendar.id) },
                    set: { isOn in
                        if isOn {
                            desk.timelineHiddenCalendars.remove(calendar.id)
                        } else {
                            desk.timelineHiddenCalendars.insert(calendar.id)
                        }
                    }
                )) {
                    Text(verbatim: calendar.account.isEmpty ? calendar.title : "\(calendar.title) (\(calendar.account))")
                        .lineLimit(1)
                }
                .toggleStyle(.thawCheckbox)
                .help(calendar.account)
            }
        }
    }

    private func refresh() {
        let now = TimelineCalendar.access
        guard now != access || (now == .granted && calendars.isEmpty) else { return }
        access = now
        calendars = TimelineCalendar.calendars(in: EKEventStore())
    }
}

/// The fork's two pages, behind one entry in Settings' page switch so
/// Thaw's file stays as it was.
struct MenubarForkSettingsPane: View {
    let pane: SettingsNavigationIdentifier

    var body: some View {
        if pane == .menubarDesktopWidgets {
            MenubarDesktopWidgetsPane()
        } else {
            MenubarWidgetsSettingsPane()
        }
    }
}
