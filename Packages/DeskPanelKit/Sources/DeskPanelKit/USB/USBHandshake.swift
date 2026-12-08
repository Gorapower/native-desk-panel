// Adapted from PhoneBox (https://github.com/ersinkoc/phonebox), ios/PhoneBox/PhoneBoxKit/Sources/PhoneBoxKit/USBHandshake.swift
// and the helpers of ios/PhoneBox/PhoneBox/USB/USBLink.swift (nonce, HMAC, constant-time compare).
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.
// Changes: the HMAC, nonce and comparison helpers live here so they are unit-tested; `match` picks which paired
// host a pipe belongs to when several are paired.

import CryptoKit
import Foundation
import Security

/// The line protocol that opens the iPhone's USB relay to a computer (agent side: `IosUsbBridge.cs`).
///
/// iOS cannot reverse a USB connection (usbmuxd only dials from the computer into the phone), so the app listens on
/// loopback and the desktop agent connects to it through usbmuxd. Each connection must prove it knows the pairing
/// token before the app lets it carry a request:
///
/// 1. app → computer: `PhoneBox-USB 1 <64 hex nonce>`
/// 2. computer → app: `AUTH <64 hex HMAC-SHA256(key: token, message: nonce)>`
/// 3. once the app assigns the pipe to a request: app → computer: `GO`
///
/// The token itself never crosses the cable; only the keyed hash of a fresh nonce does.
public enum USBHandshake {
    public static let version = 1
    public static let challengePrefix = "PhoneBox-USB \(version) "
    public static let authPrefix = "AUTH "
    public static let go = "GO"
    /// The longest control line accepted (the agent's own limit for the challenge).
    public static let maxLineLength = 256

    /// A fresh 32-byte nonce is 64 lower-case hex characters.
    public static func isValidNonce(_ value: String) -> Bool { isHex(value, length: 64) }

    /// The HMAC-SHA256 answer is also 32 bytes, hex encoded.
    public static func isValidMAC(_ value: String) -> Bool { isHex(value, length: 64) }

    public static func challenge(nonce: String) -> String { challengePrefix + nonce }

    public static func auth(mac: String) -> String { authPrefix + mac }

    /// Returns the nonce from a valid challenge line, or nil for anything else (including another version).
    public static func parseChallenge(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(challengePrefix) else { return nil }
        let nonce = String(trimmed.dropFirst(challengePrefix.count))
        return isValidNonce(nonce) ? nonce.lowercased() : nil
    }

    /// Returns the lower-case MAC from a valid `AUTH …` line, or nil for anything else.
    public static func parseAuth(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(authPrefix) else { return nil }
        let mac = String(trimmed.dropFirst(authPrefix.count))
        return isValidMAC(mac) ? mac.lowercased() : nil
    }

    /// `HMAC-SHA256(key: UTF-8 token, message: nonce)` as lower-case hex: what the agent answers.
    public static func authCode(token: String, nonce: String) -> String {
        let key = SymmetricKey(data: Data(token.utf8))
        return HMAC<SHA256>.authenticationCode(for: Data(nonce.utf8), using: key)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    /// A fresh nonce: 32 random bytes as 64 lower-case hex characters.
    public static func makeNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            var generator = SystemRandomNumberGenerator()
            for index in bytes.indices { bytes[index] = generator.next() }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// Which of the candidates' tokens produced `authLine` for `nonce`; nil when none did, when several share that
    /// token (e.g. one agent paired again after its certificate changed: the pipe cannot tell which), or when the line
    /// is not a valid `AUTH`. Each comparison takes the same time whatever the bytes, and every candidate is compared.
    public static func match<ID>(authLine: String, nonce: String, candidates: [(id: ID, token: String)]) -> ID? {
        guard let mac = parseAuth(authLine) else { return nil }
        var found: [ID] = []
        for candidate in candidates where !candidate.token.isEmpty {
            if constantTimeEqual(mac, authCode(token: candidate.token, nonce: nonce)) { found.append(candidate.id) }
        }
        return found.count == 1 ? found[0] : nil
    }

    static func constantTimeEqual(_ left: String, _ right: String) -> Bool {
        let a = Array(left.utf8)
        let b = Array(right.utf8)
        guard a.count == b.count else { return false }
        var difference: UInt8 = 0
        for index in a.indices { difference |= a[index] ^ b[index] }
        return difference == 0
    }

    private static func isHex(_ value: String, length: Int) -> Bool {
        guard value.unicodeScalars.count == length else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            switch scalar.value {
            case 48...57, 65...70, 97...102: return true
            default: return false
            }
        }
    }
}
