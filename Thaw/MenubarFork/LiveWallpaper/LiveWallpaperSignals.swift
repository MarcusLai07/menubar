//
//  LiveWallpaperSignals.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import IOKit.ps

/// What the Mac reports that can pause the desktop video: sleeping displays,
/// the lock screen, another person's login, Low Power Mode and the battery.
/// None of it needs a permission.
@MainActor
final class LiveWallpaperSignals {
    private(set) var screensAsleep = false
    private(set) var sessionActive = true
    private var observers: [(NotificationCenter, any NSObjectProtocol)] = []
    private var powerSource: CFRunLoopSource?
    private var changed: (() -> Void)?

    /// Locked, or showing a screen saver that asks for the password.
    var isLocked: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return (session?["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue ?? false
    }

    var lowPowerMode: Bool {
        ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    var onBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
        else {
            return false
        }
        return source as String == kIOPMBatteryPowerKey
    }

    /// Calls changed on the main actor whenever one of the signals may have changed.
    func start(changed: @escaping () -> Void) {
        stop()
        self.changed = changed
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.screensDidSleepNotification) { $0.screensAsleep = true }
        observe(workspace, NSWorkspace.screensDidWakeNotification) { $0.screensAsleep = false }
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.sessionActive = false }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.sessionActive = true }
        let distributed = DistributedNotificationCenter.default()
        observe(distributed, Notification.Name("com.apple.screenIsLocked")) { _ in }
        observe(distributed, Notification.Name("com.apple.screenIsUnlocked")) { _ in }
        observe(NotificationCenter.default, Notification.Name.NSProcessInfoPowerStateDidChange) { _ in }
        startPowerSource()
    }

    func stop() {
        for (center, observer) in observers {
            center.removeObserver(observer)
        }
        observers = []
        if let powerSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .defaultMode)
        }
        powerSource = nil
        changed = nil
        screensAsleep = false
        sessionActive = true
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, update: @escaping @MainActor (LiveWallpaperSignals) -> Void) {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                update(self)
                self.changed?()
            }
        }
        observers.append((center, observer))
    }

    /// Plugging the power in or out. The callback runs on the main run loop,
    /// where the source is added.
    private func startPowerSource() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let signals = Unmanaged<LiveWallpaperSignals>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { signals.changed?() }
        }, context)?.takeRetainedValue() else {
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        powerSource = source
    }
}
