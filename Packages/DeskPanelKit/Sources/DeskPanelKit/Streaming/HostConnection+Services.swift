import Foundation

extension HostConnection: ServiceHost {
    /// Sends one command (`POST`) once, like `sendCommand`, but hands back the status and body of a refusal so the
    /// widget can show the agent's reason. A command that may have reached the agent is never sent again.
    public func sendCommandAnswer(_ path: String) async throws -> (status: Int, body: Data) {
        guard let endpoint = endpoints().first,
              let request = AgentRequest.command(host: endpoint.host, port: endpoint.port, path: path,
                                                 token: credentials.token, identity: identity)
        else { throw HostCommandError.noAddress }
        precondition(request.httpMethod == "POST", "a command is a POST, sent once")
        do {
            let (response, body) = try await transport.send(request)
            return (response.statusCode, body)
        } catch {
            throw HostCommandError.noAnswer
        }
    }
}
