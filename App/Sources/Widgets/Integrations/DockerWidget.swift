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

    var body: some View {
        ServiceCard(title: DeckOptions(context.options).title ?? "Docker", symbol: "shippingbox.fill", tint: .blue,
                    note: { options.count($0).map { L("\($0) running") } ?? "" }, feed: feed, model: model) { answer in
            switch options.body(answer) {
            case .loading:
                WidgetMessage(text: L("Loading…"), isLoading: true)
            case let .message(text):
                WidgetMessage(text: text, symbol: "shippingbox")
            case let .rows(rows):
                WidgetRows(data: rows, spacing: 6, varies: true) { row($0, control: answer.control) }
            }
        }
        .onAppear { model.feeds = [feed] }
    }

    private func tone(_ tone: DockerContainer.Tone) -> StatusMark.Tone {
        switch tone {
        case .good: return .good
        case .warning: return .warning
        case .bad: return .bad
        case .off: return .off
        }
    }

    private func row(_ container: DockerContainer, control: Bool) -> some View {
        let busy = model.isBusy(container.id)
        let isOpen = open == container.id && control
        return HStack(spacing: 8) {
            Button {
                guard control else {
                    model.show(DockerOptions.controlOff, error: true)
                    return
                }
                withAnimation(.snappy) { open = isOpen ? nil : container.id }
            } label: {
                WidgetRow(title: container.name, detail: container.detail.isEmpty ? nil : Text(container.detail),
                          note: isOpen ? "" : container.reading) {
                    if busy { ProgressView().controlSize(.small).frame(minWidth: 18) } else { StatusMark(tone: tone(container.tone)) }
                }
            }
            .buttonStyle(PressedStyle())
            .accessibilityHint(control ? L("Shows Start, Stop and Restart") : "")
            .accessibilityIdentifier("docker-row-\(container.name)")
            if isOpen {
                ForEach(container.actions, id: \.self) { action in
                    // 8 + 6 points apart: their touch areas meet and do not overlap.
                    SymbolButton(symbol: symbol(action), label: action.title, size: .small) {
                        Task {
                            await model.perform(container.id, done: "\(container.name): \(action.done)") { client in
                                try await client.action(action.path(container: container.id))
                            }
                            open = nil
                        }
                    }
                    .disabled(busy)
                    .accessibilityIdentifier("docker-\(action.rawValue)-\(container.name)")
                    .padding(.leading, 6)
                }
                .transition(.opacity)
            }
        }
    }

    private func symbol(_ action: DockerAction) -> String {
        switch action {
        case .start: return "play.fill"
        case .stop: return "stop.fill"
        case .restart: return "arrow.clockwise"
        }
    }
}
