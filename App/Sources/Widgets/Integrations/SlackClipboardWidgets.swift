import DeskPanelKit
import SwiftUI

/// Slack (`slack`): unread mentions and direct messages, read by the computer (which holds the Slack token). The
/// refresh button asks the computer to read Slack now (`POST /api/slack/refresh`, once), then follows the list until
/// it changed.
struct SlackWidget: View {
    let context: WidgetContext
    @State private var model: ServiceWidgetModel
    @State private var feed: ServiceFeed<SlackAnswer>
    @State private var waitUntil: Date?

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
        _feed = State(initialValue: ServiceFeed<SlackAnswer>.for(context.connection, path: SlackAnswer.path,
                                                                 interval: { _ in SlackAnswer.interval }))
    }

    private var showText: Bool { DeckOptions(context.options).bool("text") == true }

    var body: some View {
        IntegrationCard(title: DeckOptions(context.options).title ?? "Slack", symbol: "number", feed: feed, model: model) { answer in
            if answer.enabled, answer.snapshot.checked != nil {
                HStack(spacing: 6) {
                    if answer.snapshot.updated != nil {
                        Text(answer.snapshot.countText).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    refreshButton
                }
            }
        } content: { answer in
            IntegrationTicking(seconds: 30) { now in
                switch SlackRules.body(answer) {
                case .loading:
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                case let .message(text):
                    WidgetMessage(text: text, symbol: "number")
                case let .list(snapshot):
                    VStack(alignment: .leading, spacing: 4) {
                        if let error = snapshot.error {
                            Text(L("Slack refresh failed; last update \(PushFormat.ago(ms: snapshot.updated, now: now) ?? "—"). \(error)"))
                                .font(.caption2).foregroundStyle(.orange).lineLimit(3)
                        }
                        if snapshot.items.isEmpty {
                            WidgetMessage(text: SlackRules.empty, symbol: "checkmark.circle")
                        } else {
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 6) {
                                    ForEach(Array(snapshot.items.enumerated()), id: \.offset) { _, message in
                                        row(message, snapshot: snapshot, now: now)
                                    }
                                }
                            }
                            .scrollBounceBehavior(.basedOnSize)
                        }
                    }
                }
            }
        }
        .onAppear { model.feeds = [feed] }
    }

    private var refreshButton: some View {
        let waiting = waitUntil.map { $0 > Date() } ?? false
        return Button {
            Task { await refresh() }
        } label: {
            if model.isBusy("refresh") {
                ProgressView().controlSize(.mini)
            } else {
                Image(systemName: "arrow.clockwise").font(.caption.weight(.semibold))
            }
        }
        .buttonStyle(.borderless)
        .disabled(model.isBusy("refresh") || waiting)
        .opacity(waiting ? 0.4 : 1)
        .accessibilityLabel("Refresh Slack")
        .accessibilityIdentifier("slack-refresh")
    }

    private func refresh() async {
        var answer: SlackRefresh?
        await model.perform("refresh") { client in
            let body = try await client.action(SlackAnswer.refreshPath)
            answer = try? JSONDecoder().decode(SlackRefresh.self, from: body)
        }
        guard let answer else { return }
        if answer.retryIn > 0 {
            waitUntil = Date().addingTimeInterval(TimeInterval(min(answer.retryIn, 60)))
            model.show(L("Slack was read moments ago; try again in \(answer.retryIn) s."))
        } else if !answer.accepted {
            model.show(L("The computer cannot read Slack now."), error: true)
        } else {
            // follow the list until the computer's attempt finished (30 s at most)
            for _ in 0..<15 {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                feed.refresh(after: 0)
                if feed.value?.snapshot.checked != answer.checked { break }
            }
        }
    }

    private func row(_ message: SlackMessage, snapshot: SlackSnapshot, now: Date) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: message.isDirect ? "envelope.fill" : "at")
                .font(.caption).foregroundStyle(.secondary).frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(message.sender).font(.callout.weight(.semibold)).lineLimit(1)
                    if let place = message.place {
                        Text(place).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(PushFormat.ago(ms: message.at, now: now) ?? "").font(.caption2).foregroundStyle(.secondary)
                }
                if let text = SlackRules.text(message, snapshot: snapshot, showText: showText, now: now) {
                    Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Clipboard history (`clipboard`, Windows): the last texts copied on the computer. Tap one to put it back on the
/// computer's clipboard (and paste it, when the widget says so); Clear empties the history. Each sent once.
struct ClipboardHistoryWidget: View {
    let context: WidgetContext
    @State private var model: ServiceWidgetModel
    @State private var feed: ServiceFeed<ClipboardAnswer>

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
        _feed = State(initialValue: ServiceFeed<ClipboardAnswer>.for(context.connection, path: ClipboardAnswer.path,
                                                                     interval: { _ in ClipboardAnswer.interval }))
    }

    private var pastes: Bool { DeckOptions(context.options).bool("paste") == true }

    var body: some View {
        IntegrationCard(title: DeckOptions(context.options).title ?? L("Clipboard"), symbol: "doc.on.clipboard",
                        feed: feed, model: model) { answer in
            if answer.recording, !answer.items.isEmpty {
                Button("Clear") {
                    Task { await model.perform("clear") { try await $0.action(ClipboardAnswer.clearPath) } }
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderless)
                .disabled(model.isBusy("clear"))
                .accessibilityIdentifier("clipboard-clear")
            }
        } content: { answer in
            switch answer.body {
            case let .message(text):
                WidgetMessage(text: text, symbol: "doc.on.clipboard")
            case let .list(items):
                IntegrationTicking(seconds: 30) { now in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(items) { item in row(item, now: now) }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
        }
        .onAppear { model.feeds = [feed] }
    }

    private func row(_ item: ClipboardItem, now: Date) -> some View {
        Button {
            Task {
                await model.perform("use-\(item.id)", done: pastes ? L("Pasted") : L("Copied on the computer")) { client in
                    try await client.action(ClipboardAnswer.usePath(item.id, widget: context.key))
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(item.line).font(.callout).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                if model.isBusy("use-\(item.id)") {
                    ProgressView().controlSize(.small)
                } else {
                    Text(PushFormat.duration(now.timeIntervalSince1970 - Double(item.at) / 1000))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(.tertiarySystemFill)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(pastes ? L("Pastes it on the computer") : L("Copies it on the computer"))
        .accessibilityIdentifier("clipboard-item-\(item.id)")
    }
}
