import DeskPanelKit
import SwiftUI

/// AI sessions (`sessions`): the coding sessions running on this host, which are working, waiting or idle. A tap opens
/// a session's model, timing and tokens, and for Claude Code the read-only conversation when the computer shares it.
/// Layout Grid (the default, also for any value this app does not know), List, or Summary (`SessionsSummary`).
struct SessionsWidget: View {
    let context: WidgetContext
    @State private var selected: CodingSession?
    @Environment(\.widgetSpace) private var space

    private var layout: SessionsLayout { SessionsLayout(option: context.options["layout"]?.stringValue) }

    var body: some View {
        Group {
            if layout == .summary {
                SessionsSummaryView(context: context, selected: $selected)
            } else {
                standard
            }
        }
        .sheet(item: $selected) { session in
            SessionDetailSheet(connection: context.connection, sessionID: session.id, fallback: session)
        }
        .accessibilityIdentifier("ai-sessions")
    }

    private var standard: some View {
        let feed = WorkFeed(context.session.work)
        let sessions = feed.ordered
        let counts = HStack(spacing: 10) {
            SessionCount(count: feed.counts.working, activity: .working, label: L("working"))
            SessionCount(count: feed.counts.waiting, activity: .waiting, label: L("waiting"))
            SessionCount(count: feed.counts.idle, activity: .idle, label: L("idle"))
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sessions-counts")
        // In a narrow card the counts say more than half a title.
        let isNarrow = space.size.width < 200
        return ControlCard(title: isNarrow ? "" : L("AI sessions"), symbol: "sparkles", tint: .purple) {
            counts
        } content: {
            VStack(alignment: .leading, spacing: 6) {
                if isNarrow { counts }
                list(sessions)
            }
        }
        .accessibilityLabel(L("AI sessions"))
    }

    private func list(_ sessions: [CodingSession]) -> some View {
        Group {
            if context.session.work == nil {
                SessionsMissing(context: context)
            } else if sessions.isEmpty {
                WidgetMessage(text: L("No coding sessions running"), symbol: "sparkles")
            } else if layout == .list || context.place.w < 4 {
                WidgetRows(data: sessions, spacing: 6, scrolls: true) { s in
                    Button { selected = s } label: {
                        WidgetRow(title: s.displayName, detail: Text(s.statusText),
                                  note: s.since > 0 ? AIFormat.ago(agentMs: s.since, offset: context.connection.prompts.queue.offset) : "") {
                            AgentMark(agent: s.agent, size: 28)
                        } trailing: {
                            SessionMark(activity: s.activity)
                        }
                    }
                    .buttonStyle(PressedStyle())
                    .accessibilityIdentifier("session-\(s.id)")
                }
            } else {
                ControlGrid(items: sessions, minWidth: 124, maxHeight: 104, minHeight: 78) { s in
                    Button { selected = s } label: { SessionTile(session: s) }
                        .buttonStyle(PressedStyle())
                        .accessibilityIdentifier("session-\(s.id)")
                }
            }
        }
    }
}

/// Why there are no sessions to show yet.
private struct SessionsMissing: View {
    let context: WidgetContext

    var body: some View {
        if context.session.unavailable.contains(.work) {
            WidgetMessage(text: L("Not shared by this computer"), symbol: "lock.fill")
        } else {
            WidgetMessage(text: L("Loading…"), isLoading: true)
        }
    }
}

/// The Summary layout: three counts, then the sessions that need action (waiting first, then finished), as many whole
/// rows as fit. At 3 × 2 cells or less only the counts.
private struct SessionsSummaryView: View {
    let context: WidgetContext
    @Binding var selected: CodingSession?

    var body: some View {
        let countsOnly = SessionsSummary.countsOnly(w: context.place.w, h: context.place.h)
        ControlCard(title: countsOnly ? "" : L("AI sessions"), symbol: "sparkles", tint: .purple) {
            if context.session.work == nil {
                SessionsMissing(context: context)
            } else {
                let summary = SessionsSummary(WorkFeed(context.session.work))
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: countsOnly ? 4 : 8) {
                        SummaryCount(count: summary.running, activity: .working, label: L("Running"), compact: countsOnly)
                        SummaryCount(count: summary.needsInput, activity: .waiting, label: L("Needs input"), compact: countsOnly)
                        SummaryCount(count: summary.finished, activity: .done, label: L("Finished"), compact: countsOnly)
                    }
                    .frame(maxHeight: countsOnly ? .infinity : nil)
                    .fixedSize(horizontal: false, vertical: !countsOnly)
                    .accessibilityIdentifier("sessions-summary-counts")
                    if !countsOnly {
                        WidgetRows(data: summary.actions) { s in
                            Button { selected = s } label: { SummaryRow(session: s) }
                                .buttonStyle(PressedStyle())
                                .accessibilityIdentifier("summary-session-\(s.id)")
                        }
                    }
                }
            }
        }
    }
}

