import DeskPanelKit
import SwiftUI

/// The AI layer above one host's pages: the permission prompt card for the oldest open prompt (IN-AI-2), the note
/// on what became of an answer, and the session finish toast (IN-AI-5). Every control answers the card it was drawn
/// for, on the host this panel shows.
struct ApprovalOverlay: View {
    let controller: AIPanelController

    private var prompts: HostApprovals { controller.connection.prompts }

    var body: some View {
        ZStack {
            if let card = prompts.queue.head {
                Rectangle()
                    .fill(.black.opacity(0.35))
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                ApprovalCard(prompts: prompts, card: card, host: controller.connection.credentials.name)
                    .id(card.key)
                    .padding(12)
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
            }
            VStack(spacing: 8) {
                if let result = prompts.result {
                    ResultNote(result: result) { prompts.clearResult() }
                        .id(result.id)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                if let toast = controller.toast {
                    NotificationToast(notification: toast.notification) { controller.dismissToast() }
                        .id(toast.id)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .frame(maxWidth: 560)
        }
        .animation(.easeInOut(duration: 0.2), value: prompts.queue.head?.key)
        .animation(.easeInOut(duration: 0.25), value: prompts.result?.id)
        .animation(.easeInOut(duration: 0.25), value: controller.toast?.id)
    }
}

/// What became of the last answer.
private struct ResultNote: View {
    let result: HostApprovals.Result
    let dismiss: () -> Void

    var body: some View {
        Button(action: dismiss) {
            Label(result.message, systemImage: result.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(result.isError ? Color.orange : Color.green)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("approval-result")
    }
}

/// One permission prompt: who asks, what for, and the answers this card takes.
struct ApprovalCard: View {
    let prompts: HostApprovals
    let card: Approval
    let host: String

    @State private var expanded: Bool
    @State private var text = ""
    @FocusState private var textFocused: Bool
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    init(prompts: HostApprovals, card: Approval, host: String) {
        self.prompts = prompts
        self.card = card
        self.host = host
        // a high-risk card opens with the whole command; a reply card with Claude's whole message
        _expanded = State(initialValue: card.highRisk || card.reply)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let now = context.date
            let queue = prompts.queue
            let locked = queue.isLocked(card, at: now)
            let compact = verticalSizeClass == .compact
            Group {
                if compact {
                    HStack(alignment: .top, spacing: 16) {
                        ScrollView { details(queue: queue, now: now) }
                        ScrollView { answers(queue: queue, now: now, locked: locked) }
                            .frame(maxWidth: 320)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        ScrollView { details(queue: queue, now: now) }
                            .scrollBounceBehavior(.basedOnSize)
                        answers(queue: queue, now: now, locked: locked)
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: compact ? 860 : 560)
            .fixedSize(horizontal: false, vertical: !compact)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(card.highRisk ? Color.red.opacity(0.7) : Color.primary.opacity(0.08), lineWidth: card.highRisk ? 2 : 1)
            }
            .shadow(color: .black.opacity(0.25), radius: 24, y: 8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("approval-card")
    }

    // MARK: - What is asked

    @ViewBuilder
    private func details(queue: ApprovalQueue, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AgentMark(agent: card.agent, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(card.source.isEmpty ? card.agent.name : card.source).font(.headline)
                    Text(project).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                    if !card.cwd.isEmpty {
                        Text(card.cwd).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                    }
                }
                Spacer(minLength: 4)
                if queue.cards.count > 1 {
                    Text(L("1 of \(queue.cards.count)"))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.secondary.opacity(0.15), in: Capsule())
                        .accessibilityIdentifier("approval-count")
                }
            }
            if card.highRisk {
                Label("High risk", systemImage: "exclamationmark.octagon.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.red, in: Capsule())
                    .accessibilityIdentifier("approval-high-risk")
            }
            Text(card.tool).font(.title3.weight(.semibold)).lineLimit(3)
            if let description = card.description {
                Text(description).font(.subheadline).foregroundStyle(.secondary)
            }
            if !card.detail.isEmpty {
                let clamped = card.clampedDetail
                Text(expanded || clamped == nil ? card.detail : clamped!)
                    .font(card.kind == .permission ? .callout.monospaced() : .callout)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityIdentifier("approval-detail")
                if clamped != nil {
                    Button(expanded ? L("Show less") : L("Show more")) { expanded.toggle() }
                        .font(.caption.weight(.semibold))
                }
            }
            if card.offersAlways, let pattern = card.alwaysPattern {
                Text(L("Allow always saves: \(pattern)")).font(.caption).foregroundStyle(.secondary)
            }
            if let line = timeLine(queue: queue, now: now) {
                Label(line, systemImage: "terminal")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(queue.isExpired(card, at: now) ? Color.orange : Color.secondary)
                    .accessibilityIdentifier("approval-time")
            }
        }
    }

    /// The project and the computer it runs on.
    private var project: String {
        let name = card.project.isEmpty ? card.session : card.project
        return name.isEmpty ? host : L("\(name) on \(host)")
    }

    private func timeLine(queue: ApprovalQueue, now: Date) -> String? {
        if card.kind == .question {
            return card.reply || !card.options.isEmpty ? nil : L("Answer in the terminal")
        }
        guard card.expiresAt > 0 else { return nil }
        let left = queue.phoneDate(agentMs: card.expiresAt).timeIntervalSince(now)
        guard left > 0 else { return L("Asking in the terminal") }
        let s = Int(left.rounded(.up))
        let time = "\(s / 60):" + String(format: "%02d", s % 60)
        return L("Asked in the terminal in \(time)")
    }

    // MARK: - Answers

    @ViewBuilder
    private func answers(queue: ApprovalQueue, now: Date, locked: Bool) -> some View {
        let armed = queue.armed(at: now)
        VStack(spacing: 10) {
            if !card.options.isEmpty {
                ForEach(card.options, id: \.value) { option in
                    let isArmed = armed?.decision == .answer(option.value)
                    Button {
                        tap(.answer(option.value))
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(isArmed ? L("Tap again to confirm · \(queue.confirmSecondsLeft(at: now))") : option.label)
                                .font(.body.weight(.semibold))
                            if let description = option.description, !isArmed {
                                Text(description).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .tint(isArmed ? .red : .accentColor)
                    .disabled(locked)
                    .accessibilityIdentifier("approval-option-\(option.value)")
                }
            }
            if card.offersText {
                HStack(spacing: 8) {
                    TextField(card.reply ? L("Reply to \(card.agent.name)") : L("Type an answer"), text: $text, axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(.roundedBorder)
                        .focused($textFocused)
                        .submitLabel(.send)
                        .onSubmit(sendText)
                        .disabled(locked)
                        .accessibilityIdentifier("approval-text")
                    Button("Send", action: sendText)
                        .buttonStyle(.borderedProminent)
                        .disabled(locked || ApprovalDecision.typed(text).isEmpty)
                        .accessibilityIdentifier("approval-send")
                }
            }
            if card.offersSkip {
                Button(card.reply ? L("Done") : L("Got it")) { tap(.skip) }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                    .disabled(locked)
                    .accessibilityIdentifier("approval-skip")
            }
            if card.offersAllowDeny {
                if card.offersAlways {
                    let left = queue.alwaysSecondsLeft(card, at: now)
                    let isArmed = armed?.decision == .always
                    Button {
                        tap(.always)
                    } label: {
                        Text(isArmed ? L("Tap again to allow always · \(queue.confirmSecondsLeft(at: now))")
                             : left > 0 ? L("Allow Always · \(left)") : L("Allow Always"))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                    .tint(isArmed ? .red : .green)
                    .disabled(locked || left > 0)
                    .accessibilityIdentifier("approval-always")
                }
                HStack(spacing: 10) {
                    Button(role: .destructive) {
                        tap(.deny)
                    } label: {
                        Text("Deny").frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)
                    .disabled(locked)
                    .accessibilityIdentifier("approval-deny")
                    let isArmed = armed?.decision == .allow
                    Button {
                        tap(.allow)
                    } label: {
                        Text(isArmed ? L("Tap again to allow · \(queue.confirmSecondsLeft(at: now))") : L("Allow"))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isArmed || card.highRisk ? .red : .green)
                    .disabled(locked)
                    .accessibilityIdentifier("approval-allow")
                }
                .font(.headline)
            }
            if locked, queue.sending == card.key {
                ProgressView().controlSize(.small)
            }
        }
    }

    private func tap(_ decision: ApprovalDecision) {
        let drawn = card
        Task { await prompts.answer(decision, for: drawn) }
    }

    private func sendText() {
        let value = ApprovalDecision.typed(text)
        guard !value.isEmpty else { return }
        textFocused = false
        tap(.answer(value))
    }
}

/// A coding agent's mark: its color and a glyph of this app's own.
struct AgentMark: View {
    let agent: CodingAgent
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: agent.symbol)
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(agent.color.gradient, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityLabel(agent.name)
    }
}

extension CodingAgent {
    var color: Color {
        switch self {
        case .claude: return Color(red: 0.85, green: 0.47, blue: 0.34)
        case .codex: return Color(white: 0.25)
        case .opencode: return .indigo
        case .cursor: return .teal
        case .antigravity: return .blue
        case .grok: return Color(white: 0.4)
        case .pi, .gentleShell: return .mint
        case .workbuddy: return .orange
        case .vibe: return .purple
        case .t3: return .cyan
        case .other: return .gray
        }
    }

    var symbol: String {
        switch self {
        case .claude: return "asterisk"
        case .codex: return "circle.circle"
        case .opencode: return "diamond"
        case .cursor: return "cursorarrow"
        case .antigravity: return "sparkle"
        case .grok: return "star"
        case .pi: return "p.circle"
        case .gentleShell: return "leaf"
        case .workbuddy: return "person.2"
        case .vibe: return "waveform"
        case .t3: return "square.stack.3d.up"
        case .other: return "cpu"
        }
    }
}
