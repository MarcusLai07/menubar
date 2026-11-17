//
//  MenubarSetup.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import AppKit
import SwiftUI
import ThawUI

/// A short welcome for the Menubar fork's own parts, shown once after Thaw's
/// own onboarding: desktop switching, the lights and a theme.
@MainActor
enum MenubarSetup {
    static let doneKey = "menubarSetupVersion"
    /// Raised when the welcome gains a step worth showing again.
    static let currentVersion = 1

    private static var window: NSWindow?

    /// Shows the welcome if it hasn't been seen and Thaw's onboarding is done.
    static func showIfNeeded(appState: AppState) {
        guard UserDefaults.standard.integer(forKey: doneKey) < currentVersion,
              Defaults.bool(forKey: .hasSeenOnboarding)
        else {
            return
        }
        show(appState: appState)
    }

    static func show(appState: AppState) {
        if let window {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let view = MenubarSetupView(
            openAppearance: { [weak appState] in
                guard let appState else { return }
                appState.navigationState.settingsNavigationIdentifier = .menuBarAppearance
                appState.openWindow(.settings)
            },
            done: { close() }
        )
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = String(localized: "Welcome to Menubar")
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// About's "Show Welcome Screens Again": Thaw's welcome, then this one
    /// once Thaw's window closes.
    static func replayWithThaw(appState: AppState) {
        appState.replayOnboarding()
        if let replayObserver {
            NotificationCenter.default.removeObserver(replayObserver)
        }
        replayObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard window?.identifier?.rawValue.hasPrefix(ThawWindowIdentifier.permissions.rawValue) == true else { return }
                if let replayObserver {
                    NotificationCenter.default.removeObserver(replayObserver)
                }
                replayObserver = nil
                Task { @MainActor [weak appState] in
                    try? await Task.sleep(for: .milliseconds(400))
                    if let appState {
                        show(appState: appState)
                    }
                }
            }
        }
    }

    /// Waits for Thaw's welcome to close, while a replay is pending.
    private static var replayObserver: (any NSObjectProtocol)?

    private static func close() {
        UserDefaults.standard.set(currentVersion, forKey: doneKey)
        window?.close()
        window = nil
    }
}

private struct MenubarSetupView: View {
    let openAppearance: () -> Void
    let done: () -> Void

    @Bindable private var desktops = MenubarFork.desktops
    @Bindable private var lights = MenubarFork.lights

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Menubar adds a few things to Thaw. Set them up now, or later in Settings › Widgets.")
                .foregroundStyle(.secondary)
            step(
                "Desktops",
                detail: desktops.isMissingShortcuts
                    ? "Your desktops show as tiles in the menu bar. Clicking one switches with a ⌃⌥⌘ shortcut Menubar can set up; your other shortcuts stay as they are."
                    : "Your desktops show as tiles in the menu bar, and every one can be switched to."
            ) {
                if desktops.isMissingShortcuts {
                    Button("Set Up Shortcuts") { desktops.setUpShortcuts() }
                } else {
                    Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                }
            }
            step("Mic and camera lights", detail: "An orange or green dot while a microphone or camera is in use.") {
                Toggle("Show", isOn: $lights.isEnabled).labelsHidden()
            }
            step("A theme", detail: "Colours for the menu bar and Menubar's tiles, following light and dark mode.") {
                Button("Pick a Theme…", action: openAppearance)
            }
            HStack {
                Spacer()
                Button("Done", action: done).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
        .task { desktops.refresh() }
    }

    private func step(_ title: LocalizedStringKey, detail: LocalizedStringKey, @ViewBuilder action: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            action()
        }
    }
}
