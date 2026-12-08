import Foundation

extension HostConnection: DeckHost {
    /// One authenticated GET for the deck (state, levels, icons, logos): over the cable while it is up, then the
    /// host's addresses in order. Only reads are tried on another address.
    public func deckRead(_ path: String) async throws -> (status: Int, body: Data) {
        let list = endpoints()
        guard !list.isEmpty else { throw DeckError.notSent }
        var lastError: Error = DeckError.unknownOutcome
        for endpoint in list {
            try Task.checkCancellation()
            guard let request = AgentRequest.get(host: endpoint.host, port: endpoint.port, path: path,
                                                 token: credentials.token, identity: identity) else { continue }
            precondition(request.httpMethod == "GET", "only reads are tried on another address")
            do {
                let (response, body) = try await transport.send(request)
                return (response.statusCode, body)
            } catch {
                lastError = error
            }
        }
        throw lastError is CancellationError ? lastError : DeckError.unknownOutcome
    }

    /// Opens `GET /api/controls/listen?widget=<page/widget>`: the computer's sound as NDJSON packets, for one Listen to
    /// PC audio widget this phone shows. Cancel the consuming task to stop.
    public func deckListen(widget: WidgetKey) async throws -> (status: Int, body: AsyncThrowingStream<Data, Error>) {
        guard widget.hostID == id else { throw DeckError.notSent }
        let path = "/api/controls/listen?widget=" + DeckPath.encode(widget.agentReference)
        var lastError: Error = DeckError.unknownOutcome
        for endpoint in endpoints() {
            guard var request = AgentRequest.get(host: endpoint.host, port: endpoint.port, path: path,
                                                 token: credentials.token, identity: identity) else { continue }
            // Silence is not sent, so a quiet computer leaves the stream idle for a while.
            request.timeoutInterval = 30
            do {
                let (response, body) = try await transport.openStream(request)
                return (response.statusCode, body)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }
}
