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
        ServiceCard(title: DeckOptions(context.options).title ?? "Slack", symbol: "number", tint: .purple, keepsAccessory: true,
                    note: { $0.enabled && $0.snapshot.checked != nil && $0.snapshot.updated != nil ? $0.snapshot.countText : "" },
                    feed: feed, model: model) { answer in
            if answer.enabled, answer.snapshot.checked != nil {
                let waiting = waitUntil.map { $0 > Date() } ?? false
                SymbolButton(symbol: "arrow.clockwise", label: L("Refresh Slack"), isBusy: model.isBusy("refresh"), size: .small) {
                    Task { await refresh() }
                }
                .disabled(waiting)
                .accessibilityIdentifier("slack-refresh")
            }
        } content: { answer in
            IntegrationTicking(seconds: 30) { now in
                switch SlackRules.body(answer) {
                case .loading:
                    WidgetMessage(text: L("Loading…"), isLoading: true)
                case let .message(text):
                    WidgetMessage(text: text, symbol: "number")
                case let .list(snapshot):
                    VStack(alignment: .leading, spacing: 6) {
                        if let error = snapshot.error {
                            ControlNote(text: L("Slack refresh failed; last update \(PushFormat.ago(ms: snapshot.updated, now: now) ?? "—"). \(error)"),
                                        isWarning: true)
                        }
                        if snapshot.items.isEmpty {
                            WidgetMessage(text: SlackRules.empty, symbol: "checkmark.circle")
                        } else {
                            WidgetRows(data: IndexedRow.rows(snapshot.items), spacing: 6, varies: true) { row($0.value, snapshot: snapshot, now: now) }.fillsRowCard()
                        }
                    }
                }
            }
        }
        .onAppear { model.feeds = [feed] }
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
        WidgetRow(title: message.sender, titleNote: message.place ?? "",
                  detail: SlackRules.text(message, snapshot: snapshot, showText: showText, now: now).map { Text($0) }, detailLines: 3,
                  note: PushFormat.ago(ms: message.at, now: now) ?? "") {
            Image(systemName: message.isDirect ? "envelope.fill" : "at").font(.footnote).foregroundStyle(.secondary).frame(minWidth: 18)
        }
    }
}

/// Clipboard history (`clipboard`, Windows): the last texts copied on the computer. Tap one to put it back on the
/// computer's clipboard (and paste it, when the widget says so); Clear empties the history. Each sent once.
struct ClipboardHistoryWidget: View {
    let context: WidgetContext
    @State private var model: ServiceWidgetModel
    @State private var feed: ServiceFeed<ClipboardAnswer>
    @Environment(\.panelLook) private var look

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
        _feed = State(initialValue: ServiceFeed<ClipboardAnswer>.for(context.connection, path: ClipboardAnswer.path,
                                                                     interval: { _ in ClipboardAnswer.interval }))
    }

    private var pastes: Bool { DeckOptions(context.options).bool("paste") == true }

    var body: some View {
        ServiceCard(title: DeckOptions(context.options).title ?? L("Clipboard"), symbol: "doc.on.clipboard.fill", tint: .indigo, keepsAccessory: true,
                    feed: feed, model: model) { answer in
            if answer.recording, !answer.items.isEmpty {
                HeaderButton(title: L("Clear"), symbol: "xmark") {
                    Task { await model.perform("clear") { try await $0.action(ClipboardAnswer.clearPath) } }
                }
                .disabled(model.isBusy("clear"))
                .accessibilityIdentifier("clipboard-clear")
            }
        } content: { answer in
            switch answer.body {
            case let .message(text):
                WidgetMessage(text: text, symbol: "doc.on.clipboard")
            case let .list(items):
                IntegrationTicking(seconds: 30) { now in
                    WidgetRows(data: items, spacing: 6, scrolls: true) { row($0, now: now) }.fillsRowCard()
                }
            }
        }
        .onAppear { model.feeds = [feed] }
    }

    private func row(_ item: ClipboardItem, now: Date) -> some View {
        let busy = model.isBusy("use-\(item.id)")
        return Button {
            Task {
                await model.perform("use-\(item.id)", done: pastes ? L("Pasted") : L("Copied on the computer")) { client in
                    try await client.action(ClipboardAnswer.usePath(item.id, widget: context.key))
                }
            }
        } label: {
            WidgetRow(title: item.line, note: PushFormat.duration(now.timeIntervalSince1970 - Double(item.at) / 1000)) {
                Group {
                    if busy {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: pastes ? "arrow.right.doc.on.clipboard" : "doc.on.doc").font(.footnote).foregroundStyle(look.accentColor)
                    }
                }
                .frame(minWidth: 18, minHeight: 32)
            }
        }
        .buttonStyle(PressedStyle())
        .disabled(busy)
        .accessibilityHint(pastes ? L("Pastes it on the computer") : L("Copies it on the computer"))
        .accessibilityIdentifier("clipboard-item-\(item.id)")
    }
}
