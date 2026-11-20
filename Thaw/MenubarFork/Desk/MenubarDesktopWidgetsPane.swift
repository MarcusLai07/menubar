//
//  MenubarDesktopWidgetsPane.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import EventKit
import SwiftUI
import ThawUI

/// Settings › Desktop Widgets: a map of the displays to place every desktop
/// widget on, then each widget's own settings. The menu bar's widgets have
/// their own page, Menubar Widgets.
struct MenubarDesktopWidgetsPane: View {
    @Bindable private var desk = MenubarFork.desk
    @Bindable private var visualizer = MenubarFork.visualizer

    private var anyOn: Bool {
        desk.showsServiceStatus || desk.showsConnection || desk.showsTimeline || desk.showsEncore || !visualizer.desktopWidgets.isEmpty
    }

    var body: some View {
        ThawForm {
            ThawSection("Arrange") {
                if anyOn {
                    DeskMapView(desk: desk, visualizer: visualizer)
                        .annotation("Drag a widget to move it, onto any display. Drop the Timeline near the left or right edge of a display. The shaded parts are the menu bar and the Dock.")
                    Toggle("Move widgets on the desktop", isOn: $desk.isMoving)
                        .annotation("Lets you drag the cards and the Visualizer's widgets on the desktop itself. Turn it off afterwards so clicks work again.")
                } else {
                    Text("Turn on a widget below, and it shows up here to place.")
                        .foregroundStyle(ThawInk.supporting)
                }
            }
            ThawSection("YouTube Music") {
                Toggle("Show the YouTube Music player", isOn: $desk.showsEncore)
                    .annotation(
                        "A YouTube Music player on your desktop, showing the same home, search and playlists as music.youtube.com. Resize it to taste; sign in from the player's own menu.",
                        more: "It sits behind your windows and the music keeps playing while it's covered, or you can float it above everything. It keeps a hidden music.youtube.com page running to play the audio. Switching it off hides the player and pauses the music, and keeps you signed in; the menu of the menu bar icon opens it, and its Close YouTube Music stops it."
                    )
            }
            ThawSection("Service Status") {
                Toggle("Show Service Status", isOn: $desk.showsServiceStatus)
                    .annotation("Whether the services you pick are up, from their public status pages, checked every five minutes. Click a service to open its page.")
                if desk.showsServiceStatus {
                    services
                }
            }
            ThawSection("Connection") {
                Toggle("Show Connection", isOn: $desk.showsConnection)
                    .annotation(
                        "Is it you or the internet? Times a ping to your router, a question to its DNS server and a visit to Apple's test page every 30 seconds while you can see it.",
                        more: "The test page is the one macOS itself loads to spot Wi-Fi sign-in pages. Nothing else leaves your Mac."
                    )
            }
            ThawSection("Timeline") {
                Toggle("Show Timeline", isOn: $desk.showsTimeline)
                    .annotation("Today's calendar down one edge of a display, from the top of the screen to the bottom. Point at it to read an event, and click Join for a video call.")
                if desk.showsTimeline {
                    MenubarTimelineSettings(desk: desk)
                }
            }
            ThawSection("Visualizer") {
                visualizerWidgets
            }
        }
    }

    private var services: some View {
        LabeledContent("Services") {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(118), alignment: .leading), count: 3), alignment: .leading, spacing: 6) {
                ForEach(ServiceStatusModel.catalog) { service in
                    Toggle(service.name, isOn: Binding(
                        get: { desk.serviceIDs.contains(service.id) },
                        set: { isOn in
                            if isOn {
                                desk.serviceIDs.insert(service.id)
                            } else {
                                desk.serviceIDs.remove(service.id)
                            }
                        }
                    ))
                    .toggleStyle(.thawCheckbox)
                }
            }
        }
    }

    /// The DeskViz widgets, drawn by the Visualizer's helper from what your Mac plays.
    @ViewBuilder
    private var visualizerWidgets: some View {
        LabeledContent("On the desktop") {
            HStack(spacing: 12) {
                ForEach(MenubarVisualizerDeskWidget.allCases) { widget in
                    Toggle(widget.title, isOn: Binding(
                        get: { visualizer.desktopWidgets.contains(widget) },
                        set: { isOn in
                            if isOn {
                                visualizer.desktopWidgets.insert(widget)
                            } else {
                                visualizer.desktopWidgets.remove(widget)
                            }
                        }
                    ))
                    .toggleStyle(.thawCheckbox)
                }
            }
        }
        .annotation("Live bars for whatever your Mac is playing, on your wallpaper. They pause while covered, and rest when nothing plays. The bars in the menu bar are in Menubar Widgets.")
        if !visualizer.desktopWidgets.isEmpty {
            Picker("Colours", selection: $visualizer.desktopColours) {
                ForEach(MenubarVisualizerDeskColours.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
        }
    }
}

/// The Timeline's own settings, and which calendars it reads.
private struct MenubarTimelineSettings: View {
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
