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
    /// Whether the widget can be dragged while widgets are being edited.
    private let isMovable: Bool
    /// The edges that resize it while widgets are being edited. A panel made
    /// resizable can also be resized from its window edges at any time.
    private var editEdges: DeskEdges
    /// Whether editing draws an outline round it, or only grips on its edges.
    private let showsOutline: Bool
    private let minSize: CGSize
    private let maxSize: CGSize
    private(set) var isVisible = false
    /// Whether the panel is the key window, for a widget's keyboard shortcuts.
    var isKey: Bool { panel.isKeyWindow }
    var onVisibilityChange: ((Bool) -> Void)?
    /// Called with the new frame when the person drags the card, not when it's
    /// placed in code or macOS moves it off a display that went away.
    var onMoved: ((CGRect) -> Void)?
    /// Called with the new frame when the person finishes resizing a resizable panel.
    var onResized: ((CGRect) -> Void)?

    init(
        frame: CGRect,
        isMovable: Bool,
        content: NSView,
        resizable: Bool = false,
        editEdges: DeskEdges = [],
        showsOutline: Bool = true,
        minSize: CGSize? = nil,
        maxSize: CGSize? = nil
    ) {
        self.isMovable = isMovable
        self.editEdges = editEdges
        self.showsOutline = showsOutline
        self.minSize = minSize ?? .zero
        self.maxSize = maxSize ?? CGSize(width: 10000, height: 10000)
        self.content = content
        var style: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]
        if resizable { style.insert(.resizable) }
        panel = DeskKeyPanel(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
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

    /// While widgets are being edited, the widget drags from its middle,
    /// resizes from its edges and shows an outline with handles; otherwise
    /// clicks go to the widget.
    func setMoving(_ moving: Bool) {
        guard isMovable || !editEdges.isEmpty, moving != (shield != nil), let container = panel.contentView else { return }
        if moving {
            let shield = DeskMoveShield(frame: container.bounds)
            shield.autoresizingMask = [.width, .height]
            shield.isMovable = isMovable
            shield.edges = editEdges
            shield.showsOutline = showsOutline
            shield.minSize = minSize
            shield.maxSize = maxSize
            shield.onResized = { [weak self] frame in self?.onResized?(frame) }
            container.addSubview(shield)
            self.shield = shield
        } else {
            shield?.removeFromSuperview()
            shield = nil
        }
    }

    /// Changes which edges resize it while editing, as when the Timeline
    /// moves to the other side of its display.
    func setEditEdges(_ edges: DeskEdges) {
        editEdges = edges
        shield?.edges = edges
    }

    func close() {
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
        }
        occlusionObserver = nil
        if handleDrag != nil {
            handleDrag = nil
            NSCursor.pop()
        }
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

    /// Moves the panel with the pointer while a handle inside the widget is
    /// dragged, such as Encore's ••• button, and saves its place once it's let
    /// go. The pointer is read on the screen, not in the view, which moves too.
    func dragByHandle(ended: Bool) {
        let mouse = NSEvent.mouseLocation
        guard let drag = handleDrag else {
            guard !ended else { return }
            handleDrag = (mouse, panel.frame.origin)
            NSCursor.closedHand.push()
            return
        }
        panel.setFrameOrigin(Self.dragged(drag.origin, from: drag.mouse, to: mouse))
        if ended {
            handleDrag = nil
            NSCursor.pop()
            onMoved?(panel.frame)
        }
    }

    /// Where a window that was at origin goes when the pointer moves from start to mouse.
    nonisolated static func dragged(_ origin: CGPoint, from start: CGPoint, to mouse: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + mouse.x - start.x, y: origin.y + mouse.y - start.y)
    }

    /// The pointer and the window's origin when a handle drag began.
    private var handleDrag: (mouse: CGPoint, origin: CGPoint)?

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

/// A borderless panel never takes the keyboard unless it says it can, so a
/// widget's text field, such as Encore's search, couldn't be typed in. With
/// becomesKeyOnlyIfNeeded it takes the keyboard only for a click in a field.
private final class DeskKeyPanel: NSPanel {
    override var canBecomeKey: Bool {
        true
    }
}

/// Hosts a widget's SwiftUI view in a window of a background app: the first
/// click counts, a right-click opens the widget's menu (or the menu of the view
/// under the pointer, such as a song in YouTube Music), and the pointer is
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

    /// A click on the widget itself, such as on a button, leaves the keyboard
    /// with the app in front; only a text field inside takes it.
    override var needsPanelToBecomeKey: Bool {
        false
    }

    override func rightMouseDown(with event: NSEvent) {
        // A view with a context menu of its own answers menu(for:) with it;
        // the default handling then shows that one.
        if menu(for: event) == nil, let menu = contextMenu?() {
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
