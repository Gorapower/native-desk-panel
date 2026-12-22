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
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space
    @ScaledMetric(relativeTo: .footnote) private var unit: CGFloat = 1

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
        _feed = State(initialValue: ServiceFeed<MQTTStatus>.for(context.connection, path: MQTTStatus.path,
                                                                interval: { _ in MQTTStatus.interval }))
    }

    private var options: MQTTOptions { MQTTOptions(context.options) }
    private var push: PushValues? { context.session.push }

    private enum Row: Identifiable {
        case status(MQTTStatus), value(String), action(MQTTActionDefinition)

        var id: String {
            switch self {
            case .status: return "status"
            case let .value(key): return "value/" + key
            case let .action(action): return "action/" + action.id
            }
        }
    }

    var body: some View {
        ServiceCard(title: DeckOptions(context.options).title ?? "MQTT", symbol: "antenna.radiowaves.left.and.right", tint: .purple,
                    feed: feed, model: model) { status in
            let rows = [Row.status(status)] + options.keys.map(Row.value) + options.actions(config: context.session.config?.config).map(Row.action)
            IntegrationTicking(seconds: 15) { now in
                WidgetRows(data: rows, varies: true) { row in
                    switch row {
                    case let .status(status): statusRow(status, now: now)
                    case let .value(key): valueRow(key, now: now)
                    case let .action(action): actionRow(action)
                    }
                }
            }
        }
        .onAppear { model.feeds = [feed] }
    }

    private func statusRow(_ status: MQTTStatus, now: Date) -> some View {
        let tone: StatusMark.Tone = {
            switch status.tone {
            case .good: return .good
            case .busy: return .busy
            case .bad: return .bad
            case .off: return .off
            }
        }()
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            StatusMark(tone: tone)
            // Only while messages come in: what is wrong needs the room.
            let ago = (tone == .good ? PushFormat.ago(ms: status.lastMessageAt, now: now) : nil).map { Text(" · " + (space.size.width < 150 ? $0 : L("Last message \($0)"))).foregroundStyle(.secondary) }
            (ago.map { Text(status.text) + $0 } ?? Text(status.text)).font(.caption).lineLimit(3)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func valueRow(_ key: String, now: Date) -> some View {
        if let item = push?.items[key] {
            let view = PushView(item: item)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(view.title ?? key)
                    Spacer(minLength: 4)
                    if let ago = PushFormat.ago(ms: view.at, now: now) { Text(ago) }
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 6) {
                    if let level = view.shownLevel { level.mark }
                    Text(PushFormat.value(view.items.map(JSONValue.array) ?? view.value) + (view.unit.map { " " + $0 } ?? ""))
                        .font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(2).minimumScaleFactor(0.8)
                        .foregroundStyle(IntegrationColor.of(view.color) ?? view.shownLevel?.mark.color ?? Color.primary)
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            WidgetRow(title: key, note: L("No data yet")) { EmptyView() }
        }
    }

    @ViewBuilder
    private func actionRow(_ action: MQTTActionDefinition) -> some View {
        let busy = model.isBusy(action.id)
        switch action.kind {
        case .button, .toggle:
            let on = action.kind == .toggle ? MQTTState.isOn(action.stateKey.flatMap { push?.items[$0] }) : nil
            let armed = armed.armed == action.id
            ControlButton(title: armed ? L("Tap again to send") : action.name,
                          detail: armed ? (space.size.width < 200 ? "" : action.name) : action.kind == .toggle ? on.map { $0 ? L("On") : L("Off") } ?? "—" : "",
                          symbol: action.kind == .toggle ? "power" : "paperplane.fill", tint: armed ? .orange : nil,
                          state: armed ? .armed : on.map { $0 ? .on : .off } ?? .action, isBusy: busy) {
                guard self.armed.tap(action.id, askFirst: action.askFirst) else { return }
                Task { await send(action, value: nil) }
            }
            .frame(height: (space.size.width < 150 ? 60 : 46) * unit)
            .accessibilityHint(armed ? action.name : "")
            .accessibilityIdentifier("mqtt-action-\(action.id)")
        case .slider:
            let state = MQTTState.number(action.stateKey.flatMap { push?.items[$0] })
            let value = drafts[action.id] ?? state ?? action.min
            SliderRow(title: action.name, value: action.format(value)) {} control: {
                Slider(value: Binding(get: { value }, set: { drafts[action.id] = action.snap($0) }),
                       in: action.min...max(action.top, action.min + action.step / 1000), step: action.step) { editing in
                    guard !editing, !action.askFirst, let draft = drafts[action.id] else { return }
                    Task { await send(action, value: draft) }
                }
                .tint(look.accentColor)
                .disabled(busy)
                .accessibilityLabel(action.name)
                .accessibilityIdentifier("mqtt-slider-\(action.id)")
            } trailing: {
                if action.askFirst, let draft = drafts[action.id], draft != state {
                    Button { Task { await send(action, value: draft) } } label: { Text("Send").padding(.horizontal, 6) }
                        .buttonStyle(CapsuleControlStyle(tint: .orange, minHeight: 28))
                        .fixedSize()
                        .disabled(busy)
                        .accessibilityLabel(L("Send \(action.format(draft))"))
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
