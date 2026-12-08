// Adapted from PhoneBox (https://github.com/ersinkoc/phonebox), android/app/src/main/java/net/oxog/phonebox/deskpanel/AgentLink.kt
// (parseManualHosts, isHostName, isPrivateIpv4, searchCandidates, networkKey, SearchBackOff)
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.
// Changes: ported to Swift value types; the back-off takes Dates instead of milliseconds. The rules and numbers are
// unchanged.

import Foundation

/// The rules for addresses beyond the pairing (feature PT-6): addresses typed on this device and the search of the
/// device's own network for a computer's certificate. Pure, so they are unit-tested on their own.
public enum AddressRules {
    /// At most this many typed addresses per computer.
    public static let maxManualHosts = 8
    /// How many addresses the search tries at a time.
    public static let searchProbes = 8

    /// The addresses typed in the connection settings: IPv4 addresses or host names separated by commas, semicolons,
    /// spaces or new lines, duplicates dropped. Empty text clears the list. Nil when an entry is not an address or
    /// there are more than `maxManualHosts`. Any address is safe to try: the computer must still show the pinned
    /// certificate before the token is sent.
    public static func parseManualHosts(_ text: String) -> [String]? {
        let separators = CharacterSet(charactersIn: ",; \n\t")
        var list: [String] = []
        for part in text.components(separatedBy: separators) {
            let item = part.trimmingCharacters(in: .whitespaces)
            if item.isEmpty || list.contains(item) { continue }
            list.append(item)
        }
        guard list.count <= maxManualHosts, list.allSatisfy(isHostName) else { return nil }
        return list
    }

    /// A DNS name or dotted IPv4 address (no scheme, port, path or IPv6).
    public static func isHostName(_ host: String) -> Bool {
        guard (1...253).contains(host.count), host.allSatisfy({ $0.isASCII && !$0.isWhitespace }) else { return false }
        let label = "[A-Za-z0-9]([A-Za-z0-9-]{0,62})"
        let pattern = "^\(label)(\\.\(label))*\\.?$"
        return host.range(of: pattern, options: .regularExpression) != nil
    }

    /// The four numbers of a dotted IPv4 address, or nil.
    static func octets(_ host: String) -> [Int]? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var result: [Int] = []
        for part in parts {
            guard (1...3).contains(part.count), part.allSatisfy(\.isASCII), let value = Int(part), (0...255).contains(value)
            else { return nil }
            result.append(value)
        }
        return result
    }

    /// True for an IPv4 address in a private range (10/8, 172.16/12, 192.168/16). The search looks nowhere else: not
    /// on a public network, not on Tailscale's 100.64/10.
    public static func isPrivateIPv4(_ host: String) -> Bool {
        guard let p = octets(host) else { return false }
        return p[0] == 10 || (p[0] == 172 && (16...31).contains(p[1])) || (p[0] == 192 && p[1] == 168)
    }

    /// Where to look for the computer from this device's address `own` on a subnet of `prefixLength` bits: every
    /// other address of that subnet, and never more than the /24 around `own` (a /16 is not searched whole). None when
    /// `own` is not a private address or the subnet has no other host. The last numbers of the paired addresses
    /// (`paired`) come first, since routers often give a computer the same one on every network.
    public static func searchCandidates(own: String, prefixLength: Int, paired: [String]) -> [String] {
        guard isPrivateIPv4(own), let p = octets(own) else { return [] }
        let bits = max(prefixLength, 24)
        guard bits <= 30 else { return [] }
        let size = 1 << (32 - bits)
        let first = p[3] - p[3] % size
        let likely = Set(paired.compactMap { $0.split(separator: ".").last.flatMap { Int($0) } })
        // not the subnet's own address, nor its broadcast address, nor this device
        let hosts = ((first + 1)..<(first + size - 1)).filter { $0 != p[3] }
        let ordered = hosts.filter { likely.contains($0) } + hosts.filter { !likely.contains($0) }
        return ordered.map { "\(p[0]).\(p[1]).\(p[2]).\($0)" }
    }

    /// This device's networks as the search sees them: an automatic search starts its back-off over when they change.
    public static func networkKey(_ links: [LANLink]) -> String {
        links.map { "\($0.address)/\($0.prefixLength)" }.sorted().joined(separator: ",")
    }
}

/// One of this device's own IPv4 networks (Wi-Fi or Ethernet), as the search sees it.
public struct LANLink: Equatable, Hashable, Sendable {
    public var interface: String
    public var address: String
    public var prefixLength: Int

    public init(interface: String, address: String, prefixLength: Int) {
        self.interface = interface
        self.address = address
        self.prefixLength = prefixLength
    }
}

/// When the automatic search may run again: 45 s after the previous search, and after repeated misses twice as long
/// for each further one (90 s, 3 min, 6 min), then every 10 minutes. It starts over when this device's network changes
/// (another Wi-Fi, another address) and once the computer is found.
public struct SearchBackOff: Equatable, Sendable {
    public static let firstWait: TimeInterval = 45
    public static let longestWait: TimeInterval = 600

    /// When the previous search started; none yet.
    public private(set) var last: Date?
    public private(set) var misses = 0
    /// This device's networks the misses were counted on.
    public private(set) var network: String?

    public init() {}

    public mutating func mayStart(network: String, at now: Date) -> Bool {
        if network != self.network {
            self.network = network
            misses = 0
        }
        guard let last else { return true }
        return now.timeIntervalSince(last) >= Self.wait(afterMisses: misses)
    }

    public mutating func started(at now: Date) { last = now }

    public mutating func finished(network: String, found: Bool) {
        if found || network != self.network {
            self.network = network
            misses = 0
        }
        if !found { misses += 1 }
    }

    /// The wait after `misses` searches in a row that found nothing on this network: 45 s for none or one.
    public static func wait(afterMisses misses: Int) -> TimeInterval {
        min(firstWait * pow(2, Double(min(max(misses - 1, 0), 4))), longestWait)
    }
}
