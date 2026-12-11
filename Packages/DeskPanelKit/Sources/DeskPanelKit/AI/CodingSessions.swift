// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/main.js` (S_ORDER, notifyTransitions) and the
// `AgentSession` record of `agent/PhoneBox.Agent/SessionMonitor.cs`.
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation

/// One running AI coding session from the agent's `work` feed (`AgentSession` in `SessionMonitor.cs`). Times are the
/// agent's clock, Unix ms.
public struct CodingSession: Equatable, Sendable, Identifiable {
    public var id: String
    /// `claude`, `codex`, `opencode`, `cursor`, `antigravity`, `grok`, `pi`, `gentle-shell`, `workbuddy`, `vibe`, `t3`
    /// (T3 Code threads, agents that report them)…
    public var tool: String
    public var name: String
    public var project: String
    /// `busy`, `waiting`, `shell`, `idle`; WorkBuddy and T3 Code also `completed`, `stopped`, `failed`, `unknown`. Any
    /// other value is shown as having no signal.
    public var status: String
    public var waitingFor: String?
    public var since: Int64
    public var startedAt: Int64
    public var pid: Int?
    public var model: String?
    public var effort: String?
    public var totalTokens: Int64?
    public var inputTokens: Int64?
    public var outputTokens: Int64?
    public var cachedInputTokens: Int64?
    public var reasoningTokens: Int64?
    public var lastInputTokens: Int64?
    public var contextWindow: Int64?
    public var turnStartedAt: Int64?
    public var outcome: String?
    public var lastTool: String?
    public var title: String?
    public var codexCompletedAt: Int64?

    public init(id: String, tool: String, name: String = "", project: String = "", status: String,
                waitingFor: String? = nil, since: Int64 = 0, startedAt: Int64 = 0, pid: Int? = nil,
                model: String? = nil, effort: String? = nil, totalTokens: Int64? = nil, inputTokens: Int64? = nil,
                outputTokens: Int64? = nil, cachedInputTokens: Int64? = nil, reasoningTokens: Int64? = nil,
                lastInputTokens: Int64? = nil, contextWindow: Int64? = nil, turnStartedAt: Int64? = nil,
                outcome: String? = nil, lastTool: String? = nil, title: String? = nil, codexCompletedAt: Int64? = nil) {
        self.id = id
        self.tool = tool
        self.name = name
        self.project = project
        self.status = status
        self.waitingFor = waitingFor
        self.since = since
        self.startedAt = startedAt
        self.pid = pid
        self.model = model
        self.effort = effort
        self.totalTokens = totalTokens
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cachedInputTokens = cachedInputTokens
        self.reasoningTokens = reasoningTokens
        self.lastInputTokens = lastInputTokens
        self.contextWindow = contextWindow
        self.turnStartedAt = turnStartedAt
        self.outcome = outcome
        self.lastTool = lastTool
        self.title = title
        self.codexCompletedAt = codexCompletedAt
    }

    init?(_ v: JSONValue) {
        guard let id = v["id"]?.stringValue, !id.isEmpty else { return nil }
        func text(_ k: String) -> String? { v[k]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } }
        func int(_ k: String) -> Int64? { v[k]?.int64Value }
        self.init(id: id, tool: text("tool") ?? "", name: text("name") ?? "", project: text("project") ?? "",
                  status: text("status") ?? "unknown", waitingFor: text("waitingFor"),
                  since: int("since") ?? 0, startedAt: int("startedAt") ?? 0, pid: int("pid").map { Int($0) },
                  model: text("model"), effort: text("effort"), totalTokens: int("totalTokens"),
                  inputTokens: int("inputTokens"), outputTokens: int("outputTokens"),
                  cachedInputTokens: int("cachedInputTokens"), reasoningTokens: int("reasoningTokens"),
                  lastInputTokens: int("lastInputTokens"), contextWindow: int("contextWindow"),
                  turnStartedAt: int("turnStartedAt"), outcome: text("outcome"), lastTool: text("lastTool"),
                  title: text("title"), codexCompletedAt: int("codexCompletedAt"))
    }

    public var agent: CodingAgent { CodingAgent(tool: tool) }

    public enum Activity: Int, Comparable, Sendable, CaseIterable {
        case waiting, failed, working, done, idle, unknown

        public static func < (a: Activity, b: Activity) -> Bool { a.rawValue < b.rawValue }
    }

    /// The status as the panel groups it (the stock panel's `S_ORDER`: waiting, failed, busy/shell, completed/stopped,
    /// idle, unknown).
    public var activity: Activity {
        switch status {
        case "waiting": return .waiting
        case "failed": return .failed
        case "busy", "shell": return .working
        case "completed", "stopped": return .done
        case "idle": return .idle
        default: return .unknown
        }
    }

    /// The share of the context window the last turn used, 0–1.
    public var contextUse: Double? {
        guard let used = lastInputTokens, let window = contextWindow, window > 0 else { return nil }
        return min(1, Double(used) / Double(window))
    }

    /// Whether the read-only conversation can be asked for (Claude Code sessions only).
    public var hasConversation: Bool { tool == "claude" }
}

