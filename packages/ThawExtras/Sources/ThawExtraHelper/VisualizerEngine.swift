//
//  VisualizerEngine.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit

/// The visualizer helper's one audio tap and analyser, shared by the menu
/// bar bars and every desktop widget.
///
/// Each of them says whether it can be seen. The tap listens while any can,
/// and stops 3 s after none can (or the displays sleep), so a quick hide and
/// show doesn't restart it.
@MainActor
final class VisualizerEngine {
    let tap = VisualizerAudioTap()
    let analyzer = VisualizerAnalyzer()
    private var visible: Set<ObjectIdentifier> = []
    private var displaysAsleep = false
    private var stopTimer: Timer?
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

    /// Runs the analyser for this display frame; later calls in the same frame do nothing.
    func prepare(now: CFTimeInterval) {
        analyzer.update(now: now, ring: tap.ring, sampleRate: tap.sampleRate)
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
        if !tap.isRunning {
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
            tap.start()
        } else if tap.isRunning, stopTimer == nil {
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
}
