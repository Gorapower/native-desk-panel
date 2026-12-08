// Adapted from PhoneBox (https://github.com/ersinkoc/phonebox), ios/PhoneBox/PhoneBox/Pairing/PairingService.swift
// Copyright (c) 2026 Ersin KOÇ. Licensed under the MIT License; see THIRD-PARTY-NOTICES.md.
// Changes: injectable transport, answer validation split into a pure function, app-neutral error texts.

import Foundation

public enum PairingError: LocalizedError, Equatable, Sendable {
    case unreachable(computer: String, hosts: [String])
    case codeRejected(computer: String)
    case badAnswer(computer: String, status: Int)
    case wrongCertificate(computer: String)
    case malformedAnswer(computer: String)

    public var errorDescription: String? {
        switch self {
        case let .unreachable(computer, hosts):
            let addresses = hosts.joined(separator: ", ")
            return L("Could not reach \(computer) at \(addresses). Check that this device is on the same Wi-Fi, that the agent's Wi-Fi pairing is switched on, and that Local Network access is allowed for Native Desk Panel.")
        case let .codeRejected(computer):
            return L("\(computer) refused the one-time pairing code. A code works once and expires after five minutes; start pairing again on the computer.")
        case let .badAnswer(computer, status):
            return L("\(computer) answered with an unexpected status (\(status)).")
        case .wrongCertificate:
            return L("The computer's certificate does not match the fingerprint in the pairing link, so nothing was sent or saved. Start again from the computer's QR code.")
        case let .malformedAnswer(computer):
            return L("\(computer) sent an incomplete pairing answer, so nothing was saved.")
        }
    }
}

/// The agent's `POST /api/pair/claim` answer (agent 0.10.19: `enabled`, `pc`, `port`, `token`, `fingerprint`,
/// `hosts`, `macs`).
public struct ClaimAnswer: Decodable, Equatable, Sendable {
    public var token: String?
    public var fingerprint: String?
    public var port: Int?
    public var hosts: [String]?
    public var pc: String?
    /// The computer's MAC addresses for Wake-on-LAN (agent 0.9.25 and later).
    public var macs: [String]?

    public init(token: String?, fingerprint: String?, port: Int?, hosts: [String]?, pc: String? = nil, macs: [String]? = nil) {
        self.token = token
        self.fingerprint = fingerprint
        self.port = port
        self.hosts = hosts
        self.pc = pc
        self.macs = macs
    }

    /// Checks an answer against the link the user confirmed and turns it into the credentials to store.
    ///
    /// The token belongs to the certificate the user confirmed: a different fingerprint (or none) means the answer is
    /// not from that computer, so it is discarded. Only private and Tailscale addresses are kept.
    public func credentials(for link: PairLink, now: Date = Date()) throws -> HostCredentials {
        let answered = (fingerprint ?? "").lowercased()
        guard answered == link.fingerprint.lowercased() else {
            throw PairingError.wrongCertificate(computer: link.computerName)
        }
        guard let token, !token.isEmpty else { throw PairingError.malformedAnswer(computer: link.computerName) }
        let port = self.port ?? link.port
        guard (1...65535).contains(port) else { throw PairingError.malformedAnswer(computer: link.computerName) }
        let reported = (hosts ?? []).filter(PairLink.isLocalAddress)
        return HostCredentials(
            name: link.computerName,
            hosts: reported.isEmpty ? link.hosts : Array(reported.prefix(8)),
            port: port,
            token: token,
            fingerprint: answered,
            pairedAt: now,
            macs: WakePacket.macs(from: macs) ?? []
        )
    }
}

/// Trades a pairing link's one-time code for the agent's Wi-Fi token over TLS pinned to the link's fingerprint.
///
/// The pin is checked while the TLS connection is made, before the request body (the code) is sent. The answer's
/// fingerprint is checked again before credentials are returned.
public struct PairingClient: Sendable {
    private let makeTransport: TransportFactory
    private let identity: ClientIdentity

    public init(makeTransport: @escaping TransportFactory, identity: ClientIdentity) {
        self.makeTransport = makeTransport
        self.identity = identity
    }

    public func claim(_ link: PairLink) async throws -> HostCredentials {
        let transport = makeTransport(link.fingerprint, AgentRequest.claimTimeout)
        defer { transport.invalidate() }

        var failure = PairingError.unreachable(computer: link.computerName, hosts: link.hosts)
        for host in link.hosts {
            try Task.checkCancellation()
            guard let request = AgentRequest.claim(host: host, port: link.port, code: link.code, identity: identity) else { continue }
            let response: HTTPURLResponse
            let body: Data
            do {
                (response, body) = try await transport.send(request)
            } catch TransportError.certificateMismatch {
                failure = .wrongCertificate(computer: link.computerName)
                continue
            } catch {
                continue
            }

            // A used, expired or wrong code: the agent answers 403. Another address would refuse it too.
            if response.statusCode == 403 { throw PairingError.codeRejected(computer: link.computerName) }
            guard response.statusCode == 200 else {
                failure = .badAnswer(computer: link.computerName, status: response.statusCode)
                continue
            }
            guard let answer = try? JSONDecoder().decode(ClaimAnswer.self, from: body) else {
                throw PairingError.malformedAnswer(computer: link.computerName)
            }
            return try answer.credentials(for: link)
        }
        throw failure
    }
}
