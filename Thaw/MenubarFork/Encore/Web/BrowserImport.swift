//
//  BrowserImport.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import AppKit
import Foundation
import os
import SQLite3
import WebKit

/// Signs Encore in by copying the YouTube / Google cookies out of the person's
/// default web browser into Encore's own cookie store, when that browser is a
/// Chromium one (Chrome, Edge, Brave, Arc, Dia and the like).
///
/// Everything stays on this Mac: Encore reads the browser's cookie database and
/// the AES key macOS keeps in the login Keychain (the person approves that one
/// prompt), decrypts only the google.com and youtube.com cookies, and installs
/// them. The end result is the same as signing in by hand, without the typing.
///
/// This needs to read another app's files and Keychain item, which the App
/// Sandbox forbids, so Encore runs unsandboxed (see Encore.entitlements).
enum BrowserImport {
    nonisolated private static let logger = Logger(subsystem: "com.marcuslai.Menubar", category: "import")

    /// Only these domains' cookies are read, so Encore never copies the
    /// person's cookies for unrelated sites.
    nonisolated private static let wantedDomains = ["google.com", "youtube.com", "googleapis.com"]

    enum ImportError: LocalizedError {
        case noProfiles
        case keychainDenied
        case keychainMissing
        case databaseUnreadable
        case decryptionFailed
        case noAuthCookies

        var errorDescription: String? {
            switch self {
            case .noProfiles: "No Dia profile with a YouTube sign-in was found."
            case .keychainDenied: "Keychain access was declined, so Encore couldn't read Dia's cookie key."
            case .keychainMissing: "Dia's cookie key isn't in your Keychain."
            case .databaseUnreadable: "Encore couldn't read Dia's cookies."
            case .decryptionFailed: "Encore couldn't decrypt Dia's cookies. Dia may have changed how it stores them."
            case .noAuthCookies: "That Dia profile isn't signed in to YouTube."
            }
        }
    }

    /// A Chromium browser Encore knows how to import from.
    struct Browser: Equatable {
        let name: String
        /// App bundle identifiers that are this browser.
        let bundleIDs: [String]
        /// Where its profiles live, under ~/Library/Application Support.
        let supportSubpath: String
        /// The login-Keychain item holding its cookie key.
        let keychainService: String

        var userDataDirectory: URL {
            FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/\(supportSubpath)")
        }

        /// The Chromium browsers Encore can read, with their macOS layout.
        static let known: [Browser] = [
            Browser(name: "Chrome", bundleIDs: ["com.google.Chrome"], supportSubpath: "Google/Chrome", keychainService: "Chrome Safe Storage"),
            Browser(name: "Chrome Beta", bundleIDs: ["com.google.Chrome.beta"], supportSubpath: "Google/Chrome Beta", keychainService: "Chrome Safe Storage"),
            Browser(name: "Chrome Canary", bundleIDs: ["com.google.Chrome.canary"], supportSubpath: "Google/Chrome Canary", keychainService: "Chrome Safe Storage"),
            Browser(name: "Microsoft Edge", bundleIDs: ["com.microsoft.edgemac"], supportSubpath: "Microsoft Edge", keychainService: "Microsoft Edge Safe Storage"),
            Browser(name: "Brave", bundleIDs: ["com.brave.Browser"], supportSubpath: "BraveSoftware/Brave-Browser", keychainService: "Brave Safe Storage"),
            Browser(name: "Vivaldi", bundleIDs: ["com.vivaldi.Vivaldi"], supportSubpath: "Vivaldi", keychainService: "Vivaldi Safe Storage"),
            Browser(name: "Opera", bundleIDs: ["com.operasoftware.Opera"], supportSubpath: "com.operasoftware.Opera", keychainService: "Opera Safe Storage"),
            Browser(name: "Chromium", bundleIDs: ["org.chromium.Chromium"], supportSubpath: "Chromium", keychainService: "Chromium Safe Storage"),
            Browser(name: "Arc", bundleIDs: ["company.thebrowser.Browser"], supportSubpath: "Arc/User Data", keychainService: "Arc Safe Storage"),
            Browser(name: "Dia", bundleIDs: ["company.thebrowser.dia"], supportSubpath: "Dia/User Data", keychainService: "Dia Safe Storage"),
        ]

        /// The system default browser, when it's one Encore can read from.
        static var `default`: Browser? {
            guard let appURL = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://youtube.com")!),
                  let bundleID = Bundle(url: appURL)?.bundleIdentifier
            else { return nil }
            return known.first { $0.bundleIDs.contains(bundleID) }
        }
    }

    /// One signed-in profile inside a browser.
    struct Profile: Identifiable, Hashable {
        let id: String // the folder, e.g. "Profile 2"
        let name: String // the person's label, e.g. "Personal"
        let cookiesPath: URL
    }

