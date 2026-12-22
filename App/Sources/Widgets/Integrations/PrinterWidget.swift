import DeskPanelKit
import SwiftUI

/// Klipper (`klipper`), OctoPrint (`octoprint`) and Bambu Lab (`bambu`) printers: progress, time left, layer and
/// temperatures, read by the computer. Read-only: the computer never sends a printer a command.
struct PrinterWidget: View {
    let context: WidgetContext
    let kind: PrinterKind
    @State private var feed: ServiceFeed<PrintersAnswer>

    init(context: WidgetContext, kind: PrinterKind) {
        self.context = context
        self.kind = kind
        _feed = State(initialValue: ServiceFeed<PrintersAnswer>.for(context.connection, path: kind.path,
                                                                    interval: { _ in kind.interval }))
    }

    private var options: PrinterOptions { PrinterOptions(context.options) }

    private var title: String {
        DeckOptions(context.options).title ?? context.catalogEntry?.name ?? L("Printer")
    }

    var body: some View {
        IntegrationCard(title: title, symbol: "printer.dotmatrix", feed: feed) { _ in
            if feed.lastError != nil, feed.value != nil {
                Text("Could not refresh").font(.caption2).foregroundStyle(.orange)
            }
        } content: { answer in
            switch options.body(answer, kind: kind) {
            case let .message(text):
                WidgetMessage(text: text, symbol: "printer.dotmatrix")
            case let .printers(printers):
                IntegrationTicking(seconds: 1) { now in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(printers.enumerated()), id: \.offset) { _, printer in
                                card(PrinterCard(printer, kind: kind, now: now), showName: printers.count > 1 || options.printer == nil)
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
        }
    }

    private func color(_ tone: PrinterCard.Tone) -> Color {
        switch tone {
        case .good: return IntegrationTone.good
        case .busy: return IntegrationTone.busy
        case .warning: return IntegrationTone.warning
        case .bad: return IntegrationTone.bad
        case .off: return IntegrationTone.off
        }
    }

    private func card(_ card: PrinterCard, showName: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                IntegrationDot(color: color(card.tone))
                if showName { Text(card.name).font(.callout.weight(.semibold)).lineLimit(1) }
                Spacer(minLength: 4)
                Text(card.label).font(.caption.weight(.semibold)).foregroundStyle(color(card.tone)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
            }
            if let progress = card.progress {
                ProgressView(value: progress).tint(color(card.tone))
            }
            if let remaining = card.remaining {
                HStack {
                    Text(L("\(PrinterCard.duration(remaining)) left")).font(.callout.weight(.medium)).monospacedDigit()
                    Spacer()
                    if let done = card.doneAt {
                        Text(L("done at \(doneText(done))")).font(.caption).foregroundStyle(.secondary)
                    } else if card.phase == .paused {
                        Text("Paused").font(.caption).foregroundStyle(.orange)
                    }
                }
            }
            if let note = card.note {
                Text(note).font(.caption).foregroundStyle(card.tone == .bad ? Color.red : Color.secondary).lineLimit(3)
            }
            let info = [card.layer, options.file ? card.file : nil].compactMap { $0 }
            if !info.isEmpty {
                Text(info.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if options.temps, !card.temperatures.isEmpty {
                FlowTemperatures(temperatures: card.temperatures)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func doneText(_ date: Date) -> String {
        let time = CalendarText.time(date)
        guard !Calendar.current.isDateInToday(date) else { return time }
        let f = DateFormatter()
        f.locale = Localization.locale
        f.setLocalizedDateFormatFromTemplate("EEE")
        return f.string(from: date) + " " + time
    }
}

private struct FlowTemperatures: View {
    let temperatures: [PrinterCard.Temperature]

    var body: some View {
        IntegrationFlow(spacing: 6) {
            ForEach(Array(temperatures.enumerated()), id: \.offset) { chip($0.element) }
        }
    }

    private func chip(_ t: PrinterCard.Temperature) -> some View {
        HStack(spacing: 3) {
            if let color = Color(integrationHex: t.color) {
                Circle().fill(color).frame(width: 8, height: 8).overlay(Circle().strokeBorder(Color.secondary.opacity(0.4), lineWidth: 0.5))
            }
            Text(t.label).foregroundStyle(.secondary)
            Text(t.text).monospacedDigit()
        }
        .font(.caption2.weight(t.active ? .bold : .regular))
        .padding(.horizontal, 5).padding(.vertical, 2)
        .background(Capsule().fill(t.active ? Color.accentColor.opacity(0.18) : Color(.tertiarySystemFill)))
        .fixedSize()
    }
}
