//
//  MenubarUpdateInstaller.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import CryptoKit
import Foundation
import Security

/// Unpacks a downloaded release, checks it, and puts it in this copy's place.
nonisolated enum MenubarUpdateInstaller {
    enum Failure: LocalizedError {
        case digestMismatch
        case unpackFailed
        case noApp
        case notMenubar(String?)
        case wrongVersion(found: String?, expected: String)
        case signature(OSStatus)
        case notMovable(String)
        case translocated

        var errorDescription: String? {
            switch self {
            case .digestMismatch:
                String(localized: "The download doesn't match the release's checksum, so it wasn't installed.")
            case .unpackFailed:
                String(localized: "The download couldn't be unzipped.")
            case .noApp:
                String(localized: "The release's zip has no Menubar app in it.")
            case let .notMenubar(identifier):
                String(localized: "The release holds a different app (\(identifier ?? "no bundle identifier")), so it wasn't installed.")
            case let .wrongVersion(found, expected):
                String(localized: "The release says \(expected), but the app in it is \(found ?? "unversioned"), so it wasn't installed.")
            case let .signature(status):
                String(localized: "The new app isn't signed by the same developer as this one (\(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")), so it wasn't installed.")
            case let .notMovable(reason):
                String(localized: "Menubar couldn't replace itself: \(reason)")
            case .translocated:
                String(localized: "Menubar is running from a temporary location macOS made for it. Move it to the Applications folder and open it from there.")
            }
        }
    }

    // MARK: Checks

    /// Checks file against GitHub's "sha256:…" digest, when there is one.
    static func checkDigest(of file: URL, expected: String?) throws {
        guard let expected, expected.hasPrefix("sha256:") else { return }
        guard sha256(of: file) == expected.dropFirst("sha256:".count).lowercased() else {
            throw Failure.digestMismatch
        }
    }

    static func sha256(of file: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Unzips archive into folder and returns the app in it.
    static func unpack(_ archive: URL, into folder: URL) throws -> URL {
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", archive.path, folder.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.unpackFailed }
        let contents = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        guard let app = contents.first(where: { $0.pathExtension == "app" }) else { throw Failure.noApp }
        return app
    }

    /// Checks app is this app at version, signed so that it meets requirement,
    /// the running copy's designated requirement: same identifier, same developer.
    static func verify(_ app: URL, bundleIdentifier: String, version: MenubarVersion, requirement: SecRequirement) throws {
        let info = Bundle(url: app)?.infoDictionary
        let identifier = info?["CFBundleIdentifier"] as? String
        guard identifier == bundleIdentifier else { throw Failure.notMenubar(identifier) }
        let found = info?[MenubarUpdateChannel.versionKey] as? String
        guard found.flatMap(MenubarVersion.init) == version else {
            throw Failure.wrongVersion(found: found, expected: version.description)
        }
        var code: SecStaticCode?
        var status = SecStaticCodeCreateWithPath(app as CFURL, [], &code)
        guard status == errSecSuccess, let code else { throw Failure.signature(status) }
        let flags = SecCSFlags(rawValue: SecCSFlags.RawValue(kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode))
        status = SecStaticCodeCheckValidity(code, flags, requirement)
        guard status == errSecSuccess else { throw Failure.signature(status) }
    }

    /// The running app's designated requirement, which a new copy must meet.
    static func runningRequirement() throws -> SecRequirement {
        var code: SecCode?
        var status = SecCodeCopySelf([], &code)
        guard status == errSecSuccess, let code else { throw Failure.signature(status) }
        var staticCode: SecStaticCode?
        status = SecCodeCopyStaticCode(code, [], &staticCode)
        guard status == errSecSuccess, let staticCode else { throw Failure.signature(status) }
        var requirement: SecRequirement?
        status = SecCodeCopyDesignatedRequirement(staticCode, [], &requirement)
        guard status == errSecSuccess, let requirement else { throw Failure.signature(status) }
        return requirement
    }

    // MARK: Swapping

    /// Moves current to the Trash and new into its place, putting current
    /// back if that fails. Returns where current went.
    @discardableResult
    static func replace(_ current: URL, with new: URL) throws -> URL? {
        if current.path.contains("/AppTranslocation/") {
            throw Failure.translocated
        }
        let manager = FileManager.default
        guard manager.isWritableFile(atPath: current.deletingLastPathComponent().path) else {
            throw Failure.notMovable(String(localized: "\(current.deletingLastPathComponent().path) can't be written to."))
        }
        var trashed: NSURL?
        do {
            try manager.trashItem(at: current, resultingItemURL: &trashed)
        } catch {
            throw Failure.notMovable(error.localizedDescription)
        }
        do {
            try manager.moveItem(at: new, to: current)
        } catch {
            if let trashed = trashed as URL? {
                try? manager.moveItem(at: trashed, to: current)
            }
            throw Failure.notMovable(error.localizedDescription)
        }
        return trashed as URL?
    }
}
