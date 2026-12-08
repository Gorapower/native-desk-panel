// Process rules adapted from PhoneBox android/app/src/main/assets/www/widgets/basic.js (`W.processes`),
// widgets/pc.js (`W.topprocs`), widgets/helpers.js (`canKillAnywhere`) and main.js (`loadProcs`, `renderSheet`,
// `postKill`); routes and records from agent/PhoneBox.Agent/Program.cs and ProcessMonitor.cs.
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// `GET /api/procs?top=N`: the heaviest apps, grouped by executable.
public struct ProcessList: Decodable, Equatable, Sendable {
    /// Processes on the computer.
    public var total: Int
    /// Distinct apps on the computer (the list may hold fewer).
    public var groupCount: Int?
    public var groups: [ProcessGroup]

    public init(total: Int, groupCount: Int? = nil, groups: [ProcessGroup]) {
        self.total = total
        self.groupCount = groupCount
        self.groups = groups
    }

    enum CodingKeys: String, CodingKey { case total, groupCount, groups }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        total = (try? c.decodeIfPresent(Int.self, forKey: .total)) ?? 0
        groupCount = try? c.decodeIfPresent(Int.self, forKey: .groupCount)
        groups = (try c.decodeIfPresent([Lossy<ProcessGroup>].self, forKey: .groups) ?? []).compactMap(\.value)
    }

    public static let path = "/api/procs?top=200"

    public enum Sort: String, Sendable, Codable, CaseIterable { case cpu, mem }

    /// The `count` heaviest groups: by CPU (then memory), or by memory.
    public func top(_ count: Int, by sort: Sort) -> [ProcessGroup] {
        let sorted = groups.sorted { a, b in
            switch sort {
            case .cpu: return a.cpu != b.cpu ? a.cpu > b.cpu : a.memMb > b.memMb
            case .mem: return a.memMb > b.memMb
            }
        }
        return Array(sorted.prefix(max(0, count)))
    }
}

public struct ProcessGroup: Decodable, Equatable, Sendable, Identifiable {
    /// The executable's name: the key for detail, icon and ending.
    public var name: String
    public var title: String
    public var count: Int
    /// Percent of the whole machine.
    public var cpu: Double
    public var memMb: Double
    /// The agent refuses to end it (itself, system processes).
    public var locked: Bool
    public var hasIcon: Bool

    public var id: String { name }

    public init(name: String, title: String? = nil, count: Int = 1, cpu: Double = 0, memMb: Double = 0,
                locked: Bool = false, hasIcon: Bool = false) {
        self.name = name
        self.title = title ?? name
        self.count = count
        self.cpu = cpu
        self.memMb = memMb
        self.locked = locked
        self.hasIcon = hasIcon
    }

    enum CodingKeys: String, CodingKey { case name, title, count, cpu, memMb, locked, hasIcon }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? name
        count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 1
        cpu = (try? c.decodeIfPresent(Double.self, forKey: .cpu)) ?? 0
        memMb = (try? c.decodeIfPresent(Double.self, forKey: .memMb)) ?? 0
        locked = (try? c.decodeIfPresent(Bool.self, forKey: .locked)) ?? false
        hasIcon = (try? c.decodeIfPresent(Bool.self, forKey: .hasIcon)) ?? false
    }

    public static func detailPath(_ name: String) -> String { "/api/procs/detail?name=\(AgentQuery.encode(name))" }
    public static func iconPath(_ name: String) -> String { "/api/procs/icon?name=\(AgentQuery.encode(name))" }
}

/// `GET /api/procs/detail?name=`: every instance of one app.
public struct ProcessDetail: Decodable, Equatable, Sendable {
    public var name: String
    public var title: String
    public var locked: Bool
    public var instances: [ProcessInstance]

    public init(name: String, title: String? = nil, locked: Bool = false, instances: [ProcessInstance] = []) {
        self.name = name
        self.title = title ?? name
        self.locked = locked
        self.instances = instances
    }

