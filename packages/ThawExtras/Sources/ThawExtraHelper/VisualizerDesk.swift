//
//  VisualizerDesk.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import QuartzCore

/// The visualizer's desktop widgets.
enum DeskWidgetKind: String, CaseIterable {
    case bars
    case ring
    case wave

    var size: CGSize {
        switch self {
        case .bars: CGSize(width: 520, height: 220)
        case .ring: CGSize(width: 320, height: 320)
        case .wave: CGSize(width: 480, height: 170)
        }
    }

    /// It can be resized from half its first size to twice it.
    var minSize: CGSize {
        CGSize(width: size.width / 2, height: size.height / 2)
    }

    var maxSize: CGSize {
        CGSize(width: size.width * 2, height: size.height * 2)
    }

    /// frame with its size kept between minSize and maxSize.
    func fitted(_ frame: CGRect) -> CGRect {
        let width = min(max(frame.width, minSize.width), maxSize.width)
        let height = min(max(frame.height, minSize.height), maxSize.height)
        return CGRect(x: frame.minX, y: frame.minY, width: width, height: height)
    }

    /// Where it first appears: bars bottom right, ring right of centre, wave bottom left.
    func defaultFrame(in area: CGRect) -> CGRect {
        let origin = switch self {
        case .bars: CGPoint(x: area.maxX - size.width - 60, y: area.minY + 60)
        case .ring: CGPoint(x: area.maxX - size.width - 80, y: area.midY - size.height / 2 + 40)
        case .wave: CGPoint(x: area.minX + 60, y: area.minY + 60)
        }
        return CGRect(origin: origin, size: size)
    }

    /// A saved place, kept only while some display still shows part of it.
    static func place(saved: String?, screens: [CGRect]) -> CGRect? {
        guard let saved else { return nil }
        let frame = NSRectFromString(saved)
        guard frame.width > 0, screens.contains(where: { $0.intersects(frame) }) else { return nil }
        return frame
    }

    /// The widget drawn at size, or at its first size.
    @MainActor
    func makeWidget(size: CGSize? = nil) -> DeskWidget {
        let size = size ?? self.size
        return switch self {
        case .bars: DeskBars(size: size)
        case .ring: DeskRing(size: size)
        case .wave: DeskWave(size: size)
        }
    }
}

/// Shows the desktop widgets the snapshot asks for, in its colours, and
/// lets them be dragged while it says so.
@MainActor
final class VisualizerDesk {
    private let engine: VisualizerEngine
    private var windows: [DeskWidgetKind: DeskWindow] = [:]
    private var palette = DeskPalette(hue: 0.75)
    private var isMoving = false

    init(engine: VisualizerEngine) {
        self.engine = engine
    }

    func apply(_ options: MenubarVisualizerOptions?, colors: MenubarWidgetColors?) {
        let moved = Self.takePlaces(options?.places)
        let wanted = Set((options?.desktop ?? []).compactMap(DeskWidgetKind.init(rawValue:)))
        let newPalette = DeskPalette(options: options, colors: colors)
        let paletteChanged = newPalette != palette
        palette = newPalette
        isMoving = options?.moving == true

        for kind in DeskWidgetKind.allCases {
            if wanted.contains(kind), windows[kind] == nil {
                windows[kind] = DeskWindow(kind: kind, palette: palette, engine: engine)
            } else if !wanted.contains(kind), let window = windows.removeValue(forKey: kind) {
                window.close()
            }
        }
        for window in windows.values {
            if paletteChanged {
                window.setPalette(palette)
            }
            window.setMoving(isMoving)
            window.setOpacity(options?.desktopOpacity?[window.kind.rawValue] ?? 1)
            if let frame = moved[window.kind] {
                window.move(to: frame)
            }
        }
    }

    static let placesSerialKey = "deskPlacesSerial"

