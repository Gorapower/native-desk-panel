import DeskPanelKit
import SwiftUI

/// Docker and Podman (`docker`): the computer's containers with state, CPU and memory. Tap a row to open its
/// Start, Stop and Restart buttons when the computer allows it; each command goes once to this widget's host.
struct DockerWidget: View {
    let context: WidgetContext
    @State private var model: ServiceWidgetModel
    @State private var feed: ServiceFeed<DockerAnswer>
    @State private var open: String?

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: ServiceWidgetModel(connection: context.connection))
        _feed = State(initialValue: ServiceFeed<DockerAnswer>.for(context.connection, path: DockerOptions.path,
                                                                  interval: { _ in DockerOptions.interval }))
    }

    private var options: DockerOptions { DockerOptions(context.options) }
    private var title: String { DeckOptions(context.options).title ?? "Docker" }

    var body: some View {
        IntegrationCard(title: title, symbol: "shippingbox", feed: feed, model: model) { answer in
            if let count = options.count(answer) {
                Text(L("\(count) running")).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            }
        } content: { answer in
            Group {
                switch options.body(answer) {
                case .loading:
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                case let .message(text):
                    WidgetMessage(text: text, symbol: "shippingbox")
                case let .rows(rows):
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(rows) { container in
                                row(container, control: answer.control)
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
        }
        .onAppear { model.feeds = [feed] }
    }

    private func color(_ tone: DockerContainer.Tone) -> Color {
        switch tone {
        case .good: return IntegrationTone.good
        case .warning: return IntegrationTone.warning
        case .bad: return IntegrationTone.bad
        case .off: return IntegrationTone.off
        }
    }

    @ViewBuilder
    private func row(_ container: DockerContainer, control: Bool) -> some View {
        let busy = model.isBusy(container.id)
        VStack(alignment: .leading, spacing: 4) {
            Button {
                guard control else {
                    model.show(DockerOptions.controlOff, error: true)
                    return
                }
                withAnimation(.snappy) { open = open == container.id ? nil : container.id }
            } label: {
                HStack(spacing: 8) {
                    IntegrationDot(color: color(container.tone))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(container.name).font(.callout.weight(.medium)).lineLimit(1)
                            .foregroundStyle(container.isRunning ? Color.primary : Color.secondary)
                        if !container.detail.isEmpty {
                            Text(container.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    if busy {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(container.reading).font(.caption).foregroundStyle(.secondary).lineLimit(1).monospacedDigit()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(control ? L("Shows Start, Stop and Restart") : "")
            .accessibilityIdentifier("docker-row-\(container.name)")
            if open == container.id, control {
                HStack(spacing: 6) {
                    ForEach(container.actions, id: \.self) { action in
                        Button {
                            Task {
                                await model.perform(container.id, done: "\(container.name): \(action.done)") { client in
                                    try await client.action(action.path(container: container.id))
                                }
                                open = nil
                            }
                        } label: {
                            Label(action.title, systemImage: symbol(action)).font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ServiceButtonStyle(tint: action == .stop ? .red : action == .start ? .green : .accentColor))
                        .disabled(busy)
                        .accessibilityIdentifier("docker-\(action.rawValue)-\(container.name)")
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(.vertical, 2)
    }

    private func symbol(_ action: DockerAction) -> String {
        switch action {
        case .start: return "play.fill"
        case .stop: return "stop.fill"
        case .restart: return "arrow.clockwise"
        }
    }
}
