//
//  MenubarUpdatesTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation
import Testing
@testable import Thaw

@Suite("Menubar updates")
struct MenubarUpdatesTests {
    private func version(_ text: String) throws -> MenubarVersion {
        try #require(MenubarVersion(text))
    }

    @Test("Versions read with or without a v, and junk doesn't read")
    func parsing() throws {
        #expect(try version("v0.2.0").description == "0.2.0")
        #expect(try version("1.10.3-beta.2").description == "1.10.3-beta.2")
        for junk in ["", "v", "1.x", "1..2", "-1.0", "1.0-", "1.2.3.4.5", "latest"] {
            #expect(MenubarVersion(junk) == nil, "\(junk)")
        }
    }

    @Test("Versions compare by number, and a pre-release comes before its release")
    func ordering() throws {
        #expect(try version("0.10.0") > version("0.9.9"))
        #expect(try version("1.0.0") > version("0.99.0"))
        #expect(try version("0.2") == version("0.2.0"))
        #expect(try version("0.2.0-beta.1") < version("0.2.0"))
        #expect(try version("0.2.0-beta.2") < version("0.2.0-beta.10"))
        #expect(try version("0.2.0-beta.1") > version("0.1.9"))
    }

    private let releaseJSON = """
    {
      "tag_name": "v0.2.0",
      "name": "Menubar 0.2.0",
      "body": "- Something new",
      "html_url": "https://github.com/someone/menubar/releases/tag/v0.2.0",
      "published_at": "2026-11-18T09:30:00Z",
      "draft": false,
      "assets": [
        {"name": "notes.txt", "url": "https://api.github.com/repos/someone/menubar/releases/assets/1", "size": 10, "digest": null},
        {"name": "Menubar-0.2.0.zip", "url": "https://api.github.com/repos/someone/menubar/releases/assets/2", "size": 2048,
         "digest": "sha256:abc", "browser_download_url": "https://github.com/someone/menubar/releases/download/v0.2.0/Menubar-0.2.0.zip"}
      ]
    }
    """

    @Test("A release reads from GitHub's JSON and finds its zip")
    func release() throws {
        let release = try MenubarRelease.decode(Data(releaseJSON.utf8))
        #expect(try release.version == version("0.2.0"))
        #expect(release.publishedAt != nil)
        #expect(release.appArchive?.name == "Menubar-0.2.0.zip")
        #expect(release.appArchive?.digest == "sha256:abc")
    }

    @Test("A release with several zips and none named for its version has no app archive")
    func ambiguousArchive() throws {
        let json = releaseJSON.replacingOccurrences(of: "notes.txt", with: "other.zip")
            .replacingOccurrences(of: "Menubar-0.2.0.zip", with: "Menubar.zip")
        #expect(try MenubarRelease.decode(Data(json.utf8)).appArchive == nil)
    }

    @Test("A check offers only a newer release")
    func checked() throws {
        let release = try MenubarRelease.decode(Data(releaseJSON.utf8))
        let newer = try MenubarUpdateState.checked(latest: release, current: version("0.1.0"), at: .now)
        #expect(newer.phase == .available)
        #expect(newer.release == release)
        for current in ["0.2.0", "0.3.0"] {
            let same = try MenubarUpdateState.checked(latest: release, current: version(current), at: .now)
            #expect(same.phase == .upToDate)
            #expect(same.release == nil)
        }
    }

    @Test("At launch, work under way is forgotten and an installed release isn't offered again")
    func resumed() throws {
        let release = try MenubarRelease.decode(Data(releaseJSON.utf8))
        let date = Date(timeIntervalSince1970: 1_000_000)
        let downloading = MenubarUpdateState(phase: .downloading, release: release, lastCheck: date, failure: nil)

        let notYet = try downloading.resumed(current: version("0.1.0"))
        #expect(notYet.phase == .available)
        #expect(notYet.release == release)

        let installed = try downloading.resumed(current: version("0.2.0"))
        #expect(installed.phase == .upToDate)
        #expect(installed.release == nil)

        let never = try MenubarUpdateState(phase: .checking).resumed(current: version("0.1.0"))
        #expect(never.phase == .idle)

        let failed = try MenubarUpdateState(phase: .failed, release: release, lastCheck: date, failure: "No network")
            .resumed(current: version("0.1.0"))
        #expect(failed.phase == .failed)
        #expect(failed.failure == "No network")
    }

    @Test("The state survives the file Settings reads it from")
    func stateRoundTrip() throws {
        let release = try MenubarRelease.decode(Data(releaseJSON.utf8))
        let state = MenubarUpdateState(phase: .available, release: release, lastCheck: Date(timeIntervalSince1970: 1_700_000_000), failure: nil)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        #expect(try decoder.decode(MenubarUpdateState.self, from: encoder.encode(state)) == state)
    }

    @Test("The repository setting must be owner/name")
    func repository() {
        #expect(MenubarUpdateChannel.repository(from: "someone/menubar") == "someone/menubar")
        for bad in [nil, "", "menubar", "someone/", "/menubar", "a/b/c", "some one/menubar"] {
            #expect(MenubarUpdateChannel.repository(from: bad) == nil, "\(bad ?? "nil")")
        }
    }

    @Test("A download must match GitHub's checksum, when it gives one")
    func digest() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "menubar-digest-\(UUID().uuidString)")
        try Data("hello".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let hello = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"

        #expect(MenubarUpdateInstaller.sha256(of: file) == hello)
        try MenubarUpdateInstaller.checkDigest(of: file, expected: "sha256:\(hello)")
        try MenubarUpdateInstaller.checkDigest(of: file, expected: nil)
        #expect(throws: MenubarUpdateInstaller.Failure.self) {
            try MenubarUpdateInstaller.checkDigest(of: file, expected: "sha256:0000")
        }
    }

    @Test("A copy macOS runs from a translocated folder isn't replaced")
    func translocated() throws {
        let path = URL(filePath: "/private/var/folders/xy/AppTranslocation/ABC/d/Menubar.app")
        #expect(throws: MenubarUpdateInstaller.Failure.self) {
            try MenubarUpdateInstaller.replace(path, with: URL(filePath: "/tmp/none.app"))
        }
    }
}
