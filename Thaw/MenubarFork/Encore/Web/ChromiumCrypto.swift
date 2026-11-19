//
//  ChromiumCrypto.swift
//  Project: Menubar
//
//  Copyright © 2026 Marcus Lai
//  Licensed under the GNU GPLv3

import CommonCrypto
import Foundation

/// Decrypts Chromium cookie values on macOS.
///
/// Chromium stores each cookie value AES-128-CBC encrypted. The key comes from
/// a per-browser random password in the login Keychain ("<Browser> Safe
/// Storage"), stretched with PBKDF2. Reading that password from another app
/// makes macOS ask the person to allow it — Encore never sees the password.
nonisolated enum ChromiumCrypto {
    /// Fixed inputs Chromium uses on macOS (Chromium `os_crypt_mac.mm`).
    private static let salt = Data("saltysalt".utf8)
    private static let iterations = 1003
    private static let keyLength = 16
    private static let iv = Data(repeating: 0x20, count: 16) // 16 spaces

    /// Derives the AES key from the Keychain safe-storage password.
    static func key(fromSafeStoragePassword password: Data) -> Data {
        var derived = Data(count: keyLength)
        let status = derived.withUnsafeMutableBytes { out in
            salt.withUnsafeBytes { saltBytes in
                password.withUnsafeBytes { passwordBytes in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBytes.baseAddress, password.count,
                        saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), UInt32(iterations),
                        out.bindMemory(to: UInt8.self).baseAddress, keyLength
                    )
                }
            }
        }
        return status == kCCSuccess ? derived : Data()
    }

    /// Decrypts one `encrypted_value` blob to its plaintext cookie value.
    ///
    /// - `metaVersion` is the cookie DB's `meta.version`. From version 24 on,
    ///   Chromium prepends a 32-byte SHA-256 of the cookie's host to the
    ///   plaintext, which is stripped here.
    static func decrypt(_ blob: Data, key: Data, metaVersion: Int) -> String? {
        guard blob.count > 3 else { return nil }
        let scheme = String(bytes: blob.prefix(3), encoding: .utf8)
        guard scheme == "v10" || scheme == "v11" else {
            // No "v1x" prefix: the value was stored in the clear.
            return String(data: blob, encoding: .utf8)
        }
        let ciphertext = blob.dropFirst(3)
        guard !ciphertext.isEmpty, key.count == keyLength else { return nil }

        var plaintext = Data(count: ciphertext.count + kCCBlockSizeAES128)
        var moved = 0
        let status = plaintext.withUnsafeMutableBytes { out in
            ciphertext.withUnsafeBytes { input in
                key.withUnsafeBytes { keyBytes in
                    iv.withUnsafeBytes { ivBytes in
                        CCCrypt(
                            CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                            keyBytes.baseAddress, keyLength, ivBytes.baseAddress,
                            input.baseAddress, ciphertext.count,
                            out.baseAddress, out.count, &moved
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        plaintext = plaintext.prefix(moved)
        if metaVersion >= 24 {
            guard plaintext.count >= 32 else { return nil }
            plaintext = plaintext.dropFirst(32)
        }
        return String(data: plaintext, encoding: .utf8)
    }
}
