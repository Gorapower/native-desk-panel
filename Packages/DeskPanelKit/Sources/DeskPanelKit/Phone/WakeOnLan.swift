// Behavior reproduced from PhoneBox `android/app/src/main/java/net/oxog/phonebox/deskpanel/WakePacket.kt` (the
// packet, MAC parsing, the own-network rule and the three-round burst) and `AgentLink.kt` (wake, canWake).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// The Wake-on-LAN magic packet: six 0xFF bytes, then the target's MAC 16 times (102 bytes, UDP port 9).
public enum WakePacket {
    public static let port: UInt16 = 9
    public static let size = 102

    /// `AA:BB:CC:DD:EE:FF`, `AA-BB-CC-DD-EE-FF` or `AABBCCDDEEFF`; nil for anything else, all-zero or broadcast.
    public static func parseMAC(_ text: String) -> [UInt8]? {
        let hex = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: "-", with: "")
        guard hex.count == 12, hex.allSatisfy(\.isHexDigit), hex.allSatisfy(\.isASCII) else { return nil }
        var mac: [UInt8] = []
        var index = hex.startIndex
        for _ in 0..<6 {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            mac.append(byte)
            index = next
        }
        if mac.allSatisfy({ $0 == 0 }) || mac.allSatisfy({ $0 == 0xFF }) { return nil }
        return mac
    }

    public static func format(_ mac: [UInt8]) -> String {
        mac.map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    /// The MACs an agent reported (`macs` of the claim or of `GET /api/wake/macs`), as `AA:BB:CC:DD:EE:FF`: invalid
    /// entries dropped, duplicates removed, at most 4. Nil when there is nothing usable (no list from an older agent,
    /// an empty one, or only invalid entries): that is no new information, so the caller keeps the list it has.
    public static func macs(from list: [String]?) -> [String]? {
        guard let list else { return nil }
        var seen = Set<String>()
        let usable = list.compactMap(parseMAC).map(format).filter { seen.insert($0).inserted }.prefix(4)
        return usable.isEmpty ? nil : Array(usable)
    }

    /// The `macs` array of a JSON answer.
    public static func macs(from answer: JSONValue?) -> [String]? {
        guard let array = answer?["macs"]?.arrayValue else { return nil }
        return macs(from: array.compactMap(\.stringValue))
    }

    public static func build(_ mac: [UInt8]) -> [UInt8] {
        precondition(mac.count == 6)
        return [UInt8](repeating: 0xFF, count: 6) + (0..<16).flatMap { _ in mac }
    }
}

/// Where one copy of the packet goes.
public struct WakeDestination: Equatable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        /// 255.255.255.255 on the link.
        case limitedBroadcast
        /// The link's subnet broadcast (192.168.1.255 on a /24).
        case subnetBroadcast
        /// The computer's own address on that subnet. A sleeping computer only gets it while the phone (or its NIC's
        /// ARP offload) still knows its hardware address; it is the one send iOS allows without the multicast
        /// entitlement (INV-3).
        case unicast
    }

    /// The phone's own link the packet leaves on (the socket is bound to it).
    public var link: LANLink
    public var address: String
    public var kind: Kind

    public init(link: LANLink, address: String, kind: Kind) {
        self.link = link
        self.address = address
        self.kind = kind
    }

    public var isBroadcast: Bool { kind != .unicast }
}

/// Which of the phone's networks a wake may use, and where to.
public enum WakePlan {
    /// The phone's links on a network the computer is on: their subnet holds one of the computer's `verified`
    /// addresses (paired or found by its certificate; never a typed one, and a name or a Tailscale address is not on
    /// the local network). The packet carries the computer's MAC, so it must not go out on a café's or a hotel's
    /// network.
    public static func linksOnOwnNetwork(verified: [String], links: [LANLink]) -> [LANLink] {
        let addresses = verified.compactMap(AddressRules.octets)
        return links.filter { link in addresses.contains { contains(link, $0) } }
    }

    /// The destinations for one wake: per link, 255.255.255.255, the subnet's broadcast, then each of the computer's
    /// verified addresses on that subnet.
    public static func destinations(verified: [String], links: [LANLink]) -> [WakeDestination] {
        var list: [WakeDestination] = []
        for link in linksOnOwnNetwork(verified: verified, links: links) {
            list.append(WakeDestination(link: link, address: "255.255.255.255", kind: .limitedBroadcast))
            if let broadcast = subnetBroadcast(link) {
                list.append(WakeDestination(link: link, address: broadcast, kind: .subnetBroadcast))
            }
            for address in verified where AddressRules.octets(address).map({ contains(link, $0) }) == true
                && address != link.address {
                let destination = WakeDestination(link: link, address: address, kind: .unicast)
                if !list.contains(destination) { list.append(destination) }
            }
        }
        return list
    }

