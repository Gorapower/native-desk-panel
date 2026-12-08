import Foundation

/// Why a system action did not happen, in words for the widget.
public enum SystemActionError: Error, Equatable, Sendable {
    /// The agent refused (status) with this explanation.
    case refused(status: Int, message: String)
    /// No answer: it may or may not have happened, and it is not sent again.
    case noAnswer
    case noAddress

    public var message: String {
        switch self {
        case let .refused(_, message): return message
        case .noAnswer: return L("The computer did not answer. It is not sent again; check the computer.")
        case .noAddress: return L("No address is stored for this computer.")
        }
    }

    init(_ error: Error, refusals: [Int: String], fallback: String) {
        switch error as? HostCommandError {
        case let .refused(status)?: self = .refused(status: status, message: refusals[status] ?? "\(fallback) (\(status))")
        case .noAddress?: self = .noAddress
        default: self = .noAnswer
        }
    }
}

extension HostConnection {
    /// Reads and decodes one agent path (a GET, which may go to another address of this host).
    public func read<T: Decodable>(_ type: T.Type, _ path: String) async throws -> T {
        let body = try await read(path)
        do {
            return try JSONDecoder().decode(type, from: body)
        } catch {
            throw HostCommandError.badAnswer
        }
    }

    /// Reads a path whose GET makes the agent act (a Command widget's `?force=true` runs the command): sent once, on
    /// the route a command would take, and never to a second address, since a lost answer may have run it already.
    public func readOnce<T: Decodable>(_ type: T.Type, _ path: String) async throws -> T {
        guard let endpoint = endpoints().first,
              let request = AgentRequest.get(host: endpoint.host, port: endpoint.port, path: path,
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
        do {
            return try JSONDecoder().decode(type, from: body)
        } catch {
            throw HostCommandError.badAnswer
        }
    }

    /// Ends one process (and its children) on this host: `POST /api/procs/kill?pid=`. Sent once, never retried.
    public func endProcess(pid: Int) async throws -> KillResult {
        try await kill(ProcessKillPolicy.pidPath(pid))
    }

    /// Ends every instance of an app on this host: `POST /api/procs/kill?name=`. Sent once, never retried.
    public func endProcesses(named name: String) async throws -> KillResult {
        try await kill(ProcessKillPolicy.namePath(name))
    }

    private func kill(_ path: String) async throws -> KillResult {
        do {
            let body = try await sendCommand(path)
            return (try? JSONDecoder().decode(KillResult.self, from: body)) ?? KillResult(killed: 1)
        } catch {
            throw SystemActionError(error, refusals: [
                403: L("Ending processes is turned off on the computer"),
                409: L("Nothing was ended: the process is gone or could not be ended"),
            ], fallback: L("The computer did not end it"))
        }
    }

    /// Opens (or brings forward) an app on this host: `POST /api/apps/open?id=`. Sent once.
    public func openApp(id: String) async throws {
        do {
            _ = try await sendCommand(CatalogApp.openPath(id))
        } catch {
            throw SystemActionError(error, refusals: [400: L("The computer could not open it"),
                                                      403: L("Opening apps is turned off on the computer")],
                                    fallback: L("The computer did not open it"))
        }
    }

    /// Presses a key or turns the dial of the App console on this host. Sent once.
    public func sendConsole(_ path: String) async throws {
        do {
            _ = try await sendCommand(path)
        } catch {
            throw SystemActionError(error, refusals: [
                403: L("Sending keys is off in this widget's settings"),
                404: L("Nothing is set for this key"),
                409: L("The app in front changed"),
                429: L("Still sending the previous keys"),
            ], fallback: L("The computer did not send the keys"))
        }
    }
}
