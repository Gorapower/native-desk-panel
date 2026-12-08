// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/widgets/pc.js` (the `docker` widget) and
// `agent/PhoneBox.Agent/DockerMonitor.cs` (records and refusals).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

// Docker and Podman (`docker`): `GET /api/docker` and `POST /api/docker/{id}/{action}`, agent 0.6.3+.
// Shapes from the agent 0.10.19 records `DockerSnapshot` and `DockerContainer` (DockerMonitor.cs).

/// `GET /api/docker`: the computer's containers and whether any Docker widget may start and stop them.
public struct DockerAnswer: Decodable, Equatable, Sendable {
    public var snapshot: DockerSnapshot
    /// True when some Docker widget on an enabled page allows starting and stopping (the agent checks every POST).
    public var control: Bool

    public init(snapshot: DockerSnapshot, control: Bool) {
        self.snapshot = snapshot
        self.control = control
    }

    enum CodingKeys: String, CodingKey { case snapshot, control }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        snapshot = c.lenient(.snapshot) ?? DockerSnapshot()
        control = c.lenient(.control) ?? false
    }
}

public struct DockerSnapshot: Decodable, Equatable, Sendable {
    /// False until the agent found `docker` or `podman`.
    public var available: Bool
    /// Why the last read failed; the containers then are the last good list.
    public var error: String?
    public var containers: [DockerContainer]
    /// Unix ms of the last read; 0 while the agent has not read yet.
    public var updated: Int64

    public init(available: Bool = false, error: String? = nil, containers: [DockerContainer] = [], updated: Int64 = 0) {
        self.available = available
        self.error = error
        self.containers = containers
        self.updated = updated
    }

    enum CodingKeys: String, CodingKey { case available, error, containers, updated }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        available = c.lenient(.available) ?? false
        error = c.lenient(.error, String.self).flatMap { $0.isEmpty ? nil : $0 }
        containers = c.lenient(.containers) ?? []
        updated = c.lenientInt(.updated) ?? 0
    }
}

public struct DockerContainer: Decodable, Equatable, Sendable, Identifiable {
    /// The first 12 characters of the container id: what the action route takes.
    public var id: String
    public var name: String
    public var image: String
    /// Docker's state in lower case: `running`, `exited`, `paused`, `restarting`, `created`, `dead`…
    public var state: String
    /// Docker's own text ("Up 3 hours (healthy)").
    public var status: String
    /// `healthy`, `unhealthy`, `starting`, or nil.
    public var health: String?
    /// Percent; nil until the agent's stats read has the container.
    public var cpu: Double?
    /// The used memory as docker writes it ("92.3MiB"); empty or nil when unknown.
    public var mem: String?
    /// The compose project or Podman pod.
    public var project: String?

    public init(id: String, name: String, image: String = "", state: String, status: String = "", health: String? = nil,
                cpu: Double? = nil, mem: String? = nil, project: String? = nil) {
        self.id = id
        self.name = name
        self.image = image
        self.state = state
        self.status = status
        self.health = health
        self.cpu = cpu
        self.mem = mem
        self.project = project
    }

    enum CodingKeys: String, CodingKey { case id, name, image, state, status, health, cpu, mem, project }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientID(.id) ?? ""
        name = c.lenient(.name) ?? id
        image = c.lenient(.image) ?? ""
        state = (c.lenient(.state, String.self) ?? "").lowercased()
        status = c.lenient(.status) ?? ""
        health = c.lenient(.health, String.self).flatMap { $0.isEmpty ? nil : $0.lowercased() }
        cpu = c.lenient(.cpu, Double.self)
        mem = c.lenient(.mem)
        project = c.lenient(.project, String.self).flatMap { $0.isEmpty ? nil : $0 }
    }

    public var isRunning: Bool { state == "running" }

    /// The image without its `@sha256:` digest.
    public var shortImage: String {
        image.split(separator: "@", maxSplits: 1).first.map(String.init) ?? image
    }

    /// `project · image`, or the image alone.
    public var detail: String {
        [project, shortImage.isEmpty ? nil : shortImage].compactMap { $0 }.joined(separator: " · ")
    }

    /// The right-hand text: CPU and memory while running (docker's status until stats arrive), else the status
    /// without a trailing " ago".
    public var reading: String {
        if isRunning {
            guard let cpu else { return status }
            let text = String(format: "%.1f%%", cpu)
            if let mem, !mem.isEmpty { return text + " · " + mem }
            return text
        }
        return status.hasSuffix(" ago") ? String(status.dropLast(4)) : status
    }

    public enum Tone: Equatable, Sendable { case good, warning, bad, off }

    /// The dot beside the name: unhealthy red, running green (amber while its health check starts), restarting
    /// and paused amber, anything else grey.
    public var tone: Tone {
        if health == "unhealthy" { return .bad }
        if isRunning { return health == "starting" ? .warning : .good }
        if state == "restarting" || state == "paused" { return .warning }
        return .off
    }

    /// What a tap may do: running containers restart and stop, the others start.
    public var actions: [DockerAction] { isRunning ? [.restart, .stop] : [.start] }
}