    /// The browser profile Encore was last signed in from. Kept so the sign-in
    /// can be copied again when it goes stale: the browser keeps renewing its
    /// own Google cookies, and YouTube stops taking the older copies.
    struct Source: Equatable {
        let browser: String // Browser.name
        let profile: String // Profile.id

        private static let key = "encoreImportSource"

        static var saved: Source? {
            get {
                guard let parts = UserDefaults.standard.string(forKey: key)?.split(separator: "|", maxSplits: 1),
                      parts.count == 2 else { return nil }
                return Source(browser: String(parts[0]), profile: String(parts[1]))
            }
            set {
                if let newValue {
                    UserDefaults.standard.set("\(newValue.browser)|\(newValue.profile)", forKey: key)
                } else {
                    UserDefaults.standard.removeObject(forKey: key)
                }
            }
        }

        /// The browser and profile, while the browser is still installed and
        /// the profile is still signed in to YouTube.
        func resolve() -> (browser: Browser, profile: Profile)? {
            guard let match = Browser.known.first(where: { $0.name == browser }),
                  let found = BrowserImport.signedInProfiles(match).first(where: { $0.id == profile })
            else { return nil }
            return (match, found)
        }
    }

    // MARK: - Finding profiles

    /// Profiles in `browser` that hold a YouTube/Google sign-in, labelled from
    /// Local State. Reads cookie names only — no decryption, no Keychain, no prompt.
    static func signedInProfiles(_ browser: Browser) -> [Profile] {
        let fileManager = FileManager.default
        guard let folders = try? fileManager.contentsOfDirectory(at: browser.userDataDirectory,
                                                                 includingPropertiesForKeys: nil) else { return [] }
        let names = profileNames(browser)
        var profiles: [Profile] = []
        for folder in folders {
            guard let cookies = cookiesFile(in: folder) else { continue }
            guard hasAuthCookies(cookies) else { continue }
            let id = folder.lastPathComponent
            profiles.append(Profile(id: id, name: names[id] ?? id, cookiesPath: cookies))
        }
        // Keep the browser's own order (Default, Profile 1, 2, 3…).
        return profiles.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    /// The cookie database inside a profile folder. Newer Chromium keeps it
    /// under `Network/`, older builds directly in the profile.
    private static func cookiesFile(in profile: URL) -> URL? {
        let fileManager = FileManager.default
        for candidate in [profile.appendingPathComponent("Network/Cookies"), profile.appendingPathComponent("Cookies")]
            where fileManager.fileExists(atPath: candidate.path)
        {
            return candidate
        }
        return nil
    }

    /// The display name for each profile folder, from the browser's Local State.
    private static func profileNames(_ browser: Browser) -> [String: String] {
        let localState = browser.userDataDirectory.appendingPathComponent("Local State")
        guard let data = try? Data(contentsOf: localState),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cache = (json["profile"] as? [String: Any])?["info_cache"] as? [String: Any]
        else { return [:] }
        return cache.compactMapValues { ($0 as? [String: Any])?["name"] as? String }
    }

    private static func hasAuthCookies(_ cookies: URL) -> Bool {
        withTemporaryCopy(of: cookies) { copy in
            guard let db = openReadOnly(copy) else { return false }
            defer { sqlite3_close(db) }
            var statement: OpaquePointer?
            let sql = "SELECT count(*) FROM cookies WHERE name IN ('SAPISID','__Secure-3PAPISID') AND host_key LIKE '%youtube.com';"
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return false }
            defer { sqlite3_finalize(statement) }
            return sqlite3_step(statement) == SQLITE_ROW && sqlite3_column_int(statement, 0) > 0
        } ?? false
    }

    // MARK: - Importing

    /// Reads, decrypts and installs the profile's cookies. Returns how many
    /// were installed. Runs off the main thread; the Keychain prompt appears
    /// the first time for a given build.
    @discardableResult
    static func importCookies(from profile: Profile, browser: Browser,
                              into store: WKHTTPCookieStore) async throws -> Int
    {
        let password = try safeStoragePassword(service: browser.keychainService)
        let key = ChromiumCrypto.key(fromSafeStoragePassword: password)
        guard key.count == 16 else { throw ImportError.decryptionFailed }

        let cookies = try await Task.detached(priority: .userInitiated) {
            try readCookies(profile.cookiesPath, key: key)
        }.value
        guard !cookies.isEmpty else { throw ImportError.noAuthCookies }

        for cookie in cookies {
            await store.setCookie(cookie)
        }
        logger.notice("Imported \(cookies.count) cookies from \(browser.name, privacy: .public)/\(profile.id, privacy: .public)")
        return cookies.count
    }

