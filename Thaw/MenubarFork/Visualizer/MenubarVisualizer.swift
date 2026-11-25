//
//  MenubarVisualizer.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import Observation

/// Visualizer: live bars for whatever the Mac is playing, in a Menubar
/// widget, and the DeskViz prototype's widgets (Bars, Ring and Waveform) on
/// the desktop.
///
/// The helper does the work itself: it listens to the system's sound output
/// through a Core Audio tap, runs the FFT and moves Core Animation layers in
/// its menu bar item and its desktop windows, so nothing crosses between the
/// processes per frame. This side only switches it on, places it and sends
/// its settings in the widget snapshot. The menu bar bars sit with the menu
/// bar's items; the left side isn't offered, because the left panel is drawn
/// by the app.
@MainActor
@Observable
final class MenubarVisualizer {
    static let enabledKey = "menubarVisualizerEnabled"
    static let styleKey = "menubarVisualizerStyle"
    static let sizeKey = "menubarVisualizerSize"
    static let colourKey = "menubarVisualizerColour"
    static let desktopKey = "menubarVisualizerDesktop"
    static let desktopColoursKey = "menubarVisualizerDesktopColours"
    static let movingKey = "menubarVisualizerMoving"
    /// The latest places chosen in Settings' map for the desktop widgets.
    static let placesKey = "menubarVisualizerPlaces"

    @ObservationIgnored private weak var widgets: MenubarWidgets?
    @ObservationIgnored private var isShown = false
    @ObservationIgnored private var watch: DefaultsWatch?

    /// The bars in the menu bar.
    var isEnabled: Bool {
        get { bool(Self.enabledKey, \.isEnabled) }
        set { set(newValue, Self.enabledKey, \.isEnabled) }
    }

    var style: MenubarVisualizerStyle {
        get { choice(Self.styleKey, \.style, or: .spectrum) }
        set { set(newValue.rawValue, Self.styleKey, \.style) }
    }

    var size: MenubarVisualizerSize {
        get { choice(Self.sizeKey, \.size, or: .compact) }
        set { set(newValue.rawValue, Self.sizeKey, \.size) }
    }

    var colour: MenubarVisualizerColour {
        get { choice(Self.colourKey, \.colour, or: .menuBar) }
        set { set(newValue.rawValue, Self.colourKey, \.colour) }
    }

    /// The widgets on the desktop; none until chosen.
    var desktopWidgets: Set<MenubarVisualizerDeskWidget> {
        get { observed(\.desktopWidgets) { MenubarVisualizerDeskWidget.set(from: UserDefaults.standard.string(forKey: Self.desktopKey)) } }
        set { set(MenubarVisualizerDeskWidget.string(from: newValue), Self.desktopKey, \.desktopWidgets) }
    }

    var desktopColours: MenubarVisualizerDeskColours {
        get { choice(Self.desktopColoursKey, \.desktopColours, or: .violet) }
        set { set(newValue.rawValue, Self.desktopColoursKey, \.desktopColours) }
    }

    /// While on, the desktop widgets take the mouse and can be dragged.
    var isMovingDesktopWidgets: Bool {
        get { bool(Self.movingKey, \.isMovingDesktopWidgets) }
        set { set(newValue, Self.movingKey, \.isMovingDesktopWidgets) }
    }

    // Every setting reads through these, so views using it redraw when it's
    // set, and is written through set, which also sends the change on.

    func observed<Value>(_ keyPath: KeyPath<MenubarVisualizer, Value>, _ read: () -> Value) -> Value {
        access(keyPath: keyPath)
        return read()
    }

    func bool(_ key: String, _ keyPath: KeyPath<MenubarVisualizer, Bool>) -> Bool {
        observed(keyPath) { UserDefaults.standard.bool(forKey: key) }
    }

    private func choice<Value: RawRepresentable<String>>(_ key: String, _ keyPath: KeyPath<MenubarVisualizer, Value>, or fallback: Value) -> Value {
        observed(keyPath) { UserDefaults.standard.string(forKey: key).flatMap(Value.init(rawValue:)) ?? fallback }
    }