    /// The broadcast address of `link`'s subnet; nil for a /31 or /32, which have none.
    public static func subnetBroadcast(_ link: LANLink) -> String? {
        guard let p = AddressRules.octets(link.address), (0...30).contains(link.prefixLength) else { return nil }
        let value = p.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        let mask: UInt32 = link.prefixLength == 0 ? 0 : ~UInt32(0) << UInt32(32 - link.prefixLength)
        let broadcast = value | ~mask
        return [24, 16, 8, 0].map { String((broadcast >> UInt32($0)) & 0xFF) }.joined(separator: ".")
    }

    static func contains(_ link: LANLink, _ other: [Int]) -> Bool {
        guard let mine = AddressRules.octets(link.address) else { return false }
        var bits = min(max(link.prefixLength, 0), 32)
        for i in 0..<4 {
            let mask = bits >= 8 ? 0xFF : bits <= 0 ? 0 : (0xFF << (8 - bits)) & 0xFF
            if mine[i] & mask != other[i] & mask { return false }
            bits -= 8
        }
        return true
    }
}

/// Why one send failed: the socket call and its `errno`.
public struct WakeSendError: Error, Equatable, Sendable {
    public var call: String
    public var code: Int32

    public init(call: String, code: Int32) {
        self.call = call
        self.code = code
    }

    /// `EHOSTUNREACH` (65) on a broadcast: iOS refuses broadcasts from an app without Apple's multicast entitlement.
    public var isNoRoute: Bool { code == 65 }
}

/// What one wake burst did.
public struct WakeOutcome: Equatable, Sendable {
    /// Sends that went out, by kind.
    public var sent: [WakeDestination.Kind: Int] = [:]
    /// Sends that failed, by kind (each kind of failure once).
    public var failures: [WakeDestination.Kind: [WakeSendError]] = [:]

    public init() {}

    public var total: Int { sent.values.reduce(0, +) }
    public var broadcasts: Int { (sent[.limitedBroadcast] ?? 0) + (sent[.subnetBroadcast] ?? 0) }

    /// Every broadcast was refused with "no route to host": the multicast entitlement is missing (INV-3).
    public var broadcastBlocked: Bool {
        let refused = (failures[.limitedBroadcast] ?? []) + (failures[.subnetBroadcast] ?? [])
        return broadcasts == 0 && !refused.isEmpty && refused.allSatisfy(\.isNoRoute)
    }

    mutating func record(_ kind: WakeDestination.Kind, error: WakeSendError?) {
        if let error {
            var list = failures[kind] ?? []
            if !list.contains(error) { list.append(error) }
            failures[kind] = list
        } else {
            sent[kind, default: 0] += 1
        }
    }
}

public enum WakeBurst {
    /// Sends the packet for every MAC to every destination, 3 rounds with `pause` between them. Each send is tried on
    /// its own: one failing destination never skips the rest, and a cancelled pause (the app is closing) ends the
    /// burst quietly.
    public static func run(macs: [[UInt8]], destinations: [WakeDestination],
                           send: (WakeDestination, [UInt8]) -> WakeSendError?,
                           pause: () async throws -> Void) async -> WakeOutcome {
        var outcome = WakeOutcome()
        for round in 0..<3 {
            if round > 0 {
                do { try await pause() } catch { return outcome }
            }
            for destination in destinations {
                for mac in macs {
                    outcome.record(destination.kind, error: send(destination, WakePacket.build(mac)))
                }
            }
        }
        return outcome
    }
}

/// A host's wake button: one tap sends one burst; it can send again after 10 s and reports "didn't wake" after
/// 3 minutes. The agent answering again resets it.
public struct WakeAttempt: Equatable, Sendable {
    public static let cooldown: TimeInterval = 10
    public static let window: TimeInterval = 180

    public private(set) var startedAt: Date?
    public private(set) var outcome: WakeOutcome?

    public init() {}

    public func canSend(at now: Date) -> Bool {
        guard let startedAt else { return true }
        return now.timeIntervalSince(startedAt) >= Self.cooldown
    }

    public func isWaking(at now: Date) -> Bool {
        guard let startedAt else { return false }
        return now.timeIntervalSince(startedAt) < Self.window
    }

    /// The 3 minutes passed and the computer still does not answer.
    public func failed(at now: Date) -> Bool {
        startedAt != nil && !isWaking(at: now)
    }

    public mutating func started(at now: Date) {
        startedAt = now
        outcome = nil
    }

    public mutating func finished(_ outcome: WakeOutcome) {
        self.outcome = outcome
    }

    public mutating func reset() {
        startedAt = nil
        outcome = nil
    }
}