/// `GET /api/work` and the stream's `work` frames: the running sessions (the feed also carries GitHub and WorkBuddy
/// parts, read by their own widgets).
public struct WorkFeed: Equatable, Sendable {
    public var sessions: [CodingSession]

    public init(sessions: [CodingSession]) {
        self.sessions = sessions
    }

    public init(_ value: JSONValue?) {
        sessions = (value?["sessions"]?.arrayValue ?? []).compactMap(CodingSession.init)
    }

    /// Sessions in the panel's order: waiting first, then failed, working, done, idle; newest change first within.
    public var ordered: [CodingSession] {
        sessions.sorted { a, b in
            a.activity != b.activity ? a.activity < b.activity : (a.since, a.id) > (b.since, b.id)
        }
    }

    public struct Counts: Equatable, Sendable {
        public var working = 0
        public var waiting = 0
        public var idle = 0
    }

    /// How many are working (busy or shell), waiting for input, or idle (anything else).
    public var counts: Counts {
        var c = Counts()
        for s in sessions {
            switch s.activity {
            case .working: c.working += 1
            case .waiting: c.waiting += 1
            default: c.idle += 1
            }
        }
        return c
    }
}

/// The AI sessions widget's `layout` option: `grid` (the default), `list` or `summary` (agents that offer it). Any
/// other value is Grid.
public enum SessionsLayout: String, Equatable, Sendable {
    case grid, list, summary

    public init(option: String?) {
        self = option.flatMap { SessionsLayout(rawValue: $0.lowercased()) } ?? .grid
    }
}

/// The Summary layout: how many sessions are running (busy), need input (waiting) and have finished (completed,
/// failed or stopped), then what needs action, those waiting first, then the finished ones, newest first in each.
public struct SessionsSummary: Equatable, Sendable {
    public static let finishedStatuses: Set<String> = ["completed", "failed", "stopped"]

    public var running: Int
    public var needsInput: Int
    public var finished: Int
    public var actions: [CodingSession]

    public init(_ feed: WorkFeed) {
        let newest: (CodingSession, CodingSession) -> Bool = { a, b in (a.since, a.id) > (b.since, b.id) }
        let waiting = feed.sessions.filter { $0.status == "waiting" }.sorted(by: newest)
        let finished = feed.sessions.filter { Self.finishedStatuses.contains($0.status) }.sorted(by: newest)
        running = feed.sessions.filter { $0.status == "busy" }.count
        needsInput = waiting.count
        self.finished = finished.count
        actions = waiting + finished
    }

    /// At the smallest size (3 × 2 cells or less) the widget shows only the counts.
    public static func countsOnly(w: Int, h: Int) -> Bool { w <= 3 && h <= 2 }
}

extension CodingSession {
    /// The name a Summary row leads with: the project, else the session's name, else its title.
    public var summaryName: String {
        [project, name, title ?? ""].first { !$0.isEmpty } ?? ""
    }
}

/// Watches one host's sessions for the moments the panel announces (IN-AI-5): a session that finished its turn
/// (busy or shell → idle; Codex by its completion time), one that starts waiting for input, a WorkBuddy turn that
/// failed or completed. The first feed only learns the statuses.
public struct SessionTransitions: Sendable {
    public enum Transition: Equatable, Sendable {
        case finished(CodingSession)
        case waiting(CodingSession)
        case failed(CodingSession)
    }