/// A count as a tile, like the lists in Reminders.
private struct SummaryCount: View {
    let count: Int
    let activity: CodingSession.Activity
    let label: String
    let compact: Bool

    var body: some View {
        VStack(alignment: compact ? .center : .leading, spacing: 2) {
            if compact {
                SessionMark(activity: activity)
                number
            } else {
                HStack {
                    SessionMark(activity: activity)
                    Spacer(minLength: 4)
                    number
                }
            }
            Text(label).font(.caption).foregroundStyle(.secondary)
                // A single word shrinks rather than breaks.
                .lineLimit(label.contains(" ") ? 2 : 1).minimumScaleFactor(0.7).multilineTextAlignment(compact ? .center : .leading)
        }
        .padding(.horizontal, compact ? 1 : 10)
        .padding(.vertical, compact ? 4 : 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.tertiarySystemFill), in: ControlTile.shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(count) \(label)"))
    }

    private var number: some View {
        Text(verbatim: "\(count)").font(compact ? .headline : .title2.weight(.semibold)).monospacedDigit()
            .foregroundStyle(count == 0 ? Color.secondary : Color.primary)
    }
}

private struct SummaryRow: View {
    let session: CodingSession

    var body: some View {
        let name = session.summaryName
        let meta = [session.agent.name, session.title.flatMap { $0 == name ? nil : $0 }].compactMap { $0 }.joined(separator: " · ")
        WidgetRow(title: name, detail: Text(meta), note: session.statusText) {
            AgentMark(agent: session.agent, size: 28)
        } trailing: {
            SessionMark(activity: session.activity)
        }
    }
}

private struct SessionCount: View {
    let count: Int
    let activity: CodingSession.Activity
    let label: String

    var body: some View {
        HStack(spacing: 3) {
            SessionMark(activity: activity).imageScale(.small)
            Text(verbatim: "\(count)").font(.footnote.weight(.semibold)).monospacedDigit()
        }
        .opacity(count == 0 ? 0.45 : 1)
        .accessibilityLabel(Text(verbatim: "\(count) \(label)"))
    }
}

extension CodingSession {
    var statusText: String {
        switch status {
        case "busy": return L("Working")
        case "shell": return L("Running a command")
        case "waiting": return waitingFor.map { L("Waiting: \($0)") } ?? L("Waiting for input")
        case "idle": return L("Idle")
        case "completed": return L("Done")
        case "stopped": return L("Stopped")
        case "failed": return L("Failed")
        default: return L("No signal")
        }
    }

    var displayName: String { name.isEmpty ? (project.isEmpty ? agent.name : project) : name }
}

/// What a session is doing, as a symbol.
private struct SessionMark: View {
    let activity: CodingSession.Activity

    var body: some View {
        Image(systemName: symbol).font(.footnote).foregroundStyle(color).accessibilityHidden(true)
    }

    private var symbol: String {
        switch activity {
        case .waiting: return "exclamationmark.bubble.fill"
        case .failed: return "xmark.circle.fill"
        case .working: return "bolt.fill"
        case .done: return "checkmark.circle.fill"
        case .idle: return "moon.fill"
        case .unknown: return "questionmark.circle"
        }
    }

    private var color: Color {
        switch activity {
        case .waiting: return .orange
        case .failed: return .red
        case .working: return .green
        case .done: return .blue
        case .idle, .unknown: return .gray
        }
    }
}

/// A session as a tile; one that waits for an answer is outlined.
private struct SessionTile: View {
    let session: CodingSession

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                AgentMark(agent: session.agent, size: 24)
                Spacer(minLength: 0)
                SessionMark(activity: session.activity).imageScale(.large)
            }
            Spacer(minLength: 2)
            Text(session.displayName).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(session.statusText).font(.caption).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.9)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.tertiarySystemFill), in: ControlTile.shape)
        .overlay { if session.activity == .waiting { ControlTile.shape.strokeBorder(.orange, lineWidth: 2) } }
        .contentShape(ControlTile.shape)
        .accessibilityElement(children: .combine)
    }
}

/// One session's model, timing and tokens; the conversation for Claude Code.
struct SessionDetailSheet: View {
    let connection: HostConnection
    let sessionID: String
    let fallback: CodingSession

    @Environment(\.dismiss) private var dismiss
    @State private var conversation: SessionConversation?
    @State private var conversationFailed = false

    private var live: CodingSession? {
        WorkFeed(connection.session.work).sessions.first { $0.id == sessionID }
    }

    /// The live row, else the row the sheet was opened for. A T3 Code title is shown only from the live row: the agent
    /// drops its rows when the owner stops sharing titles.
    private var session: CodingSession {
        if let live { return live }
        var s = fallback
        if s.agent == .t3 { s.title = nil }
        return s
    }