public enum DockerAction: String, CaseIterable, Sendable {
    case start, stop, restart

    /// `POST /api/docker/{id}/{action}`, no body, sent once. Refusals are 400 `{error}` with the agent's text.
    public func path(container id: String) -> String {
        "/api/docker/\(DeckPath.encode(id))/\(rawValue)"
    }

    public var title: String {
        switch self {
        case .start: return L("Start")
        case .stop: return L("Stop")
        case .restart: return L("Restart")
        }
    }

    public var done: String {
        switch self {
        case .start: return L("started")
        case .stop: return L("stopped")
        case .restart: return L("restarted")
        }
    }
}

/// The Docker widget's options (`title`, `filter`, `stopped`, `control`) and what it shows.
public struct DockerOptions: Sendable {
    public var filter: String
    /// False hides containers that are not running.
    public var showStopped: Bool

    public init(_ options: JSONValue) {
        let o = DeckOptions(options)
        filter = (o.string("filter") ?? "").lowercased()
        showStopped = o.bool("stopped") ?? true
    }

    public static let path = "/api/docker"
    /// The web panel reads every 4 s while the page is shown.
    public static let interval: TimeInterval = 4

    /// Containers whose name or project contains the filter.
    public func matched(_ containers: [DockerContainer]) -> [DockerContainer] {
        guard !filter.isEmpty else { return containers }
        return containers.filter { $0.name.lowercased().contains(filter) || ($0.project?.lowercased().contains(filter) ?? false) }
    }

    /// The rows: matched, without stopped ones unless shown. The agent already orders running first, then by name.
    public func shown(_ containers: [DockerContainer]) -> [DockerContainer] {
        let matched = matched(containers)
        return showStopped ? matched : matched.filter(\.isRunning)
    }

    public enum Body: Equatable, Sendable {
        case loading
        case message(String)
        case rows([DockerContainer])
    }

    /// What the body shows for one answer, in the web panel's order.
    public func body(_ answer: DockerAnswer?) -> Body {
        guard let answer else { return .loading }
        let s = answer.snapshot
        if s.updated == 0, s.error == nil { return .loading }
        let rows = shown(s.containers)
        if !s.available || (s.error != nil && rows.isEmpty && matched(s.containers).isEmpty) {
            return .message(s.error ?? L("Docker is not running."))
        }
        if rows.isEmpty {
            let matched = matched(s.containers)
            if !matched.isEmpty { return .message(L("No running containers (\(matched.count) stopped).")) }
            if !filter.isEmpty { return .message(L("No containers match “\(filter)”.")) }
            return .message(L("No containers."))
        }
        return .rows(rows)
    }

    /// `running/matched` for the header, when the list is shown.
    public func count(_ answer: DockerAnswer?) -> String? {
        guard let s = answer?.snapshot, s.available else { return nil }
        let matched = matched(s.containers)
        if s.error != nil, matched.isEmpty { return nil }
        let running = shown(s.containers).filter(\.isRunning).count
        return "\(running)/\(matched.count)"
    }

    public static var controlOff: String { L("Turn on “Allow start / stop” in the widget’s settings on the computer.") }
}
