//
//  MenubarVisualizer.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import Observation

/// Visualizer: live bars for whatever the Mac is playing, in a Menubar widget.
///
/// The helper does the work itself: it listens to the system's sound output
/// through a Core Audio tap, runs the FFT and moves Core Animation bars, so
/// nothing crosses between the processes per frame. This side only switches
/// it on, places it and sends its settings in the widget snapshot. It sits
/// with the menu bar's items; the left side isn't offered, because the left
/// panel is drawn by the app.
@MainActor
@Observable
final class MenubarVisualizer {
    static let enabledKey = "menubarVisualizerEnabled"
    static let styleKey = "menubarVisualizerStyle"
    static let sizeKey = "menubarVisualizerSize"
    static let colourKey = "menubarVisualizerColour"

    @ObservationIgnored private weak var widgets: MenubarWidgets?
    @ObservationIgnored private var isShown = false
    @ObservationIgnored private var observers: [NSKeyValueObservation] = []

    var isEnabled: Bool {
        get {
            access(keyPath: \.isEnabled)
            return UserDefaults.standard.bool(forKey: Self.enabledKey)
        }
        set {
            withMutation(keyPath: \.isEnabled) {
                UserDefaults.standard.set(newValue, forKey: Self.enabledKey)
            }
            applyEnabled()
        }
    }

    var style: MenubarVisualizerStyle {
        get {
            access(keyPath: \.style)
            return UserDefaults.standard.string(forKey: Self.styleKey).flatMap(MenubarVisualizerStyle.init(rawValue:)) ?? .spectrum
        }
        set {
            withMutation(keyPath: \.style) {
                UserDefaults.standard.set(newValue.rawValue, forKey: Self.styleKey)
            }
            refresh()
        }
    }

    var size: MenubarVisualizerSize {
        get {
            access(keyPath: \.size)
            return UserDefaults.standard.string(forKey: Self.sizeKey).flatMap(MenubarVisualizerSize.init(rawValue:)) ?? .compact
        }
        set {
            withMutation(keyPath: \.size) {
                UserDefaults.standard.set(newValue.rawValue, forKey: Self.sizeKey)
            }
            refresh()
        }
    }

    var colour: MenubarVisualizerColour {
        get {
            access(keyPath: \.colour)
            return UserDefaults.standard.string(forKey: Self.colourKey).flatMap(MenubarVisualizerColour.init(rawValue:)) ?? .menuBar
        }
        set {
            withMutation(keyPath: \.colour) {
                UserDefaults.standard.set(newValue.rawValue, forKey: Self.colourKey)
            }
            refresh()
        }
    }

    /// Called in the main app only. The settings can also change in the
    /// Settings process, and the theme's colours with a new theme; this hears both.
    func start(widgets: MenubarWidgets) {
        self.widgets = widgets
        observers = [
            observe(\.menubarVisualizerEnabled),
            observe(\.menubarVisualizerStyle),
            observe(\.menubarVisualizerSize),
            observe(\.menubarVisualizerColour),
            observe(\.menubarThemeWidgetColors),
        ]
        applyEnabled()
    }

    private func observe(_ keyPath: KeyPath<UserDefaults, some Any>) -> NSKeyValueObservation {
        UserDefaults.standard.observe(keyPath) { [weak self] _, _ in
            Task { @MainActor in self?.applyEnabled() }
        }
    }

    private func applyEnabled() {
        if isEnabled {
            show()
        } else {
            hide()
        }
    }

    private func show() {
        guard !isShown else {
            refresh()
            return
        }
        guard let widgets, widgets.claim(.visualizer, onEvent: { [weak self] event in self?.handle(event) }) else { return }
        isShown = true
        refresh()
    }

    private func hide() {
        guard isShown else { return }
        widgets?.release(.visualizer)
        isShown = false
    }

    private func refresh() {
        guard isShown else { return }
        widgets?.update(.visualizer, snapshot: MenubarVisualizerModel.snapshot(
            style: style, size: size, colour: colour, themeColors: MenubarThemes.widgetColors
        ))
    }

    private func handle(_ event: MenubarWidgetEvent) {
        guard case let .menu(id) = event, let choice = MenubarVisualizerModel.choice(id) else { return }
        switch choice {
        case let .style(style): self.style = style
        case let .size(size): self.size = size
        case let .colour(colour): self.colour = colour
        case .turnOff: isEnabled = false
        case .audioSettings:
            if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        }
    }
}

