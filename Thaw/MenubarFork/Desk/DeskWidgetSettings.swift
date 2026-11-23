//
//  DeskWidgetSettings.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import SwiftUI
import ThawUI

/// A tile for each widget: its symbol, its name and its switch. The chosen
/// one, set up below, has an accent ring.
struct DeskWidgetTiles: View {
    @Binding var selection: DeskWidgetID
    var isOn: (DeskWidgetID) -> Bool
    var setOn: (DeskWidgetID, Bool) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 10)], spacing: 10) {
            ForEach(DeskWidgetID.allCases) { id in
                tile(id)
            }
        }
        .padding(.vertical, 2)
    }

    private func tile(_ id: DeskWidgetID) -> some View {
        let isSelected = selection == id
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: id.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isOn(id) ? id.color : Color.secondary)
                Spacer(minLength: 4)
                Toggle(id.title, isOn: Binding(get: { isOn(id) }, set: { setOn(id, $0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            Text(id.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isOn(id) ? Color.primary : Color.secondary)
                .lineLimit(1)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.6)))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture { selection = id }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The chosen widget's own section: its size, its look and its settings.
struct DeskWidgetInspector: View {
    var id: DeskWidgetID
    var isOn: Bool
    @Bindable var desk: MenubarDesk
    @Bindable var visualizer: MenubarVisualizer
    @AppStorage(MenubarDesk.servicesKey) private var services: String?

    var body: some View {
        ThawSection {
            Label(id.title, systemImage: id.symbol)
        } content: {
            if !isOn, id.isOnDesktop {
                Text("\(id.title) is off. Switch it on above to put it on your desktop.")
                    .foregroundStyle(ThawInk.supporting)
            }
            if id.isOnDesktop, id != .timeline {
                sizeRow
            }
            if id.isOnDesktop {
                lookRows
            }
            options
        }
    }

    // MARK: Size

    /// Read every second: the widget is resized on the desktop, in the main app.
    private var sizeRow: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            LabeledContent("Size") {
                HStack(spacing: 10) {
                    Text(verbatim: "\(Int(currentSize.width)) × \(Int(currentSize.height)) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Button("Reset") { resetSize() }
                        .buttonStyle(.settingsGlass)
                        .disabled(!isResized)
                }
            }
        }
        .annotation("Resize it by the handles on its edges, with Edit Widgets.")
    }

    private var cardKind: DeskCardKind? {
        switch id {
        case .serviceStatus: .serviceStatus
        case .connection: .connection
        case .encore: .encore
        default: nil
        }
    }

    private var currentSize: CGSize {
        switch id {
        case .serviceStatus: ServiceStatusWidget.size(rows: ServiceStatusModel.services(from: services).count)
        case .connection: ConnectionCheckWidget.size
        case .encore: EncoreWidget.size
        case .bars, .ring, .wave: id.visualizer.map { DeskVisualizerPlaces.frame($0, displays: DeskDisplays.current()).size } ?? .zero
        case .timeline, .aurora: .zero
        }
    }

    private var isResized: Bool {
        if let cardKind {
            return UserDefaults.standard.string(forKey: cardKind.sizeKey) != nil
        }
        return id.visualizer.map { currentSize != $0.deskSize } ?? false
    }

    /// Back to the size it started at, keeping its top-left corner.
    private func resetSize() {
        if let cardKind {
            UserDefaults.standard.removeObject(forKey: cardKind.sizeKey)
        } else if let widget = id.visualizer {
            let frame = DeskVisualizerPlaces.frame(widget, displays: DeskDisplays.current())
            let size = widget.deskSize
            MenubarVisualizer.requestPlace(widget, frame: CGRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height))
        }
    }

    // MARK: Look

    @ViewBuilder
    private var lookRows: some View {
        let look = desk.look(of: id)
        LabeledContent("Opacity") {
            HStack(spacing: 8) {
                Slider(value: lookBinding(\.opacity), in: DeskWidgetLook.opacities, step: 0.05)
                    .frame(width: 200)
                Text(verbatim: "\(Int((look.opacity * 100).rounded()))%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        if id.hasBlur {
            Toggle("Frosted glass", isOn: lookBinding(\.blur))
                .annotation("Blurs the wallpaper behind the card. Off, the card sits on a plain tint.")
        }
        if id.hasAccent {
            Toggle("Own accent colour", isOn: Binding(
                get: { desk.look(of: id).accent != nil },
                set: { own in
                    var look = desk.look(of: id)
                    look.accent = own ? (look.accent ?? "#0A84FF") : nil
                    desk.setLook(look, of: id)
                }
            ))
            .annotation(id == .timeline
                ? "Colours the line for now and the event card's button, instead of the theme's accent."
                : "Colours the card's title, instead of the theme's grey.")
            if let hex = look.accent {
                ColorPicker(
                    "Accent",
                    selection: Binding(
                        get: { MenubarThemeColor.color(hex).map { Color(cgColor: $0) } ?? .accentColor },
                        set: { color in
                            var look = desk.look(of: id)
                            // #RRGGBB: the picker offers no opacity, so any alpha byte is dropped.
                            look.accent = MenubarThemeColor.hex(NSColor(color).cgColor).map { String($0.prefix(7)) }
                            desk.setLook(look, of: id)
                        }
                    ),
                    supportsOpacity: false
                )
            }
        }
    }

    private func lookBinding<Value>(_ keyPath: WritableKeyPath<DeskWidgetLook, Value>) -> Binding<Value> {
        Binding(
            get: { desk.look(of: id)[keyPath: keyPath] },
            set: { value in
                var look = desk.look(of: id)
                look[keyPath: keyPath] = value
                desk.setLook(look, of: id)
            }
        )
    }

    // MARK: Options

    @ViewBuilder
    private var options: some View {
        switch id {
        case .serviceStatus:
            servicesGrid
                .annotation("Whether the services you pick are up, from their public status pages, checked every five minutes. Click a service to open its page.")
        case .connection:
            Text("Is it you or the internet? Times a ping to your router, a question to its DNS server and a visit to Apple's test page every 30 seconds while you can see it. The test page is the one macOS itself loads to spot Wi-Fi sign-in pages; nothing else leaves your Mac.")
                .foregroundStyle(ThawInk.supporting)
        case .timeline:
            MenubarTimelineSettings(desk: desk)
        case .encore:
            Text("A YouTube Music player on your desktop, showing the same home, search and playlists as music.youtube.com. Sign in from the player's own menu. Switching it off hides it and pauses the music, and keeps you signed in; the menu of the menu bar icon opens it again, and its Close YouTube Music stops it.")
                .foregroundStyle(ThawInk.supporting)
        case .bars, .ring, .wave:
            Picker("Colours", selection: $visualizer.desktopColours) {
                ForEach(MenubarVisualizerDeskColours.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            .annotation("Live bars for whatever your Mac is playing, on your wallpaper; the colours are shared by all three and the Aurora. They pause while covered, and rest when nothing plays. The bars in the menu bar are in Menubar Widgets.")
        case .aurora:
            MenubarAuroraSettings(visualizer: visualizer)
        }
    }

    private var servicesGrid: some View {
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
}