    private var previous: [String: String] = [:]
    private var codexCompleted: [String: Int64] = [:]
    private var loaded = false
    private var startedAt: Int64 = 0

    public init() {}

    /// Compares `feed` with the last one; `agentNow` is the agent's clock (for Codex completions before the first
    /// feed).
    public mutating func observe(_ feed: WorkFeed, agentNow: Int64) -> [Transition] {
        if !loaded { startedAt = agentNow }
        var out: [Transition] = []
        for s in feed.sessions {
            let before = previous[s.id]
            let becameIdle = (before == "busy" || before == "shell") && s.status == "idle"
            var codexFinished = false
            if s.tool == "codex" {
                let legacy = s.codexCompletedAt == nil && becameIdle && s.outcome == "completed"
                let at = s.codexCompletedAt ?? (legacy ? s.since : nil)
                if let at, at > 0 {
                    let last = codexCompleted[s.id] ?? startedAt
                    codexFinished = loaded && at > last
                    if !loaded || at > last { codexCompleted[s.id] = at }
                } else if at == 0, codexCompleted[s.id] == nil {
                    codexCompleted[s.id] = 0
                } else {
                    codexFinished = legacy
                }
            }
            if loaded && (codexFinished || (s.tool != "codex" && becameIdle)) {
                out.append(.finished(s))
            } else if loaded, let before, before != s.status {
                if s.status == "waiting" {
                    out.append(.waiting(s))
                } else if s.tool == "workbuddy" && before == "busy" && s.status == "failed" {
                    out.append(.failed(s))
                } else if s.tool == "workbuddy" && before == "busy" && (s.status == "completed" || s.status == "stopped") {
                    out.append(.finished(s))
                }
            }
            previous[s.id] = s.status
        }
        loaded = true
        return out
    }
}

/// `GET /api/work/conversation?id=`: the recent messages and steps of a Claude Code session, when the computer
/// shares them ("Show the conversation on the phone").
public struct SessionConversation: Equatable, Sendable {
    public struct Message: Equatable, Sendable, Identifiable {
        public var id: Int
        /// `user` or `assistant`.
        public var role: String
        public var text: String
        public var at: Int64
    }

    public struct Step: Equatable, Sendable, Identifiable {
        public var id: Int
        public var tool: String
        /// A file name, a program or a web host; never a command line.
        public var detail: String?
        public var at: Int64
        public var running: Bool
    }

    /// The computer shares conversations.
    public var enabled: Bool
    public var messages: [Message]
    public var steps: [Step]

    public init(_ v: JSONValue) {
        enabled = v["enabled"]?.boolValue == true
        messages = (v["messages"]?.arrayValue ?? []).enumerated().compactMap { i, m in
            guard let text = m["text"]?.stringValue else { return nil }
            return Message(id: i, role: m["role"]?.stringValue ?? "assistant", text: text, at: m["at"]?.int64Value ?? 0)
        }
        steps = (v["steps"]?.arrayValue ?? []).enumerated().compactMap { i, s in
            guard let tool = s["tool"]?.stringValue else { return nil }
            return Step(id: i, tool: tool, detail: s["detail"]?.stringValue, at: s["at"]?.int64Value ?? 0,
                        running: s["running"]?.boolValue == true)
        }
    }

    public static func path(for sessionID: String) -> String {
        "/api/work/conversation?id=" + ApprovalDecision.encode(sessionID)
    }
}

/// Finish toast settings from a host's `config.display`.
public struct FinishAlertSettings: Equatable, Sendable {
    /// `display.finishToast` (default on).
    public var toast: Bool
    /// `display.finishToastSec` (default 3, 1–30).
    public var seconds: Double
    /// `display.finishSound` (default off).
    public var sound: Bool
    /// `display.finishTone`.
    public var tone: String?
    public var volume: Int
    public var vibrate: Bool

    public init(config: JSONValue?) {
        let d = config?["display"] ?? .null
        toast = d["finishToast"]?.boolValue != false
        seconds = min(30, max(1, d["finishToastSec"]?.lenientDouble ?? 3))
        sound = d["finishSound"]?.boolValue == true
        tone = d["finishTone"]?.stringValue
        volume = d["finishSoundVolume"]?.lenientInt ?? 70
        vibrate = d["vibrate"]?.boolValue != false
    }
}
