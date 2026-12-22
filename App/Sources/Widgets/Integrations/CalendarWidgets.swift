import DeskPanelKit
import SwiftUI

/// The host's calendar read (`/api/calendar`, every two minutes), shared by its Next up and Agenda widgets.
@MainActor
enum AgentCalendarFeed {
    static func of(_ connection: HostConnection) -> ServiceFeed<CalendarAnswer> {
        ServiceFeed<CalendarAnswer>.for(connection, path: CalendarAnswer.path, interval: { _ in CalendarAnswer.interval })
    }
}

/// Next up (`nextup`): the timed event on now (with its progress and what follows) or the next one, from the
/// computer's calendars.
struct NextUpWidget: View {
    let context: WidgetContext
    @State private var feed: ServiceFeed<CalendarAnswer>
    @Environment(\.panelLook) private var look

    init(context: WidgetContext) {
        self.context = context
        _feed = State(initialValue: AgentCalendarFeed.of(context.connection))
    }

    var body: some View {
        IntegrationTicking(seconds: 15) { now in
            ServiceCard(title: DeckOptions(context.options).title ?? L("Next up"), symbol: "calendar", tint: .red, feed: feed) { answer in
                if let when = pick(answer, now: now)?.when {
                    Text(when).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
            } content: { answer in
                if let pick = pick(answer, now: now) {
                    let color = Color(integrationHex: pick.event.color) ?? look.accentColor
                    VStack(alignment: .leading, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            ViewThatFits(in: .vertical) {
                                Text(pick.event.title).font(.title3.weight(.semibold)).lineLimit(2)
                                Text(pick.event.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            }
                            Text(pick.meta).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        .eventBar(color)
                        if let progress = pick.progress { MeterBar(fraction: progress, tint: color) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                } else {
                    WidgetMessage(text: CalendarText.empty(answer, none: L("No upcoming events.")), symbol: "calendar")
                }
            }
        }
    }

    private func pick(_ answer: CalendarAnswer, now: Date) -> NextUp? {
        NextUp.pick(answer, filter: CalendarFilter(context.options), now: now)
    }
}

private extension View {
    /// The bar in the calendar's color before an event, like in Calendar.
    func eventBar(_ color: Color) -> some View {
        padding(.leading, 11)
            .overlay(alignment: .leading) { Capsule().fill(color).frame(width: 4) }
    }
}

/// Agenda (`agenda`): the events of the next `days` days by day, all-day ones included, with the event on now
/// highlighted. In a short card, only the next event.
struct AgendaWidget: View {
    let context: WidgetContext
    @State private var feed: ServiceFeed<CalendarAnswer>

    init(context: WidgetContext) {
        self.context = context
        _feed = State(initialValue: AgentCalendarFeed.of(context.connection))
    }

    @Environment(\.panelLook) private var look
    private var showLocation: Bool { DeckOptions(context.options).bool("location") ?? true }

    private enum Row: Identifiable {
        case day(String), event(String, Agenda.Row)

        var id: String {
            switch self {
            case let .day(title): return title
            case let .event(id, _): return id
            }
        }
    }

    var body: some View {
        IntegrationTicking(seconds: 30) { now in
            ServiceCard(title: DeckOptions(context.options).title ?? L("Agenda"), symbol: "calendar", tint: .red, feed: feed) { answer in
                if !answer.errors.isEmpty {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .accessibilityLabel(answer.errors.joined(separator: ". "))
                }
            } content: { answer in
                let agenda = Agenda(answer, options: context.options, now: now)
                if agenda.isEmpty {
                    WidgetMessage(text: answer.updated == 0 && answer.events.isEmpty
                                  ? CalendarText.empty(answer, none: "") : agenda.emptyText, symbol: "calendar")
                } else if context.place.h <= 1 {
                    compact(agenda)
                } else {
                    let rows = agenda.days.flatMap { day in
                        [Row.day(day.title)] + day.rows.enumerated().map { Row.event("\(day.title)/\($0.offset)", $0.element) }
                    }
                    WidgetRows(data: rows, spacing: 7, varies: true) { row in
                        switch row {
                        case let .day(title):
                            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                                .padding(.top, row.id == rows.first?.id ? 0 : 5)
                        case let .event(_, event): rowView(event)
                        }
                    }
                }
            }
        }
    }

    private func color(_ row: Agenda.Row) -> Color { Color(integrationHex: row.event.color) ?? look.accentColor }

    private func compact(_ agenda: Agenda) -> some View {
        let rows = agenda.days.flatMap(\.rows)
        let row = rows.first(where: { $0.isNow }) ?? rows.first(where: { $0.trailing != nil }) ?? rows[0]
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                Text(row.event.title).font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Text(row.trailing ?? row.time).font(.caption).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(row.event.title).font(.footnote.weight(.semibold))
                Text(row.trailing ?? row.time).font(.caption).foregroundStyle(.secondary)
            }
            .minimumScaleFactor(0.8)
        }
        .lineLimit(1)
        .eventBar(color(row))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func rowView(_ row: Agenda.Row) -> some View {
        let location = showLocation ? row.event.location.map { " · " + $0 } ?? "" : ""
        return VStack(alignment: .leading, spacing: 4) {
            WidgetRow(title: row.event.title, titleLines: 2, detail: Text(row.time + location), note: row.trailing ?? "") { EmptyView() }
            if let progress = row.progress { MeterBar(fraction: progress, tint: color(row)) }
        }
        .eventBar(color(row))
        .padding(row.isNow ? 6 : 0)
        .background(row.isNow ? color(row).opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
