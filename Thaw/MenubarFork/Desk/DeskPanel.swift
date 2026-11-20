//
//  DeskPanel.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import SwiftUI

/// One desktop widget in its own window: just above Finder's desktop icons,
/// so it can be clicked, and under every app's windows, on every Space, never
/// in ⌘-Tab or Mission Control.
///
/// A non-activating panel, so clicking it doesn't bring Menubar forward and
/// take the menu bar's app menus with it. It tells its owner when windows
/// cover or uncover it, so work for an unseen widget can stop.
@MainActor
final class DeskPanel: NSObject, NSWindowDelegate {
    /// Finder's icon window covers each whole display and takes every click
    /// on the desktop, so a widget that takes clicks has to be above it.
    static let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

    private let panel: NSPanel
    private let content: NSView
    private var shield: DeskMoveShield?
    private var occlusionObserver: (any NSObjectProtocol)?
    /// Whether the widget can be dragged while widgets are being moved.
    private let isMovable: Bool
    private(set) var isVisible = false
    /// Whether the panel is the key window, for a widget's keyboard shortcuts.
    var isKey: Bool { panel.isKeyWindow }
    var onVisibilityChange: ((Bool) -> Void)?
    /// Called with the new frame when the person drags the card, not when it's
    /// placed in code or macOS moves it off a display that went away.
    var onMoved: ((CGRect) -> Void)?
    /// Called with the new frame when the person finishes resizing a resizable panel.
    var onResized: ((CGRect) -> Void)?

    init(frame: CGRect, isMovable: Bool, content: NSView, resizable: Bool = false, minSize: CGSize? = nil, maxSize: CGSize? = nil) {
        self.isMovable = isMovable
        self.content = content
        var style: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]
        if resizable { style.insert(.resizable) }
        panel = NSPanel(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
        super.init()
        panel.level = Self.level
        if let minSize { panel.minSize = minSize }
        if let maxSize { panel.maxSize = maxSize }
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        content.frame = CGRect(origin: .zero, size: frame.size)
        content.autoresizingMask = [.width, .height]
        let container = NSView(frame: CGRect(origin: .zero, size: frame.size))
        container.addSubview(content)
        panel.contentView = container
        panel.delegate = self
        panel.orderFrontRegardless()
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.occlusionChanged() }
        }
        occlusionChanged()
    }

    var frame: CGRect {
        panel.frame
    }

    func setFrame(_ frame: CGRect) {
        guard frame != panel.frame else { return }
        isPlacing = true
        panel.setFrame(frame, display: true)
        isPlacing = false
    }

    /// Raises the panel above other windows, or drops it back to the desktop.
    func setFloating(_ floating: Bool) {
        panel.level = floating ? .floating : Self.level
    }

    /// Whether the panel is on the screen, covered or not; false once it's taken off.
    var isShown: Bool {
        panel.isVisible
    }

    /// Takes the panel off the screen, or puts it back, without closing it.
    func setShown(_ shown: Bool) {
        guard shown != panel.isVisible else { return }
        if shown {
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
    }

    /// While moving, the card drags from anywhere in it and shows a dashed
    /// outline; otherwise clicks go to the widget.
    func setMoving(_ moving: Bool) {
        guard isMovable, moving != (shield != nil), let container = panel.contentView else { return }
        if moving {
            let shield = DeskMoveShield(frame: container.bounds)
            shield.autoresizingMask = [.width, .height]
            container.addSubview(shield)
            self.shield = shield
        } else {
            shield?.removeFromSuperview()
            shield = nil
        }
    }

    func close() {
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
        }
        occlusionObserver = nil
        onVisibilityChange = nil
        onMoved = nil
        onResized = nil
        panel.delegate = nil
        panel.orderOut(nil)
        panel.contentView = nil
        panel.close()
    }

    private func occlusionChanged() {
        let visible = panel.occlusionState.contains(.visible)
        guard visible != isVisible else { return }
        isVisible = visible
        onVisibilityChange?(visible)
    }

    func windowDidMove(_: Notification) {
        guard shield != nil, !isPlacing else { return }
        onMoved?(panel.frame)
    }

    func windowDidEndLiveResize(_: Notification) {
        guard !isPlacing else { return }
        onResized?(panel.frame)
    }

    /// Set while the frame is changed in code, which isn't a drag.
    private var isPlacing = false
}

/// Lies over a card while widgets are being moved: takes every click, drags
/// the window and draws a dashed outline so it's clear the card is movable.
private final class DeskMoveShield: NSView {
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func draw(_: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: DeskLook.cornerRadius, yRadius: DeskLook.cornerRadius)
        path.lineWidth = 2
        path.setLineDash([6, 4], count: 2, phase: 0)
        NSColor.controlAccentColor.withAlphaComponent(0.9).setStroke()
        path.stroke()
    }
}

/// Hosts a widget's SwiftUI view in a window of a background app: the first
/// click counts, a right-click opens the widget's menu, and the pointer is
/// reported as it moves over the view.
final class DeskHostingView<Content: View>: NSHostingView<Content> {
    var contextMenu: (() -> NSMenu?)?
    /// The pointer in the view, from its top left, or nil once it leaves.
    var onPointer: ((CGPoint?) -> Void)? {
        didSet { updateTrackingAreas() }
    }

    private var pointerArea: NSTrackingArea?

    required init(rootView: Content) {
        super.init(rootView: rootView)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    /// Menubar is never the active app, so every click is a first click;
    /// without this it would be swallowed.
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    override func rightMouseDown(with event: NSEvent) {
        if let menu = contextMenu?() {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        } else {
            super.rightMouseDown(with: event)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerArea {
            removeTrackingArea(pointerArea)
            self.pointerArea = nil
        }
        guard onPointer != nil else { return }
        // Active always: the app is never active, but the pointer still matters.
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        pointerArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        onPointer?(topLeftPoint(event))
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onPointer?(topLeftPoint(event))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onPointer?(nil)
    }

    private func topLeftPoint(_ event: NSEvent) -> CGPoint {
        let point = convert(event.locationInWindow, from: nil)
        return isFlipped ? point : CGPoint(x: point.x, y: bounds.height - point.y)
    }
}

/// The menu entries every desktop widget shares.
@MainActor
enum DeskMenu {
    static func item(_ title: String, symbol: String? = nil, action: @escaping () -> Void) -> NSMenuItem {
        let runner = DeskMenuAction(action)
        let item = NSMenuItem(title: title, action: #selector(DeskMenuAction.run), keyEquivalent: "")
        item.target = runner
        // The target is weak; the item keeps the action alive.
        item.representedObject = runner
        if let symbol {
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        return item
    }
}

/// Runs a menu item's closure.
private final class DeskMenuAction: NSObject {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func run() {
        handler()
    }
}
