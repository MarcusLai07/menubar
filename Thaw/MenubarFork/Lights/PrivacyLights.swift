//
//  PrivacyLights.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import CoreAudio
import CoreMediaIO
import MenuBarModel
import Observation

/// Mic and camera lights: an orange dot while a microphone is in use and a
/// green one while a camera is, like macOS's own privacy indicators, in a
/// Menubar widget that hides itself when neither is.
///
/// Both are read from the devices' "running somewhere" flags, which any app
/// using them sets, and followed with property listeners rather than polling.
@MainActor
@Observable
final class PrivacyLights {
    static let enabledKey = "menubarLightsEnabled"
    static let positionKey = "menubarWidgetPosition.lights"

    @ObservationIgnored private weak var widgets: MenubarWidgets?
    /// Draws the lights on the left side when they're placed there. Set by the app.
    @ObservationIgnored weak var leftBar: MenubarLeftBar?
    @ObservationIgnored private var shownAt: MenubarWidgetPosition?
    @ObservationIgnored private var state = PrivacyLightsModel.State(micInUse: false, cameraInUse: false)
    @ObservationIgnored private var listeners = DeviceListeners()
    @ObservationIgnored private var enabledObserver: NSKeyValueObservation?
    /// The devices listened to, so a device plugged in or out re-registers.
    @ObservationIgnored private var knownDevices: [UInt32] = []

    var isEnabled: Bool {
        get {
            access(keyPath: \.isEnabled)
            return UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        }
        set {
            withMutation(keyPath: \.isEnabled) {
                UserDefaults.standard.set(newValue, forKey: Self.enabledKey)
            }
            applyEnabled()
        }
    }

    /// Right among the menu bar's items, or left after the app's menus.
    var position: MenubarWidgetPosition {
        get {
            access(keyPath: \.position)
            return UserDefaults.standard.string(forKey: Self.positionKey).flatMap(MenubarWidgetPosition.init(rawValue:)) ?? .right
        }
        set {
            withMutation(keyPath: \.position) {
                UserDefaults.standard.set(newValue.rawValue, forKey: Self.positionKey)
            }
            if isEnabled {
                hide()
                show()
            }
        }
    }

    /// Called in the main app only; the switch can also be flipped from the
    /// Settings process, which this hears.
    func start(widgets: MenubarWidgets) {
        self.widgets = widgets
        enabledObserver = UserDefaults.standard.observe(\.menubarLightsEnabled) { [weak self] _, _ in
            Task { @MainActor in self?.applyEnabled() }
        }
        applyEnabled()
    }

    private func applyEnabled() {
        if isEnabled {
            show()
        } else {
            hide()
        }
    }

    private func show() {
        guard shownAt == nil, let widgets else { return }
        switch position {
        case .right:
            widgets.claim(.lights) { [weak self] event in
                self?.handle(event)
            }
        case .left:
            leftBar?.set(.lights, MenubarLeftBar.Entry(
                content: { [weak self] _, _ in self?.leftContent() },
                onEvent: { [weak self] event in self?.handle(event) }
            ))
        }
        shownAt = position
        listen()
        refresh()
    }

    private func listen() {
        knownDevices = Self.devices()
        listeners.start { [weak self] in
            Task { @MainActor in self?.devicesChanged() }
        }
    }

    private func devicesChanged() {
        if Self.devices() != knownDevices {
            listen()
        }
        refresh()
    }

    private static func devices() -> [UInt32] {
        let audio: [UInt32] = DeviceUse.audioInputDevices().map { UInt32($0) }
        let cameras: [UInt32] = DeviceUse.cameras().map { UInt32($0) }
        return audio + cameras
    }

    private func hide() {
        listeners.stop()
        widgets?.release(.lights)
        leftBar?.remove(.lights)
        shownAt = nil
    }

    func refresh() {
        state = PrivacyLightsModel.State(micInUse: DeviceUse.isMicrophoneInUse(), cameraInUse: DeviceUse.isCameraInUse())
        switch shownAt {
        case .right:
            widgets?.update(.lights, snapshot: PrivacyLightsModel.snapshot(for: state), image: PrivacyLightsModel.image(for: state))
        case .left:
            leftBar?.refresh()
        case nil:
            return
        }
    }

    /// The dots for the left side, or nothing while no device is in use.
    private func leftContent() -> MenubarLeftBarContent? {
        guard let image = PrivacyLightsModel.image(for: state) else { return nil }
        return .image(image, menu: PrivacyLightsModel.snapshot(for: state).menu ?? [])
    }