    // MARK: - Keychain

    /// The browser's random cookie password from the login Keychain. macOS asks
    /// the person to allow Encore the first time; Encore only ever holds the
    /// derived key in memory, never the password on disk.
    private static func safeStoragePassword(service: String) throws -> Data {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &result) {
        case errSecSuccess:
            guard let data = result as? Data, !data.isEmpty else { throw ImportError.keychainMissing }
            return data
        case errSecItemNotFound:
            throw ImportError.keychainMissing
        case errSecUserCanceled, errSecAuthFailed:
            throw ImportError.keychainDenied
        default:
            throw ImportError.keychainDenied
        }
    }

    // MARK: - Cookie database

    nonisolated private static func readCookies(_ path: URL, key: Data) throws -> [HTTPCookie] {
        try withTemporaryCopy(of: path) { copy -> [HTTPCookie] in
            guard let db = openReadOnly(copy) else { throw ImportError.databaseUnreadable }
            defer { sqlite3_close(db) }

            let metaVersion = scalarInt(db, "SELECT value FROM meta WHERE key='version';") ?? 0
            let domainClause = wantedDomains.map { "host_key LIKE '%\($0)'" }.joined(separator: " OR ")
            let sql = """
            SELECT host_key, name, encrypted_value, value, path, expires_utc, is_secure
            FROM cookies WHERE \(domainClause);
            """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
                throw ImportError.databaseUnreadable
            }
            defer { sqlite3_finalize(statement) }

            var cookies: [HTTPCookie] = []
            var decryptFailures = 0, rows = 0
            while sqlite3_step(statement) == SQLITE_ROW {
                rows += 1
                guard let host = text(statement, 0), let name = text(statement, 1) else { continue }
                let value: String
                if let blob = blob(statement, 2), !blob.isEmpty {
                    guard let decrypted = ChromiumCrypto.decrypt(blob, key: key, metaVersion: metaVersion) else {
                        decryptFailures += 1
                        continue
                    }
                    value = decrypted
                } else {
                    value = text(statement, 3) ?? ""
                }
                guard !value.isEmpty, let cookie = makeCookie(
                    host: host, name: name, value: value,
                    path: text(statement, 4) ?? "/",
                    expiresUTC: sqlite3_column_int64(statement, 5),
                    secure: sqlite3_column_int(statement, 6) != 0
                ) else { continue }
                cookies.append(cookie)
            }
            // Every row failing to decrypt means the key was wrong, not just a stray cookie.
            if rows > 0, decryptFailures == rows { throw ImportError.decryptionFailed }
            return cookies
        }
    }

    /// Chromium times are microseconds since 1601-01-01; 0 means a session cookie.
    nonisolated private static func makeCookie(host: String, name: String, value: String,
                                               path: String, expiresUTC: Int64, secure: Bool) -> HTTPCookie?
    {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .domain: host,
            .path: path.isEmpty ? "/" : path,
            .name: name,
            .value: value,
        ]
        if secure { properties[.secure] = "TRUE" }
        if expiresUTC > 0 {
            let seconds = Double(expiresUTC) / 1_000_000 - 11_644_473_600
            properties[.expires] = Date(timeIntervalSince1970: seconds)
        }
        return HTTPCookie(properties: properties)
    }

    // MARK: - SQLite helpers

    /// Opens a copy so an open browser's write lock (WAL) can't block the read.
    nonisolated private static func withTemporaryCopy<T>(of path: URL, _ body: (URL) throws -> T) rethrows -> T {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory.appendingPathComponent("encore-import-\(UUID().uuidString)")
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: directory) }
        let copy = directory.appendingPathComponent("Cookies")
        for suffix in ["", "-wal", "-shm"] {
            let source = URL(fileURLWithPath: path.path + suffix)
            guard fileManager.fileExists(atPath: source.path) else { continue }
            try? fileManager.copyItem(at: source, to: URL(fileURLWithPath: copy.path + suffix))
        }
        return try body(copy)
    }

    nonisolated private static func openReadOnly(_ path: URL) -> OpaquePointer? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(path.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(db)
            return nil
        }
        return db
    }

    nonisolated private static func scalarInt(_ db: OpaquePointer, _ sql: String) -> Int? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int64(statement, 0)) : nil
    }

    nonisolated private static func text(_ statement: OpaquePointer?, _ column: Int32) -> String? {
        guard let c = sqlite3_column_text(statement, column) else { return nil }
        return String(cString: c)
    }

    nonisolated private static func blob(_ statement: OpaquePointer?, _ column: Int32) -> Data? {
        guard let bytes = sqlite3_column_blob(statement, column) else { return nil }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, column)))
    }
}
