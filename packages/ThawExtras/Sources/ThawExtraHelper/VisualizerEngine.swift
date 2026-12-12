//
//  VisualizerEngine.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import CoreAudio

/// The visualizer helper's one audio tap and analyser, shared by the menu
/// bar bars and every desktop widget.
///
/// Each of them says whether it can be seen. The tap listens while any can,
/// and stops 3 s after none can (or the displays sleep), so a quick hide and
/// show doesn't restart it.
///
/// After 10 s of silence it rests: the tap stops, which lets the speakers or
/// AirPods idle, and the drawers pause on their last frame. It wakes as soon
/// as the output device starts running again, as it does when an app plays.
@MainActor
final class VisualizerEngine {
    /// How long it stays quiet before resting, and how long once it has found
    /// another app holding the output open without playing.
    private static let restAfter: CFTimeInterval = 10
    private static let heldOpenRestAfter: CFTimeInterval = 60

    let tap = VisualizerAudioTap()
    let analyzer = VisualizerAnalyzer()
    /// Resting: nothing has played for a while, so the tap is stopped.
    private(set) var isResting = false
    private var visible: Set<ObjectIdentifier> = []
    private var wakeHandlers: [ObjectIdentifier: () -> Void] = [:]
    private var displaysAsleep = false
    private var stopTimer: Timer?
    private var quietSince: CFTimeInterval?
    private var restAfter = VisualizerEngine.restAfter
    private var restTask: Task<Void, Never>?
    private let output = VisualizerOutputWatch()
    private var observers: [any NSObjectProtocol] = []

    init() {
        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setDisplaysAsleep(true) }
            },
            center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setDisplaysAsleep(false) }
            },
        ]
    }

    /// Runs the analyser for this display frame; later calls in the same frame
    /// do nothing, and so does every call while resting.
    func prepare(now: CFTimeInterval) {
        guard !isResting else { return }
        analyzer.update(now: now, ring: tap.ring, sampleRate: tap.sampleRate)
        guard isQuiet else {
            quietSince = nil
            restAfter = Self.restAfter
            return
        }
        let since = quietSince ?? now
        quietSince = since
        // A tap that failed to start rests too, so its drawers stop ticking;
        // waking tries it again.
        if now - since >= restAfter {
            rest()
        }
    }

    /// Nothing has played for a few seconds: draw slower.
    var isIdle: Bool {
        analyzer.silentFor > 3
    }

    /// Nothing playing and every band has fallen: the last frame can stay.
    var isQuiet: Bool {
        analyzer.silentFor > 4 && analyzer.loudestBand < 0.002
    }

    /// A line for the top of the widget's menu: whether it hears anything.
    var statusLine: String {
        if let failure = tap.failure {
            return String(localized: "Can't listen: \(failure)")
        }
        if !tap.isRunning, !isResting {
            return String(localized: "Paused")
        }
        if analyzer.silentFor > 2 {
            return String(localized: "No sound. Is something playing, and is System Audio Recording on for Visualizer?")
        }
        return String(localized: "Listening to this Mac's sound")
    }

    func setVisible(_ isVisible: Bool, for drawer: AnyObject) {
        if isVisible {
            visible.insert(ObjectIdentifier(drawer))
        } else {
            visible.remove(ObjectIdentifier(drawer))
        }
        updateListening()
    }

    /// Calls wake when the engine stops resting, so a drawer that paused draws
    /// again; nil forgets the drawer.
    func onWake(for drawer: AnyObject, _ wake: (() -> Void)?) {
        wakeHandlers[ObjectIdentifier(drawer)] = wake
    }

    private func setDisplaysAsleep(_ asleep: Bool) {
        displaysAsleep = asleep
        updateListening()
    }

    private var shouldListen: Bool {
        !visible.isEmpty && !displaysAsleep
    }

    private func updateListening() {
        if shouldListen {
            stopTimer?.invalidate()
            stopTimer = nil
            if !isResting {
                tap.start()
            }
            return
        }
        // Nothing to wake for: it simply listens again once something can be seen.
        wake()
        if tap.isRunning, stopTimer == nil {
            stopTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.stopTimer = nil
                    if !self.shouldListen {
                        self.tap.stop()
                    }
                }
            }
        }
    }

    /// Stops the tap while nothing plays. With the tap stopped, the output
    /// device runs only while an app uses it, and that's what wakes it. An app
    /// can hold the output open without playing, though: then only the tap can
    /// tell when it does, so it listens again and rests less often.
    private func rest() {
        isResting = true
        quietSince = nil
        tap.stop()
        restTask = Task { [weak self] in
            // The device takes a moment to stop once the tap does.
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled, isResting else { return }
            if VisualizerScreenSignals.outputIsRunning {
                wake(heldOpen: true)
            } else {
                output.watch { [weak self] in self?.wake() }
            }
        }
    }

    /// Stops resting: listens again if anything can be seen, and lets the drawers draw.
    private func wake(heldOpen: Bool = false) {
        guard isResting else { return }
        isResting = false
        restTask?.cancel()
        restTask = nil
        output.stop()
        restAfter = heldOpen ? Self.heldOpenRestAfter : Self.restAfter
        updateListening()
        wakeHandlers.values.forEach { $0() }
    }
}

