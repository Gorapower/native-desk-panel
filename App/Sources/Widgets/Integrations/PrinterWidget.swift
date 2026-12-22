import DeskPanelKit
import SwiftUI

/// Klipper (`klipper`), OctoPrint (`octoprint`) and Bambu Lab (`bambu`) printers: progress, time left, layer and
/// temperatures, read by the computer. Read-only: the computer never sends a printer a command.
struct PrinterWidget: View {
    let context: WidgetContext
    let kind: PrinterKind
    @State private var feed: ServiceFeed<PrintersAnswer>
    @Environment(\.widgetSpace) private var space
    @ScaledMetric(relativeTo: .subheadline) private var unit: CGFloat = 1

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

    /// A printer line by line, so that a small card ends on a whole line and scrolls to the others.
    private struct Line: Identifiable {
        enum Kind { case name, time, note, info, temperatures }

        let id: String
        let kind: Kind
        let card: PrinterCard
    }

    private func lines(_ printers: [PrinterStatus], now: Date) -> [Line] {
        printers.enumerated().flatMap { index, printer in
            let card = PrinterCard(printer, kind: kind, now: now)
            var kinds: [Line.Kind] = [.name]
            if card.remaining != nil { kinds.append(.time) }
            if card.note != nil { kinds.append(.note) }
            if !info(card).isEmpty { kinds.append(.info) }
            if options.temps, !card.temperatures.isEmpty { kinds.append(.temperatures) }
            return kinds.map { Line(id: "\(index)/\($0)", kind: $0, card: card) }
        }
    }

    private func info(_ card: PrinterCard) -> String {
        [card.layer, options.file ? card.file : nil].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        ServiceCard(title: title, symbol: "printer.fill", tint: .teal, feed: feed) { answer in
            switch options.body(answer, kind: kind) {
            case let .message(text):
                WidgetMessage(text: text, symbol: "printer")
            case let .printers(printers):
                IntegrationTicking(seconds: 1) { now in
                    WidgetRows(data: lines(printers, now: now), spacing: 6, varies: true) { line in
                        lineView(line, showName: printers.count > 1 || options.printer == nil)
                            .padding(.top, line.kind == .name && !line.id.hasPrefix("0/") ? 8 : 0)
                    }
                }
            }
        }
    }

    private func mark(_ card: PrinterCard) -> StatusMark {
        switch card.tone {
        case .good: return StatusMark(tone: .good, symbolName: card.phase == .printing ? "play.circle.fill" : nil)
        case .busy: return StatusMark(tone: .busy)
        case .warning: return StatusMark(tone: .warning, symbolName: card.phase == .paused ? "pause.circle.fill" : nil)
        case .bad: return StatusMark(tone: .bad)
        case .off: return StatusMark(tone: .off)
        }
    }

    @ViewBuilder
    private func lineView(_ line: Line, showName: Bool) -> some View {
        let card = line.card
        let mark = mark(card)
        switch line.kind {
        case .name:
            VStack(alignment: .leading, spacing: 5) {
                let name = Text(card.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                let label = Text(card.label).font(showName ? .caption : .subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(showName ? .secondary : .primary).lineLimit(1)
                HStack(spacing: 6) {
                    mark
                    if !showName {
                        label
                    } else if space.size.width < 200 * unit {
                        VStack(alignment: .leading, spacing: 0) {
                            name
                            // "Printing · 42%" is cut in the narrowest card: the mark says printing, the number counts.
                            ViewThatFits(in: .horizontal) {
                                label
                                Text(card.label.components(separatedBy: " · ").last ?? card.label)
                                    .font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(card.name + ", " + card.label)
                    } else {
                        name
                        Spacer(minLength: 0)
                        label.layoutPriority(1)
                    }
                }
                if let progress = card.progress { MeterBar(fraction: progress, tint: mark.color) }
            }
            .accessibilityElement(children: .combine)
        case .time:
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    remaining(card)
                    Spacer(minLength: 8)
                    done(card)
                }
                VStack(alignment: .leading, spacing: 1) {
                    remaining(card)
                    done(card)
                }
            }
            .accessibilityElement(children: .combine)
        case .note:
            Text(card.note ?? "").font(.footnote).foregroundStyle(card.tone == .bad ? Color.red : Color.secondary).lineLimit(3)
        case .info:
            Text(info(card)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        case .temperatures:
            IntegrationFlow(spacing: 5) {
                ForEach(Array(card.temperatures.enumerated()), id: \.offset) { TemperatureChip(temperature: $0.element) }
            }
        }
    }

    private func remaining(_ card: PrinterCard) -> some View {
        Text(L("\(PrinterCard.duration(card.remaining ?? 0)) left")).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1)
    }

    @ViewBuilder
    private func done(_ card: PrinterCard) -> some View {
        if let done = card.doneAt {
            Text(L("done at \(doneText(done))")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        } else if card.phase == .paused {
            Text("Paused").font(.caption).foregroundStyle(.secondary)
        }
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

/// A nozzle's or the bed's temperature; the one in use is outlined.
private struct TemperatureChip: View {
    let temperature: PrinterCard.Temperature
    @Environment(\.panelLook) private var look

    var body: some View {
        HStack(spacing: 4) {
            if let color = Color(integrationHex: temperature.color) {
                Circle().fill(color).frame(width: 8, height: 8).overlay(Circle().strokeBorder(Color.secondary.opacity(0.4), lineWidth: 0.5))
            }
            Text(temperature.label).foregroundStyle(.secondary)
            Text(temperature.text).monospacedDigit()
        }
        .font(.caption.weight(temperature.active ? .semibold : .regular))
        .padding(.horizontal, 7)
        .padding(.vertical, 1.5)
        .background(Color(.tertiarySystemFill), in: Capsule())
        .overlay { if temperature.active { Capsule().strokeBorder(look.accentColor, lineWidth: 1.5) } }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}
