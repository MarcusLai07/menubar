//
//  MenubarLiveWallpaperSettings.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import Observation
import SwiftUI
import ThawUI
import UniformTypeIdentifiers

/// The Live Wallpaper section of Desktop Widgets: the video, the desktop
/// switch and adding it to macOS's wallpapers for the lock screen and the
/// screen saver. The lock screen work runs here, in the Settings process.
struct MenubarLiveWallpaperSettings: View {
    @Bindable var wallpaper: MenubarLiveWallpaper
    @State private var lockScreen: LiveWallpaperLockScreen

    /// lockScreen is the real aerials folder outside tests.
    init(wallpaper: MenubarLiveWallpaper, lockScreen: LiveWallpaperLockScreen = LiveWallpaperLockScreen()) {
        self.wallpaper = wallpaper
        _lockScreen = State(initialValue: lockScreen)
    }

    var body: some View {
        Text("A video of your own as the wallpaper: moving on the desktop, and as the lock screen and screen saver.")
            .foregroundStyle(ThawInk.supporting)
        LabeledContent("Video") {
            HStack(spacing: 8) {
                Text(wallpaper.video?.lastPathComponent ?? String(localized: "None chosen"))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Button("Choose…", action: chooseVideo)
                    .buttonStyle(.settingsGlass)
            }
        }
        .annotation("Any movie file. Landscape videos fill a display best.")
        Toggle("On the desktop", isOn: $wallpaper.isOnDesktop)
            .disabled(wallpaper.video == nil)
            .annotation("Plays without sound on every display, under your icons, widgets and windows. It rests while windows cover it, while the displays sleep and while your Mac is locked.")
        Toggle("Pause on battery power", isOn: $wallpaper.pausesOnBattery)
            .annotation("It always rests in Low Power Mode.")
        LabeledContent("Lock screen and screen saver") {
            lockScreenControls
        }
        .annotation("Adds the video to macOS's own moving wallpapers, re-encoded the way they need: up to the first minute, at 240 frames a second, with frames made between the video's own so the lock screen's slow motion stays smooth. A minute of 4K takes a few minutes. Then choose it under Menubar in System Settings › Wallpaper, and turn on Show as Screen Saver: it plays as the screen saver, keeps playing behind the lock screen, and slows to a still on the desktop when you unlock. Menubar keeps a copy of macOS's wallpaper list before changing it. This uses parts of macOS that Apple doesn't document, so a macOS update may stop it working.")
        .onAppear { lockScreen.refresh() }
    }

    private var lockScreenControls: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if let progress = lockScreen.progress {
                HStack(spacing: 8) {
                    ProgressView(value: progress)
                        .frame(width: 140)
                    Button("Cancel") { lockScreen.cancel() }
                        .buttonStyle(.settingsGlass)
                }
            } else {
                HStack(spacing: 8) {
                    if lockScreen.isInstalled {
                        Button("Remove") { lockScreen.remove() }
                            .buttonStyle(.settingsGlass)
                    }
                    Button(lockScreen.isInstalled ? "Update" : "Add to Wallpapers") {
                        if let video = wallpaper.video { lockScreen.add(video) }
                    }
                    .buttonStyle(.settingsGlass)
                    .disabled(wallpaper.video == nil)
                }
            }
            if lockScreen.isInstalled, lockScreen.progress == nil {
                Button("Open Wallpaper Settings") { lockScreen.openWallpaperSettings() }
                    .buttonStyle(.link)
            }
            if let message = lockScreen.message {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(ThawInk.supporting)
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    private func chooseVideo() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Choose a Video")
        panel.allowedContentTypes = [.movie]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        wallpaper.videoPath = url.path
        if !wallpaper.isOnDesktop { wallpaper.isOnDesktop = true }
    }
}

/// Adding the video to macOS's aerial wallpapers, or taking it out, from
/// Settings: the encoding's progress and how it ended.
@MainActor
@Observable
final class LiveWallpaperLockScreen {
    private(set) var isInstalled = false
    /// 0 to 1 while the video is being re-encoded; nil otherwise.
    private(set) var progress: Double?
    private(set) var message: String?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let aerial: LiveWallpaperAerial

    init(aerial: LiveWallpaperAerial = .live) {
        self.aerial = aerial
    }

    func refresh() {
        let aerial = aerial
        Task { @MainActor [weak self] in
            let installed = await Task.detached { aerial.isInstalled }.value
            self?.isInstalled = installed
        }
    }

    func add(_ video: URL) {
        guard task == nil else { return }
        progress = 0
        message = nil
        let aerial = aerial
        let name = video.deletingPathExtension().lastPathComponent
        // install runs off the main actor by itself; awaiting it here, not in
        // a detached task, lets Cancel reach the encoder.
        task = Task { @MainActor [weak self] in
            let message: String
            do {
                try await aerial.install(video, name: name) { value in
                    Task { @MainActor in self?.report(value) }
                }
                message = String(localized: "Added. Choose it under Menubar in Wallpaper settings.")
            } catch is CancellationError {
                message = String(localized: "Cancelled. Nothing was changed.")
            } catch {
                message = String(localized: "Couldn't add the video: \(error.localizedDescription)")
            }
            self?.finish(message: message)
        }
    }

    func cancel() {
        task?.cancel()
    }

    func remove() {
        do {
            try aerial.remove()
            message = String(localized: "Removed from your wallpapers. If it was your wallpaper, choose another in Wallpaper settings.")
        } catch {
            message = String(localized: "Couldn't remove the video: \(error.localizedDescription)")
        }
        isInstalled = aerial.isInstalled
    }

    func openWallpaperSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Ignored once the work has ended: a last report can arrive after it.
    private func report(_ value: Double) {
        guard task != nil else { return }
        progress = value
    }

    private func finish(message: String) {
        task = nil
        progress = nil
        self.message = message
        isInstalled = aerial.isInstalled
    }
}