    private func handle(_ event: MenubarWidgetEvent) {
        guard case let .menu(id) = event else { return }
        let pane = id == "camera" ? "Privacy_Camera" : "Privacy_Microphone"
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// What the lights show, kept apart from the devices so it can be tested.
nonisolated enum PrivacyLightsModel {
    struct State: Equatable {
        var micInUse: Bool
        var cameraInUse: Bool
    }

    static let dotSize: CGFloat = 7
    static let dotGap: CGFloat = 4

    static func snapshot(for state: State) -> MenubarWidgetSnapshot {
        var entries: [MenubarWidgetMenuEntry] = []
        if state.micInUse {
            entries.append(MenubarWidgetMenuEntry(title: String(localized: "A microphone is in use")))
        }
        if state.cameraInUse {
            entries.append(MenubarWidgetMenuEntry(title: String(localized: "A camera is in use")))
        }
        entries.append(.separator)
        entries.append(MenubarWidgetMenuEntry(id: "microphone", title: String(localized: "Microphone Privacy Settings…")))
        entries.append(MenubarWidgetMenuEntry(id: "camera", title: String(localized: "Camera Privacy Settings…")))
        var tip: [String] = []
        if state.micInUse {
            tip.append(String(localized: "Microphone in use"))
        }
        if state.cameraInUse {
            tip.append(String(localized: "Camera in use"))
        }
        return MenubarWidgetSnapshot(
            toolTip: tip.joined(separator: ", "),
            menu: entries,
            isHidden: !state.micInUse && !state.cameraInUse
        )
    }

    /// The dots, mic first: orange and green as macOS draws its own.
    static func image(for state: State) -> NSImage? {
        let colors = [state.micInUse ? NSColor.systemOrange : nil, state.cameraInUse ? NSColor.systemGreen : nil].compactMap(\.self)
        guard !colors.isEmpty else { return nil }
        let width = CGFloat(colors.count) * dotSize + CGFloat(colors.count - 1) * dotGap
        return NSImage(size: NSSize(width: width, height: 16), flipped: false) { rect in
            for (index, color) in colors.enumerated() {
                color.setFill()
                let x = CGFloat(index) * (dotSize + dotGap)
                NSBezierPath(ovalIn: NSRect(x: x, y: rect.midY - dotSize / 2, width: dotSize, height: dotSize)).fill()
            }
            return true
        }
    }
}

// MARK: - Devices

/// Whether any app is using a microphone or camera right now.
nonisolated enum DeviceUse {
    static func isMicrophoneInUse() -> Bool {
        audioInputDevices().contains { isRunningSomewhere(audio: $0) }
    }

    static func isCameraInUse() -> Bool {
        cameras().contains { isRunningSomewhere(camera: $0) }
    }

    static func audioInputDevices() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices) == noErr else { return [] }
        return devices.filter(hasInput)
    }

    /// Output-only devices also "run" while sound plays, so only devices with input streams count.
    private static func hasInput(_ device: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr && size > 0
    }

    static func isRunningSomewhere(audio device: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running) == noErr && running != 0
    }

    static func cameras() -> [CMIOObjectID] {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var size: UInt32 = 0
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &devices) == noErr else { return [] }
        return devices
    }

    static func isRunningSomewhere(camera device: CMIOObjectID) -> Bool {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard)
        )
        var running: UInt32 = 0
        var used: UInt32 = 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        return CMIOObjectGetPropertyData(device, &address, 0, nil, size, &used, &running) == noErr && running != 0
    }
}

/// The audio and camera listeners that call back when a device starts or
/// stops being used, or devices come and go. Each change re-registers, so a
/// newly plugged-in device is followed too.
@MainActor
private struct DeviceListeners {
    private var registrations: [() -> Void] = []

    mutating func start(onChange: @escaping @Sendable () -> Void) {
        stop()
        let audioBlock: AudioObjectPropertyListenerBlock = { _, _ in onChange() }
        let cameraBlock: CMIOObjectPropertyListenerBlock = { _, _ in onChange() }

        listenToAudio(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices, audioBlock)
        for device in DeviceUse.audioInputDevices() {
            listenToAudio(device, kAudioDevicePropertyDeviceIsRunningSomewhere, audioBlock)
        }
        listenToCamera(CMIOObjectID(kCMIOObjectSystemObject), CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices), cameraBlock)
        for camera in DeviceUse.cameras() {
            listenToCamera(camera, CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere), cameraBlock)
        }
    }

    private mutating func listenToAudio(
        _ object: AudioObjectID,
        _ selector: AudioObjectPropertySelector,
        _ block: @escaping AudioObjectPropertyListenerBlock
    ) {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectAddPropertyListenerBlock(object, &address, .main, block) == noErr else { return }
        registrations.append {
            var address = address
            AudioObjectRemovePropertyListenerBlock(object, &address, .main, block)
        }
    }

    private mutating func listenToCamera(
        _ object: CMIOObjectID,
        _ selector: CMIOObjectPropertySelector,
        _ block: @escaping CMIOObjectPropertyListenerBlock
    ) {
        var address = CMIOObjectPropertyAddress(
            mSelector: selector,
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard)
        )
        guard CMIOObjectAddPropertyListenerBlock(object, &address, .main, block) == noErr else { return }
        registrations.append {
            var address = address
            CMIOObjectRemovePropertyListenerBlock(object, &address, .main, block)
        }
    }

    mutating func stop() {
        registrations.forEach { $0() }
        registrations = []
    }
}

extension UserDefaults {
    /// The lights' switch, by key path so a change made in the Settings
    /// process can be observed. Named after PrivacyLights.enabledKey.
    @objc dynamic var menubarLightsEnabled: Bool {
        bool(forKey: PrivacyLights.enabledKey)
    }
}
