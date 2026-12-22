import DeskPanelKit
import SwiftUI

/// AI sessions (`sessions`): the coding sessions running on this host, which are working, waiting or idle. A tap opens
/// a session's model, timing and tokens, and for Claude Code the read-only conversation when the computer shares it.
/// Layout Grid (the default, also for any value this app does not know), List, or Summary (`SessionsSummary`).
struct SessionsWidget: View {
    let context: WidgetContext
    @State private var selected: CodingSession?

    private var feed: WorkFeed { WorkFeed(context.session.work) }
    private var layout: SessionsLayout { SessionsLayout(option: context.options["layout"]?.stringValue) }

    var body: some View {
        if layout == .summary {
            SessionsSummaryView(context: context, selected: $selected)
                .padding(10)
                .aiWidgetFill()
                .sheet(item: $selected) { session in
                    SessionDetailSheet(connection: context.connection, sessionID: session.id, fallback: session)
                }
                .accessibilityIdentifier("ai-sessions")
        } else {
            standard
        }
    }

    @ViewBuilder private var standard: some View {
        let feed = feed
        let sessions = feed.ordered
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("AI SESSIONS").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                CountChip(count: feed.counts.working, label: L("working"), color: .green)
                CountChip(count: feed.counts.waiting, label: L("waiting"), color: .orange)
                CountChip(count: feed.counts.idle, label: L("idle"), color: .gray)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("sessions-counts")
            if context.session.work == nil {
                AIWidgetNote(text: context.session.unavailable.contains(.work) ? L("Not shared by this computer") : L("Loading…"))
            } else if sessions.isEmpty {
                AIWidgetNote(text: L("No coding sessions running"))
            } else if layout == .list || context.place.w < 4 {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(sessions) { s in
                            Button { selected = s } label: { SessionRow(session: s, offset: context.connection.prompts.queue.offset) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 8)], spacing: 8) {
                        ForEach(sessions) { s in
                            Button { selected = s } label: { SessionTile(session: s) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(10)
        .aiWidgetFill()
        .sheet(item: $selected) { session in
            SessionDetailSheet(connection: context.connection, sessionID: session.id, fallback: session)
        }
        .accessibilityIdentifier("ai-sessions")
    }
}

/// The Summary layout: three counts, then the sessions that need action (waiting first, then finished), as many whole
/// rows as fit. At 3 × 2 cells or less only the counts.
private struct SessionsSummaryView: View {
    let context: WidgetContext
    @Binding var selected: CodingSession?

    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 40
    private static let rowGap: CGFloat = 6

    var body: some View {
        let countsOnly = SessionsSummary.countsOnly(w: context.place.w, h: context.place.h)
        VStack(alignment: .leading, spacing: 8) {
            if !countsOnly {
                Text("AI SESSIONS").font(.caption.weight(.bold)).foregroundStyle(.secondary)
            }
            if context.session.work == nil {
                AIWidgetNote(text: context.session.unavailable.contains(.work) ? L("Not shared by this computer") : L("Loading…"))
            } else {
                let summary = SessionsSummary(WorkFeed(context.session.work))
                HStack(spacing: 6) {
                    SummaryCount(count: summary.running, label: L("Running"), color: .green, compact: countsOnly)
                    SummaryCount(count: summary.needsInput, label: L("Needs input"), color: .orange, compact: countsOnly)
                    SummaryCount(count: summary.finished, label: L("Finished"), color: .blue, compact: countsOnly)
                }
                .frame(maxHeight: countsOnly ? .infinity : nil)
                .accessibilityIdentifier("sessions-summary-counts")
                if !countsOnly {
                    GeometryReader { geo in
                        let fit = max(0, Int((geo.size.height + Self.rowGap) / (rowHeight + Self.rowGap)))
                        VStack(spacing: Self.rowGap) {
                            ForEach(summary.actions.prefix(fit)) { s in
                                Button { selected = s } label: { SummaryRow(session: s).frame(height: rowHeight) }
                                    .buttonStyle(.plain)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
            }
        }
    }
}

private struct SummaryCount: View {
    let count: Int
    let label: String
    let color: Color
    let compact: Bool

    var body: some View {
        VStack(spacing: 2) {
            Text(verbatim: "\(count)")
                .font((compact ? Font.title3 : Font.title2).weight(.bold).monospacedDigit())
                .foregroundStyle(count == 0 ? Color.secondary : Color.primary)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, compact ? 2 : 6)
        .frame(maxWidth: .infinity, maxHeight: compact ? .infinity : nil)
        .background(color.opacity(count == 0 ? 0.05 : 0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(count) \(label)"))
    }
}

private struct SummaryRow: View {
    let session: CodingSession

    var body: some View {
        let name = session.summaryName
        let meta = [session.agent.name, session.title.flatMap { $0 == name ? nil : $0 }].compactMap { $0 }.joined(separator: " · ")
        HStack(spacing: 8) {
            SessionStatusDot(session: session)
            AgentMark(agent: session.agent, size: 20)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(meta).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(session.statusText).font(.caption2).foregroundStyle(session.statusColor).lineLimit(1)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("summary-session-\(session.id)")
    }
}

private struct CountChip: View {
    let count: Int
    let label: String
    let color: Color

    var body: some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(verbatim: "\(count)").font(.caption.weight(.semibold).monospacedDigit())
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

    var statusColor: Color {
        switch activity {
        case .waiting: return .orange
        case .failed: return .red
        case .working: return .green
        case .done: return .blue
        case .idle, .unknown: return .gray
        }
    }

    var displayName: String { name.isEmpty ? (project.isEmpty ? agent.name : project) : name }
}

private struct SessionStatusDot: View {
    let session: CodingSession

    var body: some View {
        Circle()
            .fill(session.statusColor)
            .frame(width: 9, height: 9)
            .overlay {
                if session.activity == .working || session.activity == .waiting {
                    Circle().stroke(session.statusColor.opacity(0.4), lineWidth: 3).scaleEffect(1.7)
                }
            }
    }
}

private struct SessionTile: View {
    let session: CodingSession

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                AgentMark(agent: session.agent, size: 22)
                Spacer(minLength: 0)
                SessionStatusDot(session: session)
            }
            Text(session.displayName).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(session.statusText)
                .font(.caption)
                .foregroundStyle(session.activity == .waiting ? Color.orange : Color.secondary)
                .lineLimit(2)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 86, alignment: .topLeading)
        .background(session.statusColor.opacity(session.activity == .idle ? 0.06 : 0.14),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("session-\(session.id)")
    }
}

private struct SessionRow: View {
    let session: CodingSession
    let offset: TimeInterval

    var body: some View {
        HStack(spacing: 8) {
            AgentMark(agent: session.agent, size: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.displayName).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(session.statusText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if session.since > 0 {
                Text(AIFormat.ago(agentMs: session.since, offset: offset))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            SessionStatusDot(session: session)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("session-\(session.id)")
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

/// A short note in an AI widget.
struct AIWidgetNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    /// Fills the widget's cells and never draws outside them, whatever the content's own size.
    func aiWidgetFill() -> some View {
        frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading).clipped()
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
