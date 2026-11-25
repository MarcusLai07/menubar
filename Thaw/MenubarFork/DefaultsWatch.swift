//
//  DefaultsWatch.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation

/// Calls back on the main actor whenever one of some defaults keys changes,
/// including when the Settings process changes it. It watches each key by its
/// name, so a key needs no `@objc dynamic` property of its own to be watched.
nonisolated final class DefaultsWatch: NSObject, @unchecked Sendable {
    private let defaults: UserDefaults
    private let keys: [String]
    private let changed: @MainActor @Sendable () -> Void

    init(_ keys: [String], in defaults: UserDefaults = .standard, changed: @escaping @MainActor @Sendable () -> Void) {
        self.defaults = defaults
        self.keys = keys
        self.changed = changed
        super.init()
        for key in keys {
            defaults.addObserver(self, forKeyPath: key, options: [], context: nil)
        }
    }

    deinit {
        for key in keys {
            defaults.removeObserver(self, forKeyPath: key)
        }
    }

    // Block-based KVO takes only a key path to an @objc property; this watches keys by name.
    // swiftlint:disable:next block_based_kvo
    override func observeValue(
        forKeyPath _: String?, of _: Any?, change _: [NSKeyValueChangeKey: Any]?, context _: UnsafeMutableRawPointer?
    ) {
        let changed = changed
        Task { @MainActor in changed() }
    }
}
