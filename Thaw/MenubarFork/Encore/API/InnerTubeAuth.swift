//
//  InnerTubeAuth.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import CryptoKit
import Foundation

/// The `Authorization` value YouTube's web player sends with signed-in API
/// calls: `SAPISIDHASH <time>_<sha1(time + " " + SAPISID + " " + origin)>`.
enum InnerTubeAuth {
    static let origin = "https://music.youtube.com"

    /// Cookie names that hold the SAPISID value, preferred first.
    static let sapisidCookieNames = ["SAPISID", "__Secure-3PAPISID"]

    /// Cookies that mean someone is signed in.
    static func sapisid(in cookies: [HTTPCookie]) -> String? {
        let live = cookies.filter { cookie in
            cookie.domain.hasSuffix("youtube.com") && (cookie.expiresDate.map { $0 > Date() } ?? true)
        }
        for name in sapisidCookieNames {
            if let value = live.first(where: { $0.name == name })?.value, !value.isEmpty { return value }
        }
        return nil
    }

    static func sapisidHash(sapisid: String, origin: String = origin, timestamp: Int = Int(Date().timeIntervalSince1970)) -> String {
        let digest = Insecure.SHA1.hash(data: Data("\(timestamp) \(sapisid) \(origin)".utf8))
        return "\(timestamp)_" + digest.map { String(format: "%02x", $0) }.joined()
    }

    /// The `Cookie` header for music.youtube.com from WebKit's cookie store.
    static func cookieHeader(_ cookies: [HTTPCookie]) -> String {
        cookies
            .filter { cookie in
                let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
                return "music.youtube.com".hasSuffix(domain) || domain.hasSuffix("youtube.com")
            }
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
    }
}
