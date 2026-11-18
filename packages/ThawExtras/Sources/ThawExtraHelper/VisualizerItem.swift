//
//  VisualizerItem.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import QuartzCore

/// The visualizer's settings, sent by the app in the widget snapshot. Must
/// match the app's copy (Thaw/MenubarFork/Widgets/MenubarWidgetChannel.swift).
struct MenubarVisualizerOptions: Codable, Equatable {
    /// "spectrum" (bars rising from the bottom) or "mirrored" (bars growing
    /// both ways from the middle).
    var style: String?
    /// How many bars.
    var bars: Int?
    /// "menubar" (the menu bar's own text colour) or "accent" (the theme's
    /// accent, or the system's without a theme).
    var colour: String?
}

/// The bars' geometry, kept apart from the drawing so it can be tested.
enum VisualizerBars {
    static let barWidth: CGFloat = 2
    static let gap: CGFloat = 1.5
    static let maxHeight: CGFloat = 14
    static let minHeight: CGFloat = 2
    /// Space either side of the bars inside the item.
    static let padding: CGFloat = 3
    static let barRange = 3 ... 24
    static let defaultBars = 7

    static func clampedCount(_ requested: Int?) -> Int {
        min(max(requested ?? defaultBars, barRange.lowerBound), barRange.upperBound)
    }

    /// The item's width for count bars.
    static func length(bars count: Int) -> CGFloat {
        CGFloat(count) * barWidth + CGFloat(count - 1) * gap + padding * 2
    }

    /// Each bar's level, 0…1: the loudest band in its share of the spectrum.
    /// The top sixth is left out, since music rarely reaches it.
    static func levels(bands: [Float], count: Int) -> [Float] {
        guard count > 0, !bands.isEmpty else { return [] }
        let usable = max(count, bands.count * 5 / 6)
        return (0 ..< count).map { index in
            let start = min(index * usable / count, bands.count - 1)
            let end = min(max(start + 1, (index + 1) * usable / count), bands.count)
            return bands[start ..< end].max() ?? 0
        }
    }

    /// Where bar index sits in a box of the given height, for a level.
    static func frame(index: Int, level: Float, height: CGFloat, mirrored: Bool) -> CGRect {
        let barHeight = minHeight + CGFloat(min(max(level, 0), 1)) * (maxHeight - minHeight)
        let x = padding + CGFloat(index) * (barWidth + gap)
        let y = mirrored ? (height - barHeight) / 2 : (height - maxHeight) / 2
        return CGRect(x: x, y: y, width: barWidth, height: barHeight)
    }
}

/// A live spectrum of what the Mac is playing, drawn in the widget's own
/// menu bar item.
///
/// Everything happens in this helper: the audio tap, the FFT and the bars,
/// which are plain Core Animation layers moved about 30 times a second. The
/// window server draws them, so no picture is made per frame and nothing
/// crosses between processes but the layer changes. The app only sends the
/// settings, in the widget snapshot.
///
/// It stops drawing, and soon stops listening, while Thaw hides the item,
/// while the displays sleep, and while nothing has played for a few seconds.
@MainActor
final class VisualizerItem: NSObject {
    private static let frameRate: Float = 30
    private static let idleFrameRate: Float = 10

    private let statusItem: NSStatusItem
    private let container = CALayer()
    private var bars: [CALayer] = []
    private let tap = VisualizerAudioTap()
    private let analyzer = VisualizerAnalyzer()
    private var options = MenubarVisualizerOptions()
    private var themeColors: MenubarWidgetColors?
    private var link: CADisplayLink?
    private var isShown = true
    private var displaysAsleep = false
    private var idle = false
    private var drewQuietFrame = false
    private var drawnDark: Bool?
    private var stopListeningTimer: Timer?
    private var appearanceObservation: NSKeyValueObservation?