    var body: some View {
        let s = session
        let offset = connection.prompts.queue.offset
        NavigationStack {
            List {
                Section {
                    LabeledContent("Status", value: s.statusText)
                    if !s.project.isEmpty { LabeledContent("Project", value: s.project) }
                    if let title = s.title { LabeledContent("Chat", value: title) }
                    if let model = s.model { LabeledContent("Model", value: model) }
                    if let effort = s.effort { LabeledContent("Effort", value: effort) }
                    if let tool = s.lastTool { LabeledContent("Last tool", value: tool) }
                }
                Section("Timing") {
                    if s.startedAt > 0 { LabeledContent("Started", value: L("\(AIFormat.ago(agentMs: s.startedAt, offset: offset)) ago")) }
                    if let turn = s.turnStartedAt, turn > 0, s.activity == .working {
                        LabeledContent("This turn", value: AIFormat.ago(agentMs: turn, offset: offset))
                    }
                    if s.since > 0 { LabeledContent("Status since", value: L("\(AIFormat.ago(agentMs: s.since, offset: offset)) ago")) }
                }
                if s.totalTokens != nil || s.inputTokens != nil || s.contextUse != nil {
                    Section("Tokens") {
                        if let n = s.totalTokens { LabeledContent("Total", value: QuotaFormat.tokens(n)) }
                        if let n = s.inputTokens { LabeledContent("Input", value: QuotaFormat.tokens(n)) }
                        if let n = s.cachedInputTokens { LabeledContent("Cached input", value: QuotaFormat.tokens(n)) }
                        if let n = s.outputTokens { LabeledContent("Output", value: QuotaFormat.tokens(n)) }
                        if let n = s.reasoningTokens { LabeledContent("Reasoning", value: QuotaFormat.tokens(n)) }
                        if let use = s.contextUse {
                            VStack(alignment: .leading, spacing: 4) {
                                LabeledContent("Context", value: "\(Int((use * 100).rounded()))%")
                                ProgressView(value: use).tint(use > 0.85 ? .red : use > 0.6 ? .orange : .accentColor)
                            }
                        }
                    }
                }
                if s.hasConversation {
                    Section("Conversation") {
                        if let conversation {
                            if !conversation.enabled {
                                Text("The computer does not share conversations. Turn on “Show the conversation on the phone” in its Claude Code settings.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            } else if conversation.messages.isEmpty && conversation.steps.isEmpty {
                                Text("Nothing yet").foregroundStyle(.secondary)
                            } else {
                                ForEach(conversation.messages) { m in
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(m.role == "user" ? L("You") : "Claude").font(.caption.weight(.bold))
                                            .foregroundStyle(m.role == "user" ? Color.accentColor : Color.secondary)
                                        Text(m.text).font(.callout).textSelection(.enabled)
                                    }
                                }
                                ForEach(conversation.steps) { step in
                                    Label(step.tool + (step.detail.map { " · \($0)" } ?? ""),
                                          systemImage: step.running ? "ellipsis.circle" : "checkmark.circle")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } else if conversationFailed {
                            Text("The computer did not answer").foregroundStyle(.secondary)
                        } else {
                            ProgressView()
                        }
                    }
                }
            }
            .navigationTitle(s.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        AgentMark(agent: s.agent, size: 20)
                        Text(s.displayName).font(.headline).lineLimit(1)
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task(id: s.hasConversation) {
                guard s.hasConversation else { return }
                while !Task.isCancelled {
                    do {
                        let data = try await connection.read(SessionConversation.path(for: sessionID))
                        conversation = SessionConversation(try AgentStateDecoder.decode(JSONValue.self, from: data))
                        conversationFailed = false
                    } catch {
                        conversationFailed = true
                    }
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                }
            }
        }
        // a permission prompt is drawn above the pages, not above this sheet: make way for it
        .onChange(of: connection.prompts.queue.head?.key) { _, key in
            if key != nil { dismiss() }
        }
        .accessibilityIdentifier("session-detail")
    }
}

enum AIFormat {
    /// How long ago an agent time was, on the phone's clock corrected by the agent's offset: `3m`, `2h 5m`.
    static func ago(agentMs: Int64, offset: TimeInterval) -> String {
        let nowMs = (Date().timeIntervalSince1970 + offset) * 1000
        return QuotaFormat.duration(ms: nowMs - Double(agentMs))
    }

    /// A reset time: `14:00 · in 2h 10m`, or `Fri 14:00 · in 2d 3h`.
    static func reset(_ ms: Int64?, now: Date = Date()) -> String? {
        guard let ms else { return nil }
        let date = Date(timeIntervalSince1970: TimeInterval(ms) / 1000)
        let left = date.timeIntervalSince(now) * 1000
        guard left > 0 else { return L("resetting") }
        let time = Calendar.current.isDate(date, inSameDayAs: now)
            ? date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Localization.locale))
            : date.formatted(.dateTime.weekday(.abbreviated).hour().minute().locale(Localization.locale))
        return L("\(time) · in \(QuotaFormat.duration(ms: left))")
    }
}
