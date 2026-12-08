import Foundation

extension HostConnection: ServiceHost {
    /// Sends one command (`POST`) once, like `sendCommand`, but hands back the status and body of a refusal so the
    /// widget can show the agent's reason. A command that may have reached the agent is never sent again.
    public func sendCommandAnswer(_ path: String, timeout: TimeInterval) async throws -> (status: Int, body: Data) {
        guard let endpoint = endpoints().first,
              var request = AgentRequest.command(host: endpoint.host, port: endpoint.port, path: path,
                                                 token: credentials.token, identity: identity)
        else { throw HostCommandError.noAddress }
        precondition(request.httpMethod == "POST", "a command is a POST, sent once")
        request.timeoutInterval = timeout
        do {
            let (response, body) = try await transport.send(request)
            return (response.statusCode, body)
        } catch {
            throw HostCommandError.noAnswer
        }
    }

    /// One authenticated GET: over the cable while it is up, then the host's addresses in order (like `deckRead`).
    public func serviceRead(_ path: String, timeout: TimeInterval) async throws -> (status: Int, body: Data) {
        let list = endpoints()
        guard !list.isEmpty else { throw DeckError.notSent }
        var lastError: Error = DeckError.unknownOutcome
        for endpoint in list {
            try Task.checkCancellation()
            guard var request = AgentRequest.get(host: endpoint.host, port: endpoint.port, path: path,
                                                 token: credentials.token, identity: identity) else { continue }
            precondition(request.httpMethod == "GET", "only reads are tried on another address")
            request.timeoutInterval = timeout
            do {
                let (response, body) = try await transport.send(request)
                return (response.statusCode, body)
            } catch {
                lastError = error
            }
        }
        throw lastError is CancellationError ? lastError : DeckError.unknownOutcome
    }
}
