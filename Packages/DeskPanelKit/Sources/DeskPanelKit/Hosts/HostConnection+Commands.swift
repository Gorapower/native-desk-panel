import Foundation

/// A command the agent did not carry out, or whose outcome is unknown.
public enum HostCommandError: Error, Equatable, Sendable {
    /// No address stored, or the request could not be built.
    case noAddress
    /// The agent answered with this HTTP status.
    case refused(status: Int)
    /// No answer: the command may or may not have reached the agent, so it is not sent again.
    case noAnswer
    /// The answer could not be read.
    case badAnswer
}

extension HostConnection {
    /// Sends one command (`POST`) to this host, once, over the first route a read would take (the USB cable while it
    /// is up, else the address that answered last). A command that may have reached the agent is never sent again,
    /// so a lost answer is reported as `.noAnswer` rather than retried.
    public func sendCommand(_ path: String) async throws -> Data {
        guard let endpoint = endpoints().first,
              let request = AgentRequest.command(host: endpoint.host, port: endpoint.port, path: path,
                                                 token: credentials.token, identity: identity)
        else { throw HostCommandError.noAddress }
        let response: HTTPURLResponse
        let body: Data
        do {
            (response, body) = try await transport.send(request)
        } catch {
            throw HostCommandError.noAnswer
        }
        guard response.statusCode == 200 else { throw HostCommandError.refused(status: response.statusCode) }
        return body
    }

    /// Pauses every rule on the computer for `minutes` (0 resumes them): `POST /api/rules/pause?minutes=`. Returns
    /// when the pause ends (agent clock), or nil when rules run again.
    public func pauseRules(minutes: Int) async throws -> Date? {
        let body = try await sendCommand("/api/rules/pause?minutes=\(max(0, minutes))")
        guard let answer = try? AgentStateDecoder.decode(JSONValue.self, from: body) else { throw HostCommandError.badAnswer }
        return answer["pausedUntil"]?.int64Value.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) }
    }
}
