//
//  DeskEditBar.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import SwiftUI

/// While the desktop widgets are being edited: a bar at the top of each
/// display that says what can be done and holds the Done button, and Esc,
/// whichever app is in front, to stop.
@MainActor
final class DeskEditBar {
    private var panels: [NSPanel] = []
    private var monitors: [Any] = []
    private let look: DeskLook
    private let onDone: () -> Void

    init(look: DeskLook, onDone: @escaping () -> Void) {
        self.look = look
        self.onDone = onDone
    }

    func show() {
        guard panels.isEmpty else { return }
        panels = NSScreen.screens.map(makePanel)
        // Menubar is never the active app, so Esc is heard globally, with the
        // Accessibility access it already has; locally too, for its own windows.
        let done = onDone
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { event in
            guard event.keyCode == 53 else { return }
            MainActor.assumeIsolated { done() }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { event in
            guard event.keyCode == 53 else { return event }
            MainActor.assumeIsolated { done() }
            return nil
        }) {
            monitors.append(local)
        }
    }

    func close() {
        for panel in panels {
            panel.orderOut(nil)
            panel.close()
        }
        panels = []
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    /// Puts a bar on each display there is now, after one is plugged in or out.
    func refresh() {
        guard !panels.isEmpty else { return }
        close()
        show()
    }

    private func makePanel(on screen: NSScreen) -> NSPanel {
        let host = DeskHostingView(rootView: DeskEditBarView(look: look, onDone: onDone))
        let size = host.fittingSize
        let area = screen.visibleFrame
        let frame = CGRect(x: area.midX - size.width / 2, y: area.maxY - size.height - 12, width: size.width, height: size.height)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Above the widgets being edited and the windows over them, so it's always in sight.
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        panel.contentView = host
        panel.orderFrontRegardless()
        return panel
    }
}

private struct DeskEditBarView: View {
    var look: DeskLook
    var onDone: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "rectangle.and.hand.point.up.left")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(look.accent(scheme))
            VStack(alignment: .leading, spacing: 1) {
                Text("Editing desktop widgets")
                    .font(.system(size: 13, weight: .semibold))
                Text("Drag a widget to move it, or a handle on its edge to resize it.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .fixedSize()
            Button("Done", action: onDone)
                .buttonStyle(DeskPillButtonStyle(color: look.accent(scheme)))
                .keyboardShortcut(.defaultAction)
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.vertical, 10)
        .background(DeskGlass(cornerRadius: 24))
        .fixedSize()
    }
}