    func set(_ value: Any?, _ key: String, _ keyPath: KeyPath<MenubarVisualizer, some Any>) {
        withMutation(keyPath: keyPath) {
            UserDefaults.standard.set(value, forKey: key)
        }
        applyState()
    }

    var settings: MenubarVisualizerModel.Settings {
        MenubarVisualizerModel.Settings(
            inMenuBar: isEnabled,
            style: style,
            size: size,
            colour: colour,
            desktop: desktopWidgets,
            desktopColours: desktopColours,
            isMoving: isMovingDesktopWidgets,
            places: Self.places,
            desktopOpacity: Dictionary(uniqueKeysWithValues: MenubarVisualizerDeskWidget.allCases.compactMap { widget in
                DeskWidgetID(rawValue: widget.rawValue).map { (widget, DeskWidgetLook(stored: UserDefaults.standard.string(forKey: $0.lookKey)).opacity) }
            }),
            awayMinutes: isAwayScreenOn ? awayMinutes : nil,
            onLockScreen: isOnLockScreen,
            auroraOnDesktop: isAuroraOnDesktop,
            auroraDisplays: auroraDisplays
        )
    }

    static var places: MenubarVisualizerPlaces? {
        UserDefaults.standard.data(forKey: placesKey).flatMap { try? JSONDecoder().decode(MenubarVisualizerPlaces.self, from: $0) }
    }

    /// Asks the helper to move widget to frame, from Settings' map. The main
    /// app hears the change and sends it on in the widget snapshot.
    static func requestPlace(_ widget: MenubarVisualizerDeskWidget, frame: CGRect) {
        requestPlaces([widget.rawValue: NSStringFromRect(frame)])
    }

    /// Asks the helper to move several widgets, each to a frame as
    /// NSStringFromRect writes it, as when a layout for the displays comes back.
    static func requestPlaces(_ frames: [String: String]) {
        // Milliseconds: always new, even after the stored request is cleared.
        let serial = Int(Date().timeIntervalSince1970 * 1000)
        let request = MenubarVisualizerPlaces(serial: serial, frames: frames)
        if let data = try? JSONEncoder().encode(request) {
            UserDefaults.standard.set(data, forKey: placesKey)
        }
    }

    /// Called in the main app only. The settings can also change in the
    /// Settings process, and the theme's colours with a new theme; this hears both.
    func start(widgets: MenubarWidgets) {
        self.widgets = widgets
        let looks = [DeskWidgetID.bars, .ring, .wave].map(\.lookKey)
        watch = DefaultsWatch([
            Self.enabledKey, Self.styleKey, Self.sizeKey, Self.colourKey, Self.desktopKey, Self.desktopColoursKey,
            Self.movingKey, Self.placesKey, MenubarThemes.widgetColorsKey, Self.awayKey, Self.awayMinutesKey,
            Self.lockScreenKey, Self.auroraDesktopKey, Self.auroraDisplaysKey,
        ] + looks) { [weak self] in self?.applyState() }
        applyState()
    }

    /// The helper runs while the menu bar bars, any desktop widget or the
    /// Aurora is on. Every setting's setter calls it, the Aurora's too
    /// (MenubarVisualizer+Aurora.swift).
    func applyState() {
        let settings = settings
        guard settings.isActive else {
            if isShown {
                widgets?.release(.visualizer)
                isShown = false
            }
            return
        }
        if !isShown {
            guard let widgets, widgets.claim(.visualizer, onEvent: { [weak self] event in self?.handle(event) }) else { return }
            isShown = true
        }
        widgets?.update(.visualizer, snapshot: MenubarVisualizerModel.snapshot(settings, themeColors: MenubarThemes.widgetColors))
    }

    private func handle(_ event: MenubarWidgetEvent) {
        guard case let .menu(id) = event, let choice = MenubarVisualizerModel.choice(id) else { return }
        switch choice {
        case let .style(style): self.style = style
        case let .size(size): self.size = size
        case let .colour(colour): self.colour = colour
        case let .desktop(widget): desktopWidgets.formSymmetricDifference([widget])
        case .moving: isMovingDesktopWidgets.toggle()
        case .turnOff: isEnabled = false
        case .audioSettings:
            if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
