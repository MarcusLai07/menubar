//
//  MenubarGitHub.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation

/// Reads releases from Menubar's GitHub repository and downloads them.
///
/// The repository is private, so requests carry the token of the GitHub CLI
/// (gh) the person already signed in with. Menubar never stores the token.
/// Without gh, requests go out without one, which works for a public repository.
nonisolated struct MenubarGitHub: Sendable {
    enum Failure: LocalizedError {
        case notFound(repository: String, signedIn: Bool)
        case signInExpired
        case rateLimited
        case unexpected(status: Int)
        case noArchive(version: String)

        var errorDescription: String? {
            switch self {
            case let .notFound(repository, signedIn):
                if signedIn {
                    String(localized: "No release found in \(repository). Releases are published with Extras/release.sh.")
                } else {
                    String(localized: "Can't see \(repository). It's private: Menubar needs the GitHub CLI (gh) in ~/.local/bin or Homebrew's folder, signed in with “gh auth login”.")
                }
            case .signInExpired:
                String(localized: "The GitHub CLI's sign-in was refused. Sign in again with “gh auth login”.")
            case .rateLimited:
                String(localized: "GitHub is limiting requests right now. Try again in a while.")
            case let .unexpected(status):
                String(localized: "GitHub answered with an error (HTTP \(status)).")
            case let .noArchive(version):
                String(localized: "Release \(version) has no Menubar zip attached.")
            }
        }
    }

    let repository: String
    let token: String?

    /// The client for repository, with the token gh holds for its owner, or
    /// gh's active account, or none.
    static func signedIn(to repository: String) async -> MenubarGitHub {
        let owner = repository.split(separator: "/").first.map(String.init)
        return await MenubarGitHub(repository: repository, token: GitHubCLI.token(account: owner))
    }

    func latestRelease() async throws -> MenubarRelease {
        // swiftlint:disable:next force_unwrapping
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        authorize(&request)
        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response)
        return try MenubarRelease.decode(data)
    }

    /// Downloads asset into folder and returns the file.
    func download(_ asset: MenubarRelease.Asset, into folder: URL) async throws -> URL {
        var request = URLRequest(url: asset.url)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 120
        authorize(&request)
        let (temporary, response) = try await URLSession.shared.download(for: request, delegate: RedirectWithoutToken())
        try check(response)
        let file = folder.appending(path: asset.name)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: temporary, to: file)
        return file
    }

    private func authorize(_ request: inout URLRequest) {
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Menubar-Updater", forHTTPHeaderField: "User-Agent")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
    }

    private func check(_ response: URLResponse) throws {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200 ..< 300:
            return
        case 404:
            throw Failure.notFound(repository: repository, signedIn: token != nil)
        case 401:
            throw Failure.signInExpired
        case 403, 429:
            throw Failure.rateLimited
        default:
            throw Failure.unexpected(status: status)
        }
    }
}

/// A release file's download is redirected to GitHub's file storage, which
/// refuses requests that still carry the API token.
/// (The completion-handler form: Swift 6.4 crashes compiling the async one here.)
private final nonisolated class RedirectWithoutToken: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _: URLSession,
        task _: URLSessionTask,
        willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        var request = request
        if request.url?.host() != "api.github.com" {
            request.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        completionHandler(request)
    }
}

/// The GitHub CLI, for the token it keeps in the keychain.
nonisolated enum GitHubCLI {
    /// Where gh gets installed: by hand into ~/.local/bin, by Homebrew, or by
    /// Nix. Apps don't get the shell's PATH, so these are looked at in turn.
    static var candidates: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "\(home)/.local/bin/gh",
            "/opt/homebrew/bin/gh",
            "/usr/local/bin/gh",
            "\(home)/bin/gh",
            "\(home)/.nix-profile/bin/gh",
            "/run/current-system/sw/bin/gh",
        ]
    }

    static var executable: URL? {
        candidates.first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(filePath: $0) }
    }

    /// The token for account, or for gh's active account when gh doesn't
    /// know that one. Nil without gh or a sign-in.
    static func token(account: String?) async -> String? {
        guard let executable else { return nil }
        if let account, let token = await run(executable, ["auth", "token", "--hostname", "github.com", "--user", account]) {
            return token
        }
        return await run(executable, ["auth", "token", "--hostname", "github.com"])
    }

    private static func run(_ executable: URL, _ arguments: [String]) async -> String? {
        await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            var environment = ProcessInfo.processInfo.environment
            environment["GH_NO_UPDATE_NOTIFIER"] = "1"
            environment["GH_PROMPT_DISABLED"] = "1"
            process.environment = environment
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                return nil
            }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let token = (String(bytes: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return process.terminationStatus == 0 && !token.isEmpty ? token : nil
        }.value
    }
}
