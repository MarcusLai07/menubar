//
//  VisualizerScreen.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import CoreAudio
import IOKit.pwr_mgt
import OSLog
import QuartzCore

/// When the full-screen Aurora shows. Kept apart from the windows so it can
/// be tested.
enum VisualizerScreenRule {
    /// A touch this recent ends the away screen.
    static let dismissWithin: TimeInterval = 0.5

    /// Whether the away screen should show now. It starts once the Mac has
    /// sat untouched for delayMinutes while something plays, unless the Mac
    /// is locked or an app is keeping the display awake (a video playing,
    /// say), which macOS's own screen saver waits for too. Once up, it stays
    /// until the next touch.
    static func showsAway(
        isShowing: Bool,
        delayMinutes: Int?,
        idleSeconds: TimeInterval,
        isPlaying: Bool,
        displayHeldAwake: Bool,
        isLocked: Bool
    ) -> Bool {
        guard let delayMinutes, delayMinutes > 0, !isLocked else { return false }
        if isShowing {
            return idleSeconds >= dismissWithin
        }
        return isDue(delayMinutes: delayMinutes, idleSeconds: idleSeconds) && isPlaying && !displayHeldAwake
    }

    /// The Mac has sat untouched long enough. The sound and the display are
    /// only asked about once it has.
    static func isDue(delayMinutes: Int?, idleSeconds: TimeInterval) -> Bool {
        guard let delayMinutes, delayMinutes > 0 else { return false }
        return idleSeconds >= TimeInterval(delayMinutes) * 60
    }

    /// The displays the Aurora fills, in macOS's order: those chosen in
    /// Settings that are connected, or the main one (listed first) when none is.
    static func chosenDisplays<Display>(_ ids: [String]?, in displays: [Display], id displayID: (Display) -> String?) -> [Display] {
        let chosen = displays.filter { display in
            guard let id = displayID(display) else { return false }
            return ids?.contains(id) ?? false
        }
        return chosen.isEmpty ? Array(displays.prefix(1)) : chosen
    }
}

extension NSScreen {
    /// The display's UUID, as the app saves it (MacDesktops.displayIdentifier).
    var displayUUID: String? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
        else {
            return nil
        }
        return CFUUIDCreateString(nil, uuid) as String?
    }
}

/// What the screens ask the system. None of it needs a permission.
enum VisualizerScreenSignals {
    /// Seconds since the last key press, click, scroll or mouse move.
    static var idleSeconds: TimeInterval {
        // ~0 is kCGAnyInputEventType, which Swift doesn't import by name.
        guard let anyInput = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    /// Locked, or showing a screen saver that asks for the password.
    static var isLocked: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return (session?["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue ?? false
    }

    /// Whether any app is playing through the current output. macOS keeps the
    /// device running while something plays, and for a moment after.
    static var outputIsRunning: Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr else {
            return false
        }
        address.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        var running: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running) == noErr else { return false }
        return running != 0
    }

    /// An app is keeping the display awake, as video players do while they play.
    static var displayHeldAwake: Bool {
        var status: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsStatus(&status) == kIOReturnSuccess,
              let counts = status?.takeRetainedValue() as? [String: Any]
        else {
            return false
        }
        // The assertion's current name and its older one.
        return ["PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"].contains { (counts[$0] as? Int ?? 0) > 0 }
    }
}