    init(statusItem: NSStatusItem) {
        self.statusItem = statusItem
        super.init()
        if let button = statusItem.button {
            button.title = ""
            button.image = nil
            button.imagePosition = .noImage
            button.wantsLayer = true
            button.layer?.addSublayer(container)
            appearanceObservation = button.observe(\.effectiveAppearance) { [weak self] _, _ in
                Task { @MainActor in self?.recolourIfNeeded() }
            }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(displaysSlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displaysWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        rebuildBars()
        startDrawing()
    }

    /// A line for the top of the menu: whether it hears anything.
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

    // MARK: Settings

    /// New settings from the app's snapshot.
    func apply(_ newOptions: MenubarVisualizerOptions?, colors: MenubarWidgetColors?) {
        let newOptions = newOptions ?? MenubarVisualizerOptions()
        let countChanged = VisualizerBars.clampedCount(newOptions.bars) != bars.count
        let looksChanged = newOptions.colour != options.colour || colors != themeColors
        options = newOptions
        themeColors = colors
        if countChanged {
            rebuildBars()
        } else if looksChanged {
            drawnDark = nil
            recolourIfNeeded()
        }
        drewQuietFrame = false
        draw()
    }

    /// Thaw shows or hides the item.
    func setShown(_ shown: Bool) {
        guard shown != isShown else { return }
        isShown = shown
        updateRunning()
    }

    // MARK: Drawing

    private func rebuildBars() {
        let count = VisualizerBars.clampedCount(options.bars)
        statusItem.length = VisualizerBars.length(bars: count)
        bars.forEach { $0.removeFromSuperlayer() }
        bars = (0 ..< count).map { _ in
            let bar = CALayer()
            bar.cornerRadius = VisualizerBars.barWidth / 2
            container.addSublayer(bar)
            return bar
        }
        drawnDark = nil
        recolourIfNeeded()
    }

    private var isDark: Bool {
        statusItem.button?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    /// Bars take the menu bar's text colour or the accent, redone only when
    /// the bar really turns light or dark (redoing it on every appearance
    /// report can loop).
    private func recolourIfNeeded() {
        let dark = isDark
        guard dark != drawnDark, let button = statusItem.button else { return }
        drawnDark = dark
        var colour: CGColor?
        button.effectiveAppearance.performAsCurrentDrawingAppearance {
            if self.options.colour == "accent" {
                colour = (self.themeColors.flatMap { $0.resolve($0.accent, isDark: dark) } ?? NSColor.controlAccentColor).cgColor
            } else {
                colour = NSColor.labelColor.cgColor
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bars.forEach { $0.backgroundColor = colour }
        CATransaction.commit()
    }

    private func startDrawing() {
        guard link == nil, let button = statusItem.button else { return }
        let link = button.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        applyFrameRate()
        updateRunning()
    }

    private func applyFrameRate() {
        let rate = idle ? Self.idleFrameRate : Self.frameRate
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate, preferred: rate)
    }

    @objc private func tick(_ link: CADisplayLink) {
        analyzer.update(now: link.timestamp, ring: tap.ring, sampleRate: tap.sampleRate)
        let nowIdle = analyzer.silentFor > 3
        if nowIdle != idle {
            idle = nowIdle
            applyFrameRate()
        }
        // Silent and every bar has fallen: keep the last frame instead of drawing it again.
        let quiet = analyzer.silentFor > 4 && analyzer.loudestBand < 0.002
        if quiet {
            if drewQuietFrame { return }
            drewQuietFrame = true
        } else {
            drewQuietFrame = false
        }
        draw()
    }

    private func draw() {
        guard let button = statusItem.button else { return }
        let bounds = button.bounds
        let levels = VisualizerBars.levels(bands: analyzer.bands, count: bars.count)
        let mirrored = options.style == "mirrored"
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if container.frame != bounds {
            container.frame = bounds
        }
        for (index, bar) in bars.enumerated() {
            bar.frame = VisualizerBars.frame(index: index, level: levels[index], height: bounds.height, mirrored: mirrored)
        }
        CATransaction.commit()
    }

    // MARK: Running

    @objc private func displaysSlept() {
        displaysAsleep = true
        updateRunning()
    }

    @objc private func displaysWoke() {
        displaysAsleep = false
        updateRunning()
    }

    /// Draws and listens while the item can be seen. Listening stops a few
    /// seconds after it can't, so a quick hide and show doesn't restart the tap.
    private func updateRunning() {
        let running = isShown && !displaysAsleep
        link?.isPaused = !running
        if running {
            stopListeningTimer?.invalidate()
            stopListeningTimer = nil
            tap.start()
        } else if tap.isRunning, stopListeningTimer == nil {
            stopListeningTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.stopListeningTimer = nil
                    if !(self.isShown && !self.displaysAsleep) {
                        self.tap.stop()
                    }
                }
            }
        }
    }
}
