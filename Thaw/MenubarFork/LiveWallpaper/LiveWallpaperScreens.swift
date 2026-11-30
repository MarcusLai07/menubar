//
//  LiveWallpaperScreens.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import AVFoundation

/// The live wallpaper's video on every display, at the desktop's own window
/// level: over the real wallpaper, under the Aurora, the desktop widgets, the
/// icons and every app.
///
/// One player decodes the video once and every display's layer shows it.
/// It's muted and never keeps the displays awake.
@MainActor
final class LiveWallpaperScreens {
    private let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var windows: [LiveWallpaperWindow] = []
    private(set) var video: URL?
    private let seenChanged: @MainActor () -> Void

    init(seenChanged: @escaping @MainActor () -> Void) {
        self.seenChanged = seenChanged
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.allowsExternalPlayback = false
    }

    /// Whether some part of the video shows on some display.
    var isSeen: Bool {
        windows.contains(where: \.isSeen)
    }

    /// Shows video on every display, looping, starting it over if it's a new one.
    func show(_ video: URL) {
        if video != self.video {
            looper?.disableLooping()
            player.removeAllItems()
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: video))
            self.video = video
        }
        if windows.isEmpty {
            openWindows()
        }
    }

    /// Displays came, went or moved: a window for each one as they are now.
    func screensChanged() {
        guard !windows.isEmpty else { return }
        windows.forEach { $0.close() }
        openWindows()
    }

    func setPlaying(_ playing: Bool) {
        if playing {
            player.play()
        } else {
            player.pause()
        }
    }

    func close() {
        windows.forEach { $0.close() }
        windows = []
        player.pause()
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()
        video = nil
    }

    private func openWindows() {
        windows = NSScreen.screens.map { screen in
            LiveWallpaperWindow(frame: screen.frame, player: player) { [weak self] in self?.seenChanged() }
        }
    }
}

/// The video on one display. It takes no clicks, joins every Space and
/// stays out of ⌘-Tab and Mission Control's window list.
@MainActor
final class LiveWallpaperWindow {
    static let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))

    private let window: NSWindow
    private var occlusionObserver: (any NSObjectProtocol)?
    private(set) var isSeen = false

    init(frame: CGRect, player: AVPlayer, seenChanged: @escaping @MainActor () -> Void) {
        window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = Self.level
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        window.ignoresMouseEvents = true
        window.isOpaque = true
        window.backgroundColor = .black
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        let view = NSView(frame: CGRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.addSublayer(layer)
        window.contentView = view
        window.setFrame(frame, display: false)
        window.orderFrontRegardless()
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let seen = self.window.occlusionState.contains(.visible)
                guard seen != self.isSeen else { return }
                self.isSeen = seen
                seenChanged()
            }
        }
        isSeen = window.occlusionState.contains(.visible)
    }

    func close() {
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
        }
        occlusionObserver = nil
        window.orderOut(nil)
        window.contentView = nil
        window.close()
    }
}
