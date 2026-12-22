import DeskPanelKit
import SwiftUI

/// Pushed value (`push`): one key of this host's push store (values sent to the computer's webhook API), as a big
/// value, a gauge or a list. Updates as soon as the host's session applies a `push` event.
struct PushValueWidget: View {
    let context: WidgetContext
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space

    private var key: String { DeckOptions(context.options).string("key") ?? "" }
    private var optionTitle: String? { DeckOptions(context.options).title }

    var body: some View {
        IntegrationTicking(seconds: 15) { now in
            if let item = context.session.push?.items[key] {
                filled(PushView(item: item), now: now)
            } else {
                ControlCard(title: optionTitle ?? (key.isEmpty ? L("Pushed value") : key), symbol: "tray.and.arrow.down.fill", tint: .blue) {
                    WidgetMessage(text: L("No data yet. Send one with POST /api/push/\(key.isEmpty ? "<key>" : key)."), symbol: "tray")
                }
            }
        }
        .accessibilityIdentifier("push-\(key)")
    }

    @ViewBuilder
    private func filled(_ v: PushView, now: Date) -> some View {
        let o = DeckOptions(context.options)
        let unit = v.unit ?? o.string("unit") ?? ""
        let tint = IntegrationColor.of(v.color) ?? v.shownLevel?.mark.color ?? look.accentColor
        let emoji = v.icon.flatMap { $0.unicodeScalars.first?.properties.isEmoji == true ? $0 : nil }
        let title = [emoji, optionTitle ?? v.title ?? key].compactMap { $0 }.joined(separator: " ")
        if space.size.width < 100, space.size.height < 100 {
            // One cell: the value alone, or a list's first.
            let value = v.value == nil ? v.rows.first?.value ?? PushFormat.value(v.value) : PushFormat.value(v.value)
            FittedText(text: value + (unit.isEmpty ? "" : unit.count == 1 ? unit : " " + unit),
                       styles: [.title2, .title3, .subheadline, .footnote, .caption], singleLine: true)
                .foregroundStyle(v.shownLevel != nil || v.color != nil ? tint : look.text)
                .padding(5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel(title + ", " + value + " " + unit)
        } else {
            ControlCard(title: title, symbol: "tray.and.arrow.down.fill", tint: .blue, note: PushFormat.ago(ms: v.at, now: now) ?? "") {
                switch v.style(o.string("style")) {
                case .big: big(v, unit: unit, tint: tint)
                case .gauge: gauge(v, unit: unit, tint: tint, options: o)
                case .list: list(v, unit: unit)
                }
            }
        }
    }

    private func value(_ v: PushView, _ text: String, unit: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            if let level = v.shownLevel { level.mark }
            WidgetValue(value: text, unit: unit, style: .title)
                .foregroundStyle(v.shownLevel != nil || v.color != nil ? tint : look.text)
        }
    }

    private func big(_ v: PushView, unit: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: space.isCompact ? 2 : 6) {
            value(v, PushFormat.value(v.value), unit: unit, tint: tint)
            if let sub = v.sub { Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            if let progress = v.progress { MeterBar(fraction: progress, tint: tint) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// The ring with its value inside, or in a wide card beside it.
    private func gauge(_ v: PushView, unit: String, tint: Color, options: DeckOptions) -> some View {
        let fraction = v.gaugeFraction(min: options.raw["min"]?.doubleValue, max: options.raw["max"]?.doubleValue) ?? 0
        let text = v.value.map { PushFormat.value($0) } ?? PushFormat.number(fraction * 100)
        return Group {
            if space.isWide {
                HStack(spacing: 14) {
                    ring(fraction, tint: tint) { EmptyView() }.aspectRatio(1, contentMode: .fit)
                    VStack(alignment: .leading, spacing: 2) {
                        value(v, text, unit: unit, tint: tint)
                        if let sub = v.sub { Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                    }
                    Spacer(minLength: 0)
                }
            } else {
                VStack(spacing: 4) {
                    ring(fraction, tint: tint) {
                        Text(text + (unit.count == 1 ? unit : "")).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    }
                    let under = [unit.count > 1 ? unit : nil, v.sub].compactMap { $0 }.joined(separator: " · ")
                    if !under.isEmpty { Text(under).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func ring(_ fraction: Double, tint: Color, @ViewBuilder label: () -> some View) -> some View {
        let label = label()
        return Gauge(value: min(max(fraction, 0), 1)) { EmptyView() } currentValueLabel: { label }
            .gaugeStyle(RingGaugeStyle(tint: tint))
    }

    private func list(_ v: PushView, unit: String) -> some View {
        WidgetRows(data: IndexedRow.rows(v.rows), spacing: space.isCompact ? 2 : 6, scrolls: true) { item in
            let row = item.value
            HStack(spacing: 6) {
                if let level = row.level { level.mark.imageScale(space.isCompact ? .small : .medium) }
                if let label = row.label { Text(label).lineLimit(1) }
                Spacer(minLength: 4)
                Text(row.value + (row.label == nil || unit.isEmpty ? "" : " " + unit)).fontWeight(.semibold).monospacedDigit().lineLimit(1)
            }
            .font(space.isCompact ? .footnote : .subheadline)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Notifications (`inbox`): the last 30 notifications this host sent this phone (its `notify` events, phone-local
/// in the host's store) and, for this session only, the last 30 of the computer's own (`source: "computer"`, never
/// stored). Clear empties this host's inbox on this phone only.
struct InboxWidget: View {
    let context: WidgetContext

    private var events: HostEvents { context.connection.events }

    var body: some View {
        ControlCard(title: DeckOptions(context.options).title ?? L("Notifications"), symbol: "bell.badge.fill", tint: .red, keepsAccessory: true) {
            if !events.inbox.isEmpty {
                HeaderButton(title: L("Clear"), symbol: "xmark") { events.clearInbox() }.accessibilityIdentifier("inbox-clear")
            }
        } content: {
            if events.inbox.isEmpty {
                WidgetMessage(text: L("Nothing yet. Send one with POST /api/notify."), symbol: "bell.slash")
            } else {
                IntegrationTicking(seconds: 60) { now in
                    WidgetRows(data: events.inbox.entries, varies: true) { row($0, now: now) }.fillsRowCard()
                }
            }
        }
    }

    private func row(_ entry: NotificationInbox.Entry, now: Date) -> some View {
        let hasText = !entry.title.isEmpty && !entry.text.isEmpty
        return WidgetRow(title: entry.title.isEmpty ? entry.text : entry.title, titleLines: 2, detail: hasText ? Text(entry.text) : nil,
                         detailLines: 3, note: PushFormat.ago(seconds: now.timeIntervalSince(entry.at))) { mark(entry.shownLevel) }
    }

    private func mark(_ level: PanelNotification.Level) -> StatusMark {
        switch level {
        case .ok: return StatusMark(tone: .good)
        case .warn: return StatusMark(tone: .warning)
        case .error: return StatusMark(tone: .bad)
        case .info: return StatusMark(tone: .info)
        }
    }
}
