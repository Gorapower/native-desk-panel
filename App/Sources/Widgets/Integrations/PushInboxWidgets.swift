import DeskPanelKit
import SwiftUI

/// Pushed value (`push`): one key of this host's push store (values sent to the computer's webhook API), as a big
/// value, a gauge or a list. Updates as soon as the host's session applies a `push` event.
struct PushValueWidget: View {
    let context: WidgetContext
    @Environment(\.panelLook) private var look

    private var key: String { DeckOptions(context.options).string("key") ?? "" }
    private var optionTitle: String? { DeckOptions(context.options).title }

    var body: some View {
        IntegrationTicking(seconds: 15) { now in
            if let item = context.session.push?.items[key] {
                filled(PushView(item: item), now: now)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    WidgetHeader(title: optionTitle ?? (key.isEmpty ? L("Pushed value") : key), symbol: "arrow.down.circle")
                    WidgetMessage(text: L("No data yet. Send one with POST /api/push/\(key.isEmpty ? "<key>" : key)."),
                                symbol: "tray")
                }
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .accessibilityIdentifier("push-\(key)")
    }

    private func filled(_ v: PushView, now: Date) -> some View {
        let o = DeckOptions(context.options)
        let unit = v.unit ?? o.string("unit")
        let tint = IntegrationColor.of(v.color) ?? v.shownLevel?.color ?? look.accentColor
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let icon = v.icon, !icon.isEmpty, icon.unicodeScalars.first?.properties.isEmoji == true {
                    Text(icon).font(.caption)
                }
                WidgetHeader(title: optionTitle ?? v.title ?? key, symbol: "arrow.down.circle")
                Spacer(minLength: 4)
                if let ago = PushFormat.ago(ms: v.at, now: now) {
                    Text(ago).font(.caption2).foregroundStyle(.secondary)
                }
            }
            switch v.style(o.string("style")) {
            case .big:
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(PushFormat.value(v.value))
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .foregroundStyle(v.shownLevel != nil || v.color != nil ? tint : look.text)
                        .lineLimit(1).minimumScaleFactor(0.3)
                    if let unit { Text(unit).font(.title3).foregroundStyle(.secondary) }
                }
                if let sub = v.sub { Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                if let progress = v.progress { ProgressView(value: min(max(progress, 0), 1)).tint(tint) }
                Spacer(minLength: 0)
            case .gauge:
                let fraction = v.gaugeFraction(min: o.raw["min"]?.doubleValue, max: o.raw["max"]?.doubleValue) ?? 0
                ZStack {
                    Circle().trim(from: 0, to: 0.75).stroke(Color(.tertiarySystemFill), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(135))
                    Circle().trim(from: 0, to: 0.75 * fraction).stroke(tint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(135))
                    VStack(spacing: 0) {
                        Text(v.value.map { PushFormat.value($0) } ?? PushFormat.number(fraction * 100))
                            .font(.title2.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                        if let unit { Text(unit).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                .padding(6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let sub = v.sub { Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: .infinity) }
            case .list:
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(v.rows.enumerated()), id: \.offset) { _, row in
                            HStack {
                                if let label = row.label { Text(label).font(.callout).lineLimit(1) }
                                Spacer(minLength: 4)
                                Text(row.value + (row.label == nil ? "" : (unit.map { " " + $0 } ?? "")))
                                    .font(.callout.weight(.semibold)).monospacedDigit().lineLimit(1)
                                    .foregroundStyle(row.level?.color ?? Color.primary)
                            }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Notifications (`inbox`): the last 30 notifications this host sent this phone (its `notify` events, phone-local
/// in the host's store) and, for this session only, the last 30 of the computer's own (`source: "computer"`, never
/// stored). Clear empties this host's inbox on this phone only.
struct InboxWidget: View {
    let context: WidgetContext

    private var events: HostEvents { context.connection.events }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                WidgetHeader(title: DeckOptions(context.options).title ?? L("Notifications"), symbol: "bell")
                Spacer()
                if !events.inbox.isEmpty {
                    Button("Clear") { events.clearInbox() }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("inbox-clear")
                }
            }
            if events.inbox.isEmpty {
                WidgetMessage(text: L("Nothing yet. Send one with POST /api/notify."), symbol: "bell.slash")
            } else {
                IntegrationTicking(seconds: 60) { now in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(events.inbox.entries) { entry in row(entry, now: now) }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func row(_ entry: NotificationInbox.Entry, now: Date) -> some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(color(entry.shownLevel)).frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.title.isEmpty ? entry.text : entry.title).font(.callout.weight(.semibold)).lineLimit(2)
                    Spacer(minLength: 4)
                    Text(PushFormat.ago(seconds: now.timeIntervalSince(entry.at))).font(.caption2).foregroundStyle(.secondary)
                }
                if !entry.title.isEmpty, !entry.text.isEmpty {
                    Text(entry.text).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func color(_ level: PanelNotification.Level) -> Color {
        switch level {
        case .ok: return .green
        case .warn: return .orange
        case .error: return .red
        case .info: return .blue
        }
    }
}