    /// Saves the places a new request holds, so windows opened later start
    /// there too, and returns them. A request already applied returns none.
    static func takePlaces(_ places: MenubarVisualizerPlaces?, defaults: UserDefaults = .standard) -> [DeskWidgetKind: CGRect] {
        guard let places, places.serial != defaults.integer(forKey: placesSerialKey) else { return [:] }
        defaults.set(places.serial, forKey: placesSerialKey)
        var moved: [DeskWidgetKind: CGRect] = [:]
        for (name, frame) in places.frames {
            guard let kind = DeskWidgetKind(rawValue: name), NSRectFromString(frame).width > 0 else { continue }
            defaults.set(frame, forKey: "deskFrame.\(name)")
            moved[kind] = NSRectFromString(frame)
        }
        return moved
    }
}

/// One desktop widget in its own window: above the wallpaper, below the
/// desktop icons and every app, on every Space, never in ⌘-Tab or Mission
/// Control. It draws on its display's refresh and pauses while covered.
///
/// A non-activating panel, so dragging it while moving doesn't bring the
/// helper forward and take the menu bar's app menus with it.
@MainActor
final class DeskWindow: NSObject, NSWindowDelegate {
    private static let frameRate: Float = 60
    private static let idleFrameRate: Float = 10

    let kind: DeskWidgetKind
    private let panel: NSPanel
    /// Built for one size, so it's built again when the window is resized.
    private var widget: DeskWidget
    private var palette: DeskPalette
    private weak var engine: VisualizerEngine?
    private var link: CADisplayLink?
    private var isVisible = true
    private var idle = false
    private var drewQuietFrame = false
    private var occlusionObserver: (any NSObjectProtocol)?
    /// Over the widget while widgets are being edited.
    private var shield: DeskWidgetShield?

    private var frameKey: String {
        "deskFrame.\(kind.rawValue)"
    }

