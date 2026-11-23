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
    static let awayKey = "menubarVisualizerAway"
    static let awayMinutesKey = "menubarVisualizerAwayMinutes"
    static let lockScreenKey = "menubarVisualizerLockScreen"
    /// The display the Aurora fills, as DeskDisplay's id; unset for the main one.
    static let auroraDisplayKey = "menubarVisualizerAuroraDisplay"

    @ObservationIgnored private weak var widgets: MenubarWidgets?
    @ObservationIgnored private var isShown = false
    @ObservationIgnored private var observers: [NSKeyValueObservation] = []

    /// The bars in the menu bar.
    var isEnabled: Bool {
        get {
            access(keyPath: \.isEnabled)
            return UserDefaults.standard.bool(forKey: Self.enabledKey)
        }
        set {
            withMutation(keyPath: \.isEnabled) {
                UserDefaults.standard.set(newValue, forKey: Self.enabledKey)
            }
            applyState()
        }
    }

    var style: MenubarVisualizerStyle {
        get {
            access(keyPath: \.style)
            return Self.read(Self.styleKey) ?? .spectrum
        }
        set {
            withMutation(keyPath: \.style) {
                UserDefaults.standard.set(newValue.rawValue, forKey: Self.styleKey)
            }
            applyState()
        }
    }

    var size: MenubarVisualizerSize {
        get {
            access(keyPath: \.size)
            return Self.read(Self.sizeKey) ?? .compact
        }
        set {
            withMutation(keyPath: \.size) {
                UserDefaults.standard.set(newValue.rawValue, forKey: Self.sizeKey)
            }
            applyState()
        }
    }

    var colour: MenubarVisualizerColour {
        get {
            access(keyPath: \.colour)
            return Self.read(Self.colourKey) ?? .menuBar
        }
        set {
            withMutation(keyPath: \.colour) {
                UserDefaults.standard.set(newValue.rawValue, forKey: Self.colourKey)
            }
            applyState()
        }
    }

    /// The widgets on the desktop; none until chosen.
    var desktopWidgets: Set<MenubarVisualizerDeskWidget> {
        get {
            access(keyPath: \.desktopWidgets)
            return MenubarVisualizerDeskWidget.set(from: UserDefaults.standard.string(forKey: Self.desktopKey))
        }
        set {
            withMutation(keyPath: \.desktopWidgets) {
                UserDefaults.standard.set(MenubarVisualizerDeskWidget.string(from: newValue), forKey: Self.desktopKey)
            }
            applyState()
        }
    }

    var desktopColours: MenubarVisualizerDeskColours {
        get {
            access(keyPath: \.desktopColours)
            return Self.read(Self.desktopColoursKey) ?? .violet
        }
        set {
            withMutation(keyPath: \.desktopColours) {
                UserDefaults.standard.set(newValue.rawValue, forKey: Self.desktopColoursKey)
            }
            applyState()
        }
    }

    /// While on, the desktop widgets take the mouse and can be dragged.
    var isMovingDesktopWidgets: Bool {
        get {
            access(keyPath: \.isMovingDesktopWidgets)
            return UserDefaults.standard.bool(forKey: Self.movingKey)
        }
        set {
            withMutation(keyPath: \.isMovingDesktopWidgets) {
                UserDefaults.standard.set(newValue, forKey: Self.movingKey)
            }
            applyState()
        }
    }

    /// The Aurora fills the screen when the Mac sits untouched while something plays.
    var isAwayScreenOn: Bool {
        get {
            access(keyPath: \.isAwayScreenOn)
            return UserDefaults.standard.bool(forKey: Self.awayKey)
        }
        set {
            withMutation(keyPath: \.isAwayScreenOn) {
                UserDefaults.standard.set(newValue, forKey: Self.awayKey)
            }
            applyState()
        }
    }

    /// How long the Mac sits untouched first, one of awayMinuteChoices.
    var awayMinutes: Int {
        get {
            access(keyPath: \.awayMinutes)
            return MenubarVisualizerModel.awayMinutes(stored: UserDefaults.standard.integer(forKey: Self.awayMinutesKey))
        }
        set {
            withMutation(keyPath: \.awayMinutes) {
                UserDefaults.standard.set(newValue, forKey: Self.awayMinutesKey)
            }
            applyState()
        }
    }

    /// The Aurora on the lock screen.
    var isOnLockScreen: Bool {
        get {
            access(keyPath: \.isOnLockScreen)
            return UserDefaults.standard.bool(forKey: Self.lockScreenKey)
        }
        set {
            withMutation(keyPath: \.isOnLockScreen) {
                UserDefaults.standard.set(newValue, forKey: Self.lockScreenKey)
            }
            applyState()
        }
    }

    /// The display the Aurora fills, chosen on Desktop Widgets' map; nil for the main one.
    var auroraDisplay: String? {
        get {
            access(keyPath: \.auroraDisplay)
            return UserDefaults.standard.string(forKey: Self.auroraDisplayKey)
        }
        set {
            withMutation(keyPath: \.auroraDisplay) {
                UserDefaults.standard.set(newValue, forKey: Self.auroraDisplayKey)
            }
            applyState()
        }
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
            auroraDisplay: auroraDisplay
        )
    }

    static var places: MenubarVisualizerPlaces? {
        UserDefaults.standard.data(forKey: placesKey).flatMap { try? JSONDecoder().decode(MenubarVisualizerPlaces.self, from: $0) }
    }

    /// Asks the helper to move widget to frame, from Settings' map. The main
    /// app hears the change and sends it on in the widget snapshot.
    static func requestPlace(_ widget: MenubarVisualizerDeskWidget, frame: CGRect) {
        // Milliseconds: always new, even after the stored request is cleared.
        let serial = Int(Date().timeIntervalSince1970 * 1000)
        let request = MenubarVisualizerPlaces(serial: serial, frames: [widget.rawValue: NSStringFromRect(frame)])
        if let data = try? JSONEncoder().encode(request) {
            UserDefaults.standard.set(data, forKey: placesKey)
        }
    }

    private static func read<Value: RawRepresentable<String>>(_ key: String) -> Value? {
        UserDefaults.standard.string(forKey: key).flatMap(Value.init(rawValue:))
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
            observe(\.menubarVisualizerDesktop),
            observe(\.menubarVisualizerDesktopColours),
            observe(\.menubarVisualizerMoving),
            observe(\.menubarVisualizerPlaces),
            observe(\.menubarThemeWidgetColors),
            observe(\.menubarDeskLookBars),
            observe(\.menubarDeskLookRing),
            observe(\.menubarDeskLookWave),
            observe(\.menubarVisualizerAway),
            observe(\.menubarVisualizerAwayMinutes),
            observe(\.menubarVisualizerLockScreen),
            observe(\.menubarVisualizerAuroraDisplay),
        ]
        applyState()
    }

    private func observe(_ keyPath: KeyPath<UserDefaults, some Any>) -> NSKeyValueObservation {
        UserDefaults.standard.observe(keyPath) { [weak self] _, _ in
            Task { @MainActor in self?.applyState() }
        }
    }

    /// The helper runs while the menu bar bars, any desktop widget or the
    /// Aurora is on.
    private func applyState() {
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

    @objc dynamic var menubarVisualizerDesktop: String? {
        string(forKey: MenubarVisualizer.desktopKey)
    }

    @objc dynamic var menubarVisualizerDesktopColours: String? {
        string(forKey: MenubarVisualizer.desktopColoursKey)
    }

    @objc dynamic var menubarVisualizerMoving: Bool {
        bool(forKey: MenubarVisualizer.movingKey)
    }

    @objc dynamic var menubarVisualizerPlaces: Data? {
        data(forKey: MenubarVisualizer.placesKey)
    }

    @objc dynamic var menubarThemeWidgetColors: Data? {
        data(forKey: MenubarThemes.widgetColorsKey)
    }

    @objc dynamic var menubarDeskLookBars: String? {
        string(forKey: DeskWidgetID.bars.lookKey)
    }

    @objc dynamic var menubarDeskLookRing: String? {
        string(forKey: DeskWidgetID.ring.lookKey)
    }

    @objc dynamic var menubarDeskLookWave: String? {
        string(forKey: DeskWidgetID.wave.lookKey)
    }

    @objc dynamic var menubarVisualizerAway: Bool {
        bool(forKey: MenubarVisualizer.awayKey)
    }

    @objc dynamic var menubarVisualizerAwayMinutes: Int {
        integer(forKey: MenubarVisualizer.awayMinutesKey)
    }

    @objc dynamic var menubarVisualizerLockScreen: Bool {
        bool(forKey: MenubarVisualizer.lockScreenKey)
    }

    @objc dynamic var menubarVisualizerAuroraDisplay: String? {
        string(forKey: MenubarVisualizer.auroraDisplayKey)
    }
}
