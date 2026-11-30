//
//  MenubarLiveWallpaper.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import Observation

/// A video of the person's own as the wallpaper. On the desktop the main app
/// plays it in windows of its own (LiveWallpaperScreens); for the lock screen
/// and the screen saver, Settings adds it to macOS's aerial wallpapers
/// (LiveWallpaperAerial). Its settings live in the app's defaults, where the
/// Settings process changes them; this hears those changes.
@MainActor
@Observable
final class MenubarLiveWallpaper {
    static let desktopKey = "menubarLiveWallpaper"
    static let videoKey = "menubarLiveWallpaperVideo"
    static let pausesOnBatteryKey = "menubarLiveWallpaperPausesOnBattery"

    @ObservationIgnored private var screens: LiveWallpaperScreens?
    @ObservationIgnored private let signals = LiveWallpaperSignals()
    @ObservationIgnored private var watch: DefaultsWatch?
    @ObservationIgnored private var screenObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var isRunning = false

    /// Whether the video plays on the desktop.
    var isOnDesktop: Bool {
        get {
            access(keyPath: \.isOnDesktop)
            return UserDefaults.standard.bool(forKey: Self.desktopKey)
        }
        set { set(newValue, Self.desktopKey, \.isOnDesktop) }
    }

    /// The chosen video's path; nil before one is chosen.
    var videoPath: String? {
        get {
            access(keyPath: \.videoPath)
            return UserDefaults.standard.string(forKey: Self.videoKey)
        }
        set { set(newValue, Self.videoKey, \.videoPath) }
    }

    var video: URL? {
        videoPath.map { URL(filePath: $0) }
    }

    var pausesOnBattery: Bool {
        get {
            access(keyPath: \.pausesOnBattery)
            return UserDefaults.standard.object(forKey: Self.pausesOnBatteryKey) as? Bool ?? true
        }
        set { set(newValue, Self.pausesOnBatteryKey, \.pausesOnBattery) }
    }

    /// Saves value under key; nil removes it.
    private func set(_ value: Any?, _ key: String, _ keyPath: KeyPath<MenubarLiveWallpaper, some Any>) {
        withMutation(keyPath: keyPath) {
            UserDefaults.standard.set(value, forKey: key)
        }
        apply()
    }

    // MARK: Running

    /// Called in the main app only, so the Settings process never plays the video.
    func start() {
        isRunning = true
        watch = DefaultsWatch([Self.desktopKey, Self.videoKey, Self.pausesOnBatteryKey]) { [weak self] in self?.apply() }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screens?.screensChanged() }
        }
        apply()
    }

    /// Puts the video up while it's on and its file is there, and takes it
    /// down otherwise.
    private func apply() {
        guard isRunning else { return }
        if isOnDesktop, let video, FileManager.default.fileExists(atPath: video.path) {
            if screens == nil {
                screens = LiveWallpaperScreens { [weak self] in self?.updatePlayback() }
                signals.start { [weak self] in self?.updatePlayback() }
            }
            screens?.show(video)
        } else if let screens {
            screens.close()
            self.screens = nil
            signals.stop()
        }
        updatePlayback()
    }

    private func updatePlayback() {
        guard let screens else { return }
        let conditions = LiveWallpaperRule.Conditions(
            isOn: isOnDesktop,
            hasVideo: screens.video != nil,
            isSeen: screens.isSeen,
            screensAsleep: signals.screensAsleep,
            isLocked: signals.isLocked,
            sessionActive: signals.sessionActive,
            lowPowerMode: signals.lowPowerMode,
            onBattery: signals.onBattery,
            pausesOnBattery: pausesOnBattery
        )
        screens.setPlaying(LiveWallpaperRule.plays(conditions))
    }
}