/// Bars rising from the bottom, or growing both ways from the middle.
nonisolated enum MenubarVisualizerStyle: String, CaseIterable, Identifiable {
    case spectrum
    case mirrored

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .spectrum: String(localized: "Spectrum")
        case .mirrored: String(localized: "Mirrored")
        }
    }
}

nonisolated enum MenubarVisualizerSize: String, CaseIterable, Identifiable {
    case compact
    case wide

    var id: String {
        rawValue
    }

    var bars: Int {
        switch self {
        case .compact: 7
        case .wide: 12
        }
    }

    var title: String {
        switch self {
        case .compact: String(localized: "Compact (7 bars)")
        case .wide: String(localized: "Wide (12 bars)")
        }
    }
}

nonisolated enum MenubarVisualizerColour: String, CaseIterable, Identifiable {
    /// The menu bar's own text colour, light or dark with it.
    case menuBar = "menubar"
    /// The theme's accent, or the system's without a theme.
    case accent

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .menuBar: String(localized: "Menu bar colour")
        case .accent: String(localized: "Accent colour")
        }
    }
}

/// The widget's snapshot and menu, kept apart so they can be tested.
nonisolated enum MenubarVisualizerModel {
    enum Choice: Equatable {
        case style(MenubarVisualizerStyle)
        case size(MenubarVisualizerSize)
        case colour(MenubarVisualizerColour)
        case audioSettings
        case turnOff
    }

    static func snapshot(
        style: MenubarVisualizerStyle,
        size: MenubarVisualizerSize,
        colour: MenubarVisualizerColour,
        themeColors: MenubarWidgetColors?
    ) -> MenubarWidgetSnapshot {
        var menu = MenubarVisualizerStyle.allCases.map {
            MenubarWidgetMenuEntry(id: "style.\($0.rawValue)", title: $0.title, isChecked: $0 == style)
        }
        menu.append(.separator)
        menu += MenubarVisualizerSize.allCases.map {
            MenubarWidgetMenuEntry(id: "size.\($0.rawValue)", title: $0.title, isChecked: $0 == size)
        }
        menu.append(.separator)
        menu += MenubarVisualizerColour.allCases.map {
            MenubarWidgetMenuEntry(id: "colour.\($0.rawValue)", title: $0.title, isChecked: $0 == colour)
        }
        menu.append(.separator)
        menu.append(MenubarWidgetMenuEntry(id: "audio", title: String(localized: "System Audio Recording Settings…")))
        menu.append(MenubarWidgetMenuEntry(id: "off", title: String(localized: "Turn Off Visualizer")))
        return MenubarWidgetSnapshot(
            toolTip: String(localized: "Visualizer"),
            menu: menu,
            colors: colour == .accent ? themeColors : nil,
            visualizer: MenubarVisualizerOptions(style: style.rawValue, bars: size.bars, colour: colour.rawValue)
        )
    }

    /// What a menu entry's id asks for, or nil for one it doesn't know.
    static func choice(_ id: String) -> Choice? {
        let parts = id.split(separator: ".", maxSplits: 1).map(String.init)
        switch (parts.first, parts.count > 1 ? parts[1] : nil) {
        case let ("style", value?): return MenubarVisualizerStyle(rawValue: value).map(Choice.style)
        case let ("size", value?): return MenubarVisualizerSize(rawValue: value).map(Choice.size)
        case let ("colour", value?): return MenubarVisualizerColour(rawValue: value).map(Choice.colour)
        case ("audio", nil): return .audioSettings
        case ("off", nil): return .turnOff
        default: return nil
        }
    }
}

extension UserDefaults {
    // By key path, so changes made in the Settings process can be observed.
    // Each is named after its key in MenubarVisualizer or MenubarThemes.
    @objc dynamic var menubarVisualizerEnabled: Bool {
        bool(forKey: MenubarVisualizer.enabledKey)
    }

    @objc dynamic var menubarVisualizerStyle: String? {
        string(forKey: MenubarVisualizer.styleKey)
    }

    @objc dynamic var menubarVisualizerSize: String? {
        string(forKey: MenubarVisualizer.sizeKey)
    }

    @objc dynamic var menubarVisualizerColour: String? {
        string(forKey: MenubarVisualizer.colourKey)
    }

    @objc dynamic var menubarThemeWidgetColors: Data? {
        data(forKey: MenubarThemes.widgetColorsKey)
    }
}