    init(kind: DeskWidgetKind, palette: DeskPalette, engine: VisualizerEngine) {
        self.kind = kind
        self.engine = engine
        self.palette = palette
        let screens = NSScreen.screens.map(\.frame)
        let area = NSScreen.screens.first?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let frame = kind.fitted(
            DeskWidgetKind.place(saved: UserDefaults.standard.string(forKey: "deskFrame.\(kind.rawValue)"), screens: screens)
                ?? kind.defaultFrame(in: area)
        )
        widget = kind.makeWidget(size: frame.size)
        widget.setPalette(palette)
        panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()

        panel.level = Self.restingLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        let host = DeskHostView(widget: widget)
        panel.contentView = host
        panel.delegate = self
        panel.orderFrontRegardless()

        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.occlusionChanged() }
        }
        let link = host.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        applyRate()
        engine.setVisible(true, for: self)
    }

    func close() {
        link?.invalidate()
        link = nil
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
        }
        engine?.setVisible(false, for: self)
        panel.delegate = nil
        panel.orderOut(nil)
        panel.contentView = nil
        panel.close()
    }

    /// Puts the widget where Settings placed it, at the size it has there;
    /// takePlaces has saved it.
    func move(to frame: CGRect) {
        panel.setFrame(kind.fitted(frame), display: true)
        redrawIfResized()
    }

    /// How see-through the widget is, from its look in the app's Desktop Widgets.
    func setOpacity(_ opacity: Double) {
        let alpha = CGFloat(min(max(opacity, 0.3), 1))
        if panel.alphaValue != alpha {
            panel.alphaValue = alpha
        }
    }

    func setPalette(_ palette: DeskPalette) {
        self.palette = palette
        widget.setPalette(palette) // outside a frame's transaction, so the colours ease over
    }

    /// Builds the widget again at the window's size once that has changed,
    /// with a new host view and display link for it.
    private func redrawIfResized() {
        let size = panel.frame.size
        guard size != widget.size else { return }
        link?.invalidate()
        let widget = kind.makeWidget(size: size)
        widget.setPalette(palette)
        self.widget = widget
        let host = DeskHostView(widget: widget)
        panel.contentView = host
        if let shield {
            shield.frame = host.bounds
            host.addSubview(shield)
        }
        let link = host.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        link.isPaused = !isVisible
        self.link = link
        drewQuietFrame = false
        applyRate()
    }

    /// Just above the wallpaper, under the desktop icons.
    static let restingLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 2)
    /// Just above the desktop icons, still under every app. Finder's icon
    /// window covers each whole display and takes every click on the
    /// desktop, so a widget under it can't be grabbed.
    static let movingLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

    /// While widgets are being edited, the widget rises above the icons,
    /// takes the mouse, drags from its middle and resizes from its edges and
    /// corners; otherwise it sits under the icons and clicks go through to
    /// the desktop.
    ///
    /// The box gets a 1% fill while moving: invisible, but macOS passes clicks
    /// through fully clear pixels, which would leave only the drawn parts grabbable.
    func setMoving(_ moving: Bool) {
        guard panel.ignoresMouseEvents == moving else { return }
        panel.ignoresMouseEvents = !moving
        panel.level = moving ? Self.movingLevel : Self.restingLevel
        panel.backgroundColor = moving ? NSColor(white: 0, alpha: 0.01) : .clear
        if moving, let host = panel.contentView {
            let shield = DeskWidgetShield(frame: host.bounds)
            shield.autoresizingMask = [.width, .height]
            shield.minSize = kind.minSize
            shield.maxSize = kind.maxSize
            shield.onResized = { [weak self] _ in self?.resizeEnded() }
            host.addSubview(shield)
            self.shield = shield
        } else {
            shield?.removeFromSuperview()
            shield = nil
        }
    }

    private func applyRate() {
        let rate = idle ? Self.idleFrameRate : Self.frameRate
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: idle ? 5 : 30, maximum: rate, preferred: rate)
    }

    private func occlusionChanged() {
        let visible = panel.occlusionState.contains(.visible)
        guard visible != isVisible else { return }
        isVisible = visible
        link?.isPaused = !visible
        engine?.setVisible(visible, for: self)
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let engine else { return }
        engine.prepare(now: link.timestamp)
        if engine.isIdle != idle {
            idle = engine.isIdle
            applyRate()
        }
        // Silent and every bar has fallen: keep the last frame instead of drawing it again.
        if engine.isQuiet {
            if drewQuietFrame { return }
            drewQuietFrame = true
        } else {
            drewQuietFrame = false
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        widget.update(engine.analyzer.frame)
        CATransaction.commit()
    }

    /// Saves where it's dragged while widgets are edited. A move macOS makes,
    /// as when its display is unplugged, isn't saved, so the app's layout for
    /// those displays keeps the place the widget was given.
    func windowDidMove(_: Notification) {
        guard shield != nil else { return }
        UserDefaults.standard.set(NSStringFromRect(panel.frame), forKey: frameKey)
    }

    /// The widget keeps its old drawing while an edge is dragged, and is
    /// drawn again at the new size once it's let go.
    private func resizeEnded() {
        redrawIfResized()
        UserDefaults.standard.set(NSStringFromRect(panel.frame), forKey: frameKey)
    }
}

/// Hosts a desktop widget's layers and keeps them at the window's Retina scale.
final class DeskHostView: NSView {
    private let widget: DeskWidget

    init(widget: DeskWidget) {
        self.widget = widget
        super.init(frame: CGRect(origin: .zero, size: widget.size))
        wantsLayer = true
        layer?.addSublayer(widget.root)
        widget.root.setContentsScaleRecursively(NSScreen.screens.first?.backingScaleFactor ?? 2)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        widget.root.setContentsScaleRecursively(window?.backingScaleFactor ?? 2)
    }

    /// The helper is never the active app, so every click is a first click;
    /// without this the first one is swallowed and nothing drags.
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    /// Reached only while moving (the window ignores the mouse otherwise):
    /// the press drags the window, and windowDidMove saves where it lands.
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}
