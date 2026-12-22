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
            let pick = feed.value.flatMap { NextUp.pick($0, filter: CalendarFilter(context.options), now: now) }
            let accent = Color(integrationHex: pick?.event.color) ?? look.accentColor
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    WidgetHeader(title: DeckOptions(context.options).title ?? L("Next up"), symbol: "calendar")
                    Spacer()
                    if let pick { Text(pick.when).font(.caption.weight(.semibold)).foregroundStyle(accent).lineLimit(1) }
                }
                if let pick {
                    Spacer(minLength: 0)
                    Text(pick.event.title).font(.title3.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.7)
                    Text(pick.meta).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    if let progress = pick.progress { ProgressView(value: progress).tint(accent) }
                    Spacer(minLength: 0)
                } else if feed.value == nil, let error = feed.lastError {
                    WidgetMessage(text: error.message, symbol: "calendar")
                } else {
                    WidgetMessage(text: CalendarText.empty(feed.value, none: L("No upcoming events.")), symbol: "calendar")
                }
            }
            .padding(10)
            .overlay(alignment: .leading) {
                if pick?.isNow == true { Rectangle().fill(accent).frame(width: 3).padding(.vertical, 10) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .watching([feed])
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

    private var showLocation: Bool { DeckOptions(context.options).bool("location") ?? true }

    var body: some View {
        IntegrationTicking(seconds: 30) { now in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    WidgetHeader(title: DeckOptions(context.options).title ?? L("Agenda"), symbol: "calendar")
                    Spacer()
                    if feed.value?.errors.isEmpty == false {
                        Image(systemName: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                            .accessibilityLabel(feed.value?.errors.joined(separator: ". ") ?? "")
                    }
                }
                if let answer = feed.value {
                    let agenda = Agenda(answer, options: context.options, now: now)
                    if agenda.isEmpty {
                        WidgetMessage(text: answer.updated == 0 && answer.events.isEmpty
                                    ? CalendarText.empty(answer, none: "") : agenda.emptyText, symbol: "calendar")
                    } else if context.place.h <= 1 {
                        compact(agenda)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(agenda.days, id: \.title) { day in
                                    Text(day.title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                                    ForEach(Array(day.rows.enumerated()), id: \.offset) { _, row in rowView(row) }
                                }
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                    }
                } else if let error = feed.lastError {
                    WidgetMessage(text: error.message, symbol: "calendar")
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .watching([feed])
    }

    private func compact(_ agenda: Agenda) -> some View {
        let rows = agenda.days.flatMap(\.rows)
        let row = rows.first(where: { $0.isNow }) ?? rows.first(where: { $0.trailing != nil }) ?? rows[0]
        return HStack(spacing: 6) {
            Circle().fill(Color(integrationHex: row.event.color) ?? .accentColor).frame(width: 8, height: 8)
            Text(row.event.title).font(.callout.weight(.semibold)).lineLimit(1)
            Spacer(minLength: 4)
            Text(row.trailing ?? row.time).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private func rowView(_ row: Agenda.Row) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(Color(integrationHex: row.event.color) ?? .accentColor).frame(width: 8, height: 8)
            Text(row.time).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(minWidth: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.event.title + (showLocation ? row.event.location.map { " · " + $0 } ?? "" : ""))
                    .font(.callout.weight(row.isNow ? .semibold : .regular)).lineLimit(2)
                if let progress = row.progress {
                    ProgressView(value: progress).tint(Color(integrationHex: row.event.color) ?? .accentColor)
                }
            }
            Spacer(minLength: 4)
            if let trailing = row.trailing { Text(trailing).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
        }
        .padding(.vertical, row.isNow ? 3 : 0)
        .padding(.horizontal, row.isNow ? 4 : 0)
        .background(RoundedRectangle(cornerRadius: 6).fill(row.isNow ? Color.accentColor.opacity(0.12) : .clear))
        .accessibilityElement(children: .combine)
    }
}