/// Calls back once the current output device starts running, as when an app
/// starts to play, and follows the output to a new device such as AirPods.
@MainActor
final class VisualizerOutputWatch {
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var started: (() -> Void)?
    private lazy var deviceListener = Self.listener { [weak self] in self?.rebind() }
    private lazy var runningListener = Self.listener { [weak self] in self?.check() }

    func watch(_ started: @escaping () -> Void) {
        guard self.started == nil else { return }
        self.started = started
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, deviceListener)
        rebind()
    }

    func stop() {
        guard started != nil else { return }
        started = nil
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, deviceListener)
        unbind()
    }

    private func rebind() {
        guard started != nil else { return }
        unbind()
        guard let output = VisualizerScreenSignals.outputDevice else { return }
        device = output
        var address = Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
        AudioObjectAddPropertyListenerBlock(device, &address, .main, runningListener)
        check()
    }

    private func unbind() {
        guard device != kAudioObjectUnknown else { return }
        var address = Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
        AudioObjectRemovePropertyListenerBlock(device, &address, .main, runningListener)
        device = AudioObjectID(kAudioObjectUnknown)
    }

    private func check() {
        if device != kAudioObjectUnknown, VisualizerScreenSignals.isRunning(device) {
            started?()
        }
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    /// Made outside the main actor, like the tap's: the block runs on Core
    /// Audio's side, and a closure formed in a main-actor method would trap there.
    private nonisolated static func listener(_ action: @escaping @MainActor @Sendable () -> Void) -> AudioObjectPropertyListenerBlock {
        { _, _ in Task { @MainActor in action() } }
    }
}

/// The drawing clock every visualizer shares: a display link on its view
/// that runs the engine's analyser and then draw, at full rate while sound
/// plays and slower while it's idle. Once silent it keeps its last frame
/// instead of drawing it again, pauses while it can't be seen, and pauses
/// fully while the engine rests, until the engine wakes it.
///
/// The display link holds the loop until stop invalidates it.
@MainActor
final class VisualizerDrawLoop: NSObject {
    private static let idleRate: Float = 10

    private let engine: VisualizerEngine
    private let rate: Float
    private let draw: (CFTimeInterval) -> Void
    /// Called as sound starts or stops, after the rate has changed.
    var onIdleChange: ((Bool) -> Void)?
    private(set) var isIdle: Bool
    private var link: CADisplayLink?
    private var isVisible = true
    private var drewQuietFrame = false
    private var occlusionObserver: (any NSObjectProtocol)?

    /// startsIdle draws as if silent until sound arrives. A window given in
    /// pausesWhileCovered stops the loop while other windows cover it.
    init(
        view: NSView,
        engine: VisualizerEngine,
        rate: Float,
        startsIdle: Bool = false,
        pausesWhileCovered window: NSWindow? = nil,
        draw: @escaping (CFTimeInterval) -> Void
    ) {
        self.engine = engine
        self.rate = rate
        self.draw = draw
        isIdle = startsIdle
        super.init()
        attach(to: view)
        engine.setVisible(true, for: self)
        engine.onWake(for: self) { [weak self] in self?.updatePause() }
        if let window {
            occlusionObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self, weak window] _ in
                MainActor.assumeIsolated { self?.setVisible(window?.occlusionState.contains(.visible) ?? false) }
            }
            setVisible(window.occlusionState.contains(.visible))
        }
    }

    /// Draws on view's display from now on, as after a widget is rebuilt at a new size.
    func attach(to view: NSView) {
        link?.invalidate()
        let link = view.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        drewQuietFrame = false
        applyRate()
        updatePause()
    }

    /// Whether it can be seen: Thaw shows or hides the item, or a window is covered.
    func setVisible(_ visible: Bool) {
        guard visible != isVisible else { return }
        isVisible = visible
        updatePause()
        engine.setVisible(visible, for: self)
    }

    /// Draws the next frame even if nothing has changed, as after new settings.
    func redraw() {
        drewQuietFrame = false
        updatePause()
    }

    func stop() {
        link?.invalidate()
        link = nil
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
        }
        occlusionObserver = nil
        engine.onWake(for: self, nil)
        engine.setVisible(false, for: self)
    }

    /// While the engine rests, the last quiet frame stays up.
    private func updatePause() {
        link?.isPaused = !isVisible || (engine.isResting && drewQuietFrame)
    }

    private func applyRate() {
        let rate = isIdle ? Self.idleRate : rate
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate, preferred: rate)
    }

    @objc private func tick(_ link: CADisplayLink) {
        engine.prepare(now: link.timestamp)
        if engine.isIdle != isIdle {
            isIdle = engine.isIdle
            applyRate()
            onIdleChange?(isIdle)
        }
        // Silent and every bar has fallen: keep the last frame instead of drawing it again.
        if engine.isQuiet {
            guard !drewQuietFrame else {
                updatePause()
                return
            }
            drewQuietFrame = true
        } else {
            drewQuietFrame = false
        }
        draw(link.timestamp)
    }
}