/// A window-server space that sits above the lock screen. macOS hides every
/// app's windows while the Mac is locked; a window moved into this space
/// still shows.
///
/// It's made with SkyLight calls Apple doesn't document, the ones other Mac
/// apps use to put a player on the lock screen. They're looked up when first
/// needed rather than linked, so a macOS without them leaves the lock screen
/// alone instead of stopping the helper from launching.
@MainActor
final class LockScreenSpace {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int, Int) -> Int
    private typealias SetAbsoluteLevel = @convention(c) (Int32, Int, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias MoveWindows = @convention(c) (Int32, Int, CFArray, Int32) -> Int32

    /// The level the window server gives Notification Center over the lock
    /// screen, just above the lock screen's own (300).
    private static let level: Int32 = 400

    private let connection: Int32
    private let space: Int
    private let moveWindows: MoveWindows

    /// Nil when this macOS lacks one of the calls, or won't make the space.
    init?() {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let mainConnection: MainConnection = Self.symbol(skyLight, "SLSMainConnectionID"),
              let create: SpaceCreate = Self.symbol(skyLight, "SLSSpaceCreate"),
              let setLevel: SetAbsoluteLevel = Self.symbol(skyLight, "SLSSpaceSetAbsoluteLevel"),
              let show: ShowSpaces = Self.symbol(skyLight, "SLSShowSpaces"),
              let move: MoveWindows = Self.symbol(skyLight, "SLSSpaceAddWindowsAndRemoveFromSpaces")
        else {
            return nil
        }
        connection = mainConnection()
        space = create(connection, 1, 0)
        moveWindows = move
        guard space != 0 else { return nil }
        _ = setLevel(connection, space, Self.level)
        _ = show(connection, [NSNumber(value: space)] as CFArray)
    }

    /// Moves a window that's already on screen into the space, and out of
    /// every other.
    func adopt(_ window: NSWindow) {
        // 7 is the value the apps that found this call pass; what its bits
        // mean isn't documented.
        _ = moveWindows(connection, space, [NSNumber(value: window.windowNumber)] as CFArray, 7)
    }

    private static func symbol<T>(_ handle: UnsafeMutableRawPointer, _ name: String) -> T? {
        dlsym(handle, name).map { unsafeBitCast($0, to: T.self) }
    }
}

/// The Aurora on its displays, in up to three places: behind the windows,
/// across the display while the Mac sits untouched and something plays, and
/// on the lock screen. Each stays off until the app's snapshot asks for it.
@MainActor
final class VisualizerScreens {
    private let engine: VisualizerEngine
    private var onDesktop = false
    private var awayMinutes: Int?
    private var onLockScreen = false
    private var displayIDs: [String]?
    private var palette = DeskPalette(hue: 0.75)
    private var desktop: [VisualizerScreenWindow] = []
    private var away: [VisualizerScreenWindow] = []
    private var locked: [VisualizerScreenWindow] = []
    private var timer: Timer?
    private var timerInterval: TimeInterval?
    private var lockSpace: LockScreenSpace?
    private var triedLockSpace = false
    /// Held only while a window is up, so Metal's memory goes back after.
    private var renderer: AuroraRenderer?
    /// The shader or the GPU failed once; it won't be tried again every second.
    private var auroraFailed = false
    private var observers: [any NSObjectProtocol] = []
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "ThawExtraHelper", category: "visualizer")

    init(engine: VisualizerEngine) {
        self.engine = engine
        let distributed = DistributedNotificationCenter.default()
        observers = ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"].map { name in
            distributed.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            }
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        })
    }

    func apply(_ options: MenubarVisualizerOptions?, colors: MenubarWidgetColors?) {
        onDesktop = options?.auroraDesktop == true
        awayMinutes = options?.awayMinutes
        onLockScreen = options?.lockScreen == true
        if options?.auroraDisplays != displayIDs {
            displayIDs = options?.auroraDisplays
            // Put up again on the new displays by the update below.
            closeAll()
        }
        let newPalette = DeskPalette(options: options, colors: colors)
        if newPalette != palette {
            palette = newPalette
            (desktop + away + locked).forEach { $0.setPalette(newPalette) }
        }
        update()
    }

    /// Displays came or went: whatever is up is put up again on the new set.
    private func screensChanged() {
        closeAll()
        update()
    }

    private func closeAll() {
        close(&desktop)
        close(&away)
        close(&locked)
    }

    /// Brings the screens in line with the settings and the Mac's state. Runs
    /// every second while either is on, and five times a second while the
    /// away screen is up, so a touch ends it at once. The lock and unlock
    /// notifications run it too, so the lock screen doesn't wait for the
    /// second.
    private func update() {
        let isLocked = VisualizerScreenSignals.isLocked
        updateDesktop()
        updateLockScreen(isLocked: isLocked)
        updateAway(isLocked: isLocked)
        if desktop.isEmpty, away.isEmpty, locked.isEmpty {
            renderer = nil
        }
        scheduleChecks()
    }

    /// Behind the windows: up while it's on. Each window pauses itself while
    /// covered, and the Aurora fades out while nothing plays.
    private func updateDesktop() {
        guard onDesktop else {
            close(&desktop)
            return
        }
        guard desktop.isEmpty, let renderer = auroraRenderer() else { return }
        desktop = auroraScreens.map {
            VisualizerScreenWindow(kind: .desktop, screen: $0.frame, palette: palette, renderer: renderer, engine: engine)
        }
    }

    private func updateLockScreen(isLocked: Bool) {
        guard onLockScreen, isLocked else {
            close(&locked)
            return
        }
        guard locked.isEmpty, let space = lockScreenSpace(), let renderer = auroraRenderer() else { return }
        locked = auroraScreens.map { screen in
            let window = VisualizerScreenWindow(kind: .lockScreen, screen: screen.frame, palette: palette, renderer: renderer, engine: engine)
            space.adopt(window.panel)
            return window
        }
    }

    private var auroraScreens: [NSScreen] {
        VisualizerScreenRule.chosenDisplays(displayIDs, in: NSScreen.screens, id: \.displayUUID)
    }

    private func updateAway(isLocked: Bool) {
        let idle = VisualizerScreenSignals.idleSeconds
        let isShowing = !away.isEmpty
        let due = !isShowing && VisualizerScreenRule.isDue(delayMinutes: awayMinutes, idleSeconds: idle)
        let shows = VisualizerScreenRule.showsAway(
            isShowing: isShowing,
            delayMinutes: awayMinutes,
            idleSeconds: idle,
            isPlaying: due && isPlaying,
            displayHeldAwake: due && VisualizerScreenSignals.displayHeldAwake,
            isLocked: isLocked
        )
        if shows, !isShowing, let renderer = auroraRenderer() {
            away = auroraScreens.map {
                VisualizerScreenWindow(kind: .away, screen: $0.frame, palette: palette, renderer: renderer, engine: engine)
            }
        } else if !shows, isShowing {
            close(&away)
        }
    }

    /// Something plays: the engine's own ears while its tap runs for another
    /// drawer, otherwise whether the output device is busy. The tap's device
    /// keeps the output running, so the second can't be asked while it runs.
    private var isPlaying: Bool {
        engine.tap.isRunning ? !engine.isIdle : VisualizerScreenSignals.outputIsRunning
    }

    /// Made the first time the Mac locks with the lock screen on, and kept.
    private func lockScreenSpace() -> LockScreenSpace? {
        if !triedLockSpace {
            triedLockSpace = true
            lockSpace = LockScreenSpace()
            if lockSpace == nil {
                logger.error("This macOS can't put windows above the lock screen; the Aurora stays off it")
            }
        }
        return lockSpace
    }

    /// Made when the first window opens, which compiles the shader.
    private func auroraRenderer() -> AuroraRenderer? {
        if renderer == nil, !auroraFailed {
            do {
                renderer = try AuroraRenderer()
            } catch {
                auroraFailed = true
                logger.error("The Aurora can't draw: \(String(describing: error), privacy: .public)")
            }
        }
        return renderer
    }

    private func scheduleChecks() {
        let interval: TimeInterval? = if !away.isEmpty {
            0.2
        } else if awayMinutes != nil || onLockScreen {
            1
        } else {
            nil
        }
        guard interval != timerInterval else { return }
        timer?.invalidate()
        timer = nil
        timerInterval = interval
        guard let interval else { return }
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        timer.tolerance = interval / 4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func close(_ windows: inout [VisualizerScreenWindow]) {
        windows.forEach { $0.close() }
        windows = []
    }
}

