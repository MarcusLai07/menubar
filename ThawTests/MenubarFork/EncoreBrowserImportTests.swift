//
//  EncoreBrowserImportTests.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import Foundation
import SQLite3
import Testing
@testable import Thaw

@Suite("Encore finds the browser profiles signed in to YouTube")
struct EncoreBrowserImportTests {
    /// A browser's user data folder with a profile per entry, each holding a
    /// cookie database with the given cookie names for youtube.com.
    private func makeBrowserFolder(_ profiles: [String: [String]], names: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("encore-profiles-\(UUID().uuidString)")
        for (folder, cookies) in profiles {
            let network = root.appendingPathComponent("\(folder)/Network")
            try FileManager.default.createDirectory(at: network, withIntermediateDirectories: true)
            var db: OpaquePointer?
            #expect(sqlite3_open(network.appendingPathComponent("Cookies").path, &db) == SQLITE_OK)
            defer { sqlite3_close(db) }
            #expect(sqlite3_exec(db, "CREATE TABLE cookies (name TEXT, host_key TEXT);", nil, nil, nil) == SQLITE_OK)
            for name in cookies {
                #expect(sqlite3_exec(db, "INSERT INTO cookies VALUES ('\(name)', '.youtube.com');", nil, nil, nil) == SQLITE_OK)
            }
        }
        let infoCache = names.mapValues { ["name": $0] }
        let localState = try JSONSerialization.data(withJSONObject: ["profile": ["info_cache": infoCache]])
        try localState.write(to: root.appendingPathComponent("Local State"))
        return root
    }

    @Test("Only profiles with a YouTube sign-in are offered, named and in the browser's order")
    func signedInProfiles() async throws {
        let root = try makeBrowserFolder(
            ["Default": ["SAPISID", "PREF"], "Profile 2": ["PREF"], "Profile 10": ["__Secure-3PAPISID"], "Profile 3": ["SAPISID"]],
            names: ["Default": "Personal", "Profile 10": "Work"]
        )
        defer { try? FileManager.default.removeItem(at: root) }

        // The scan copies cookie databases, so it's run here off the main actor, as Encore runs it.
        let profiles = await Task.detached { BrowserImport.signedInProfiles(in: root) }.value

        #expect(profiles.map(\.id) == ["Default", "Profile 3", "Profile 10"])
        #expect(profiles.map(\.name) == ["Personal", "Profile 3", "Work"])
    }

    @Test("A browser without a user data folder has no profiles")
    func missingFolder() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("encore-missing-\(UUID().uuidString)")
        #expect(BrowserImport.signedInProfiles(in: missing).isEmpty)
    }
}
