import DeskPanelKit
import SwiftUI

/// MQTT (`mqtt`): the computer's broker connection, the values its subscriptions push (from this host's push store)
/// and, when the widget allows it, the action buttons, toggles and sliders the computer offers this phone
/// (`config.mqttActions`). Ask-first actions need a second tap; every action is sent once to this widget's host.
struct MQTTWidget: View {
    let context: WidgetContext
    @State private var model: ServiceWidgetModel
    @State private var feed: ServiceFeed<MQTTStatus>
    @State private var armed = IntegrationArmedTaps()
    /// A slider value being dragged or waiting for Send, by action id.
    @State private var drafts: [String: Double] = [:]

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
        _feed = State(initialValue: ServiceFeed<MQTTStatus>.for(context.connection, path: MQTTStatus.path,
                                                                interval: { _ in MQTTStatus.interval }))
    }

    private var options: MQTTOptions { MQTTOptions(context.options) }
    private var title: String { DeckOptions(context.options).title ?? "MQTT" }
    private var push: PushValues? { context.session.push }

    var body: some View {
        IntegrationCard(title: title, symbol: "antenna.radiowaves.left.and.right", feed: feed, model: model) { status in
            IntegrationTicking(seconds: 15) { now in
                Text(PushFormat.ago(ms: status.lastMessageAt, now: now).map { L("Last message \($0)") } ?? "—")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        } content: { status in
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    IntegrationDot(color: color(status.tone))
                    Text(status.text).font(.caption).foregroundStyle(status.tone == .bad ? Color.red : Color.secondary).lineLimit(2)
                }
                .accessibilityElement(children: .combine)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        IntegrationTicking(seconds: 15) { now in
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(options.keys, id: \.self) { key in valueRow(key, now: now) }
                            }
                        }
                        let actions = options.actions(config: context.session.config?.config)
                        if !actions.isEmpty {
                            Divider()
                            ForEach(actions) { action in actionRow(action) }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .onAppear { model.feeds = [feed] }
    }

    private func color(_ tone: MQTTStatus.Tone) -> Color {
        switch tone {
        case .good: return IntegrationTone.good
        case .busy: return IntegrationTone.busy
        case .bad: return IntegrationTone.bad
        case .off: return IntegrationTone.off
        }
    }

    @ViewBuilder
    private func valueRow(_ key: String, now: Date) -> some View {
        if let item = push?.items[key] {
            let view = PushView(item: item)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(view.title ?? key).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 4)
                    if let ago = PushFormat.ago(ms: view.at, now: now) {
                        Text(ago).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                    }
                }
                Text(PushFormat.value(view.items.map(JSONValue.array) ?? view.value) + (view.unit.map { " " + $0 } ?? ""))
                    .font(.callout.weight(.semibold)).monospacedDigit().lineLimit(2).minimumScaleFactor(0.7)
                    .foregroundStyle(IntegrationColor.of(view.color) ?? view.shownLevel?.color ?? Color.primary)
            }
            .accessibilityElement(children: .combine)
        } else {
            HStack {
                Text(key).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("No data yet").font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }

    @ViewBuilder
    private func actionRow(_ action: MQTTActionDefinition) -> some View {
        switch action.kind {
        case .button, .toggle:
            let on = action.kind == .toggle ? MQTTState.isOn(action.stateKey.flatMap { push?.items[$0] }) : nil
            Button {
                guard armed.tap(action.id, askFirst: action.askFirst) else { return }
                Task { await send(action, value: nil) }
            } label: {
                HStack {
                    Text(action.name).font(.callout.weight(.medium)).lineLimit(1)
                    Spacer(minLength: 4)
                    if model.isBusy(action.id) {
                        ProgressView().controlSize(.small)
                    } else if armed.armed == action.id {
                        Text("Tap again to send").font(.caption2.weight(.semibold))
                    } else if action.kind == .toggle {
                        Text(on.map { $0 ? L("On") : L("Off") } ?? "—").font(.caption.weight(.semibold))
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(ServiceButtonStyle(tint: armed.armed == action.id ? .orange : .accentColor, selected: on == true))
            .disabled(model.isBusy(action.id))
            .accessibilityIdentifier("mqtt-action-\(action.id)")
        case .slider:
            let state = MQTTState.number(action.stateKey.flatMap { push?.items[$0] })
            let value = drafts[action.id] ?? state ?? action.min
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(action.name).font(.callout.weight(.medium)).lineLimit(1)
                    Spacer()
                    Text(action.format(value)).font(.callout).monospacedDigit()
                }
                Slider(value: Binding(get: { value }, set: { drafts[action.id] = action.snap($0) }),
                       in: action.min...max(action.top, action.min + action.step / 1000), step: action.step) { editing in
                    guard !editing, let draft = drafts[action.id] else { return }
                    if !action.askFirst {
                        Task { await send(action, value: draft) }
                    }
                }
                .disabled(model.isBusy(action.id))
                .accessibilityIdentifier("mqtt-slider-\(action.id)")
                if action.askFirst, let draft = drafts[action.id], draft != state {
                    Button {
                        Task { await send(action, value: draft) }
                    } label: {
                        Text(L("Send \(action.format(draft))")).font(.caption.weight(.semibold)).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ServiceButtonStyle(tint: .orange))
                    .disabled(model.isBusy(action.id))
                }
            }
        }
    }

    private func send(_ action: MQTTActionDefinition, value: Double?) async {
        let path = MQTTOptions.actionPath(action.id, widget: context.key, value: value.map(action.valueText))
        await model.perform(action.id, describe: MQTTOptions.describe) { client in try await client.action(path) }
        drafts[action.id] = nil
    }
}