    enum CodingKeys: String, CodingKey { case name, title, locked, instances }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? name
        locked = (try? c.decodeIfPresent(Bool.self, forKey: .locked)) ?? false
        instances = (try c.decodeIfPresent([Lossy<ProcessInstance>].self, forKey: .instances) ?? []).compactMap(\.value)
    }

    public var totalCPU: Double { instances.reduce(0) { $0 + $1.cpu } }
    public var totalMemMb: Double { instances.reduce(0) { $0 + $1.memMb } }
}

public struct ProcessInstance: Decodable, Equatable, Sendable, Identifiable {
    public var pid: Int
    public var cpu: Double
    public var memMb: Double
    /// Unix milliseconds.
    public var startedAt: Int64?
    /// An AI coding session this process belongs to.
    public var session: String?
    public var window: String?
    public var args: String?
    public var locked: Bool

    public var id: Int { pid }

    public init(pid: Int, cpu: Double = 0, memMb: Double = 0, startedAt: Int64? = nil, session: String? = nil,
                window: String? = nil, args: String? = nil, locked: Bool = false) {
        self.pid = pid
        self.cpu = cpu
        self.memMb = memMb
        self.startedAt = startedAt
        self.session = session
        self.window = window
        self.args = args
        self.locked = locked
    }

    enum CodingKeys: String, CodingKey { case pid, cpu, memMb, startedAt, session, window, args, locked }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pid = try c.decode(Int.self, forKey: .pid)
        cpu = (try? c.decodeIfPresent(Double.self, forKey: .cpu)) ?? 0
        memMb = (try? c.decodeIfPresent(Double.self, forKey: .memMb)) ?? 0
        startedAt = try? c.decodeLenientInt64(forKey: .startedAt)
        session = try? c.decodeIfPresent(String.self, forKey: .session)
        window = try? c.decodeIfPresent(String.self, forKey: .window)
        args = try? c.decodeIfPresent(String.self, forKey: .args)
        locked = (try? c.decodeIfPresent(Bool.self, forKey: .locked)) ?? false
    }

    /// The line that names this instance: its AI session, its window, its arguments, else the app.
    public func label(appTitle: String) -> String {
        if let session, !session.isEmpty { return "✳ " + session }
        for text in [window, args] { if let text, !text.isEmpty { return text } }
        return appTitle
    }
}

/// `POST /api/procs/kill` answer: 200 when something ended, 409 when nothing did, 403 when ending is off.
public struct KillResult: Decodable, Equatable, Sendable {
    public var killed: Int
    public var failed: Int
    public var error: String?

    public init(killed: Int = 0, failed: Int = 0, error: String? = nil) {
        self.killed = killed
        self.failed = failed
        self.error = error
    }

    enum CodingKeys: String, CodingKey { case killed, failed, error }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        killed = (try? c.decodeIfPresent(Int.self, forKey: .killed)) ?? 0
        failed = (try? c.decodeIfPresent(Int.self, forKey: .failed)) ?? 0
        error = try? c.decodeIfPresent(String.self, forKey: .error)
    }
}

/// What the phone may offer for ending processes. The agent decides (`Config.AllowKill`: a Processes widget with
/// "Allow ending processes" on an enabled page); the phone only mirrors it so it does not offer a button that is refused.
public enum ProcessKillPolicy {
    /// True when an enabled page of this phone's layout holds a Processes widget that allows ending.
    public static func allowed(in layout: PanelLayout?) -> Bool {
        guard let layout else { return false }
        return layout.pages.contains { page in
            page.enabled && page.widgets.contains { $0.type == "processes" && $0.options["allowKill"]?.boolValue != false }
        }
    }

    /// The Processes widget's own option (default on).
    public static func allowed(by options: JSONValue) -> Bool { options["allowKill"]?.boolValue != false }

    public static func pidPath(_ pid: Int) -> String { "/api/procs/kill?pid=\(pid)" }
    public static func namePath(_ name: String) -> String { "/api/procs/kill?name=\(AgentQuery.encode(name))" }
}

/// Query values for agent paths.
public enum AgentQuery {
    private static let allowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()

    public static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