/// The Aurora on one display: behind the windows, on black while you're
/// away, or over the lock screen. It fades out while nothing plays and back
/// in when something does.
@MainActor
final class VisualizerScreenWindow: NSObject {
    enum Kind {
        /// On the wallpaper, under the desktop widgets, the icons and every app.
        case desktop
        case away
        case lockScreen

        /// Where the Aurora starts fading out toward the top. On the lock
        /// screen it keeps clear of the clock; elsewhere it has the whole display.
        var fadeFrom: Float {
            self == .lockScreen ? 0.7 : 1
        }

        /// Just above the wallpaper, a step under the Visualizer's desktop
        /// widgets (DeskWindow.restingLevel); or over everything.
        var level: NSWindow.Level {
            self == .desktop ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1) : .screenSaver
        }

        var collectionBehavior: NSWindow.CollectionBehavior {
            switch self {
            case .desktop: [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
            case .away: [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            // It joins no Space of its own: LockScreenSpace takes it.
            case .lockScreen: [.stationary, .ignoresCycle, .fullScreenAuxiliary]
            }
        }

        /// Only the away screen takes clicks, so none lands on a window under
        /// its black. The desktop's go to the desktop, and the lock screen's
        /// to the password field.
        var takesClicks: Bool {
            self == .away
        }

        /// The desktop's is covered by windows much of the time, and stops
        /// drawing while it is.
        var pausesWhileCovered: Bool {
            self == .desktop
        }
    }

    private static let frameRate: Float = 60
    private static let idleFrameRate: Float = 10

    let panel: NSPanel
    private let kind: Kind
    private let aurora: AuroraView
    private let renderer: AuroraRenderer
    private var palette: DeskPalette
    private weak var engine: VisualizerEngine?
    private var link: CADisplayLink?
    /// The first frame's time, so the ribbons start drifting from the same place.
    private var start: CFTimeInterval?
    /// Starts idle with the Aurora clear, so it fades in once sound arrives.
    private var idle = true
    private var drewQuietFrame = false
    private var isVisible = true
    private var occlusionObserver: (any NSObjectProtocol)?

    init(kind: Kind, screen: CGRect, palette: DeskPalette, renderer: AuroraRenderer, engine: VisualizerEngine) {
        self.kind = kind
        self.renderer = renderer
        self.palette = palette
        self.engine = engine
        aurora = AuroraView(frame: CGRect(origin: .zero, size: screen.size), device: renderer.device)
        aurora.alphaValue = 0
        panel = NSPanel(contentRect: screen, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()

        panel.level = kind.level
        panel.collectionBehavior = kind.collectionBehavior
        panel.isOpaque = kind == .away
        panel.backgroundColor = kind == .away ? .black : .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = !kind.takesClicks
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none

        if kind == .away {
            let backdrop = VisualizerAwayBackdrop(frame: aurora.frame)
            aurora.autoresizingMask = [.width, .height]
            backdrop.addSubview(aurora)
            panel.contentView = backdrop
            panel.alphaValue = 0
        } else {
            panel.contentView = aurora
        }
        panel.orderFrontRegardless()
        if kind == .away {
            let panel = panel
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 1.5
                panel.animator().alphaValue = 1
            }
        }

        let link = aurora.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        applyRate()
        engine.setVisible(true, for: self)
        if kind.pausesWhileCovered {
            occlusionObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: panel, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.occlusionChanged() }
            }
            occlusionChanged()
        }
    }

    /// Covered by windows (or by the lock screen): no drawing, and the tap
    /// may stop if nothing else is listening.
    private func occlusionChanged() {
        let visible = panel.occlusionState.contains(.visible)
        guard visible != isVisible else { return }
        isVisible = visible
        link?.isPaused = !visible
        engine?.setVisible(visible, for: self)
    }

    func close() {
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
        }
        occlusionObserver = nil
        link?.invalidate()
        link = nil
        engine?.setVisible(false, for: self)
        panel.orderOut(nil)
        panel.contentView = nil
        panel.close()
    }

    /// Read on the next frame.
    func setPalette(_ palette: DeskPalette) {
        self.palette = palette
    }

    private func applyRate() {
        let rate = idle ? Self.idleFrameRate : Self.frameRate
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: idle ? 5 : 30, maximum: rate, preferred: rate)
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let engine else { return }
        engine.prepare(now: link.timestamp)
        if engine.isIdle != idle {
            idle = engine.isIdle
            applyRate()
            let aurora = aurora
            let visible = !idle
            NSAnimationContext.runAnimationGroup { context in
                context.duration = visible ? 0.8 : 2
                aurora.animator().alphaValue = visible ? 1 : 0
            }
        }
        // Silent for a while and faded out: keep the last frame instead of drawing it again.
        if engine.isQuiet {
            if drewQuietFrame { return }
            drewQuietFrame = true
        } else {
            drewQuietFrame = false
        }
        draw(at: link.timestamp, frame: engine.analyzer.frame)
    }

    private func draw(at timestamp: CFTimeInterval, frame: VisualizerFrame) {
        let start = start ?? timestamp
        self.start = start
        guard let drawable = aurora.metalLayer.nextDrawable(), let buffer = renderer.makeCommandBuffer() else { return }
        renderer.draw(
            into: drawable.texture,
            in: buffer,
            time: Float((timestamp - start).truncatingRemainder(dividingBy: 3600)),
            frame: frame,
            palette: palette,
            fadeFrom: kind.fadeFrom
        )
        buffer.present(drawable)
        buffer.commit()
    }
}

/// The away screen's black. It takes every click, so none lands on a window
/// underneath while it's up; the click counts as a touch and ends it.
final class VisualizerAwayBackdrop: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with _: NSEvent) {}

    override func rightMouseDown(with _: NSEvent) {}
}
