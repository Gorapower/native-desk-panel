import DeskPanelKit
import SwiftUI
import UIKit

// Shared pieces of the agent-fed integration widgets (S9). Reads go through `ServiceFeed` (one per host and route,
// shared by that host's widgets) and commands through `ServiceWidgetModel` (S10), both bound to the widget's own host.

/// A small status dot.
struct IntegrationDot: View {
    let color: Color
    var size: CGFloat = 8

    var body: some View {
        Circle().fill(color).frame(width: size, height: size).accessibilityHidden(true)
    }
}

enum IntegrationTone {
    static let good = Color.green
    static let busy = Color.blue
    static let warning = Color.orange
    static let bad = Color.red
    static let off = Color.gray
}

extension Color {
    /// `#rrggbb` or `#rgb`; nil when it is not one.
    init?(integrationHex: String?) {
        guard var text = integrationHex?.trimmingCharacters(in: .whitespaces), text.hasPrefix("#") else { return nil }
        text.removeFirst()
        if text.count == 3 { text = text.map { "\($0)\($0)" }.joined() }
        guard text.count == 6 || text.count == 8, let value = UInt64(text.prefix(6), radix: 16) else { return nil }
        self.init(.sRGB, red: Double((value >> 16) & 0xff) / 255, green: Double((value >> 8) & 0xff) / 255,
                  blue: Double(value & 0xff) / 255, opacity: 1)
    }
}

extension PushView.Level {
    var color: Color {
        switch self {
        case .ok: return .green
        case .warn: return .orange
        case .error: return .red
        case .info: return .blue
        }
    }
}

/// A named color the push API may send (`green`, `#22c55e`…).
enum IntegrationColor {
    static func of(_ text: String?) -> Color? {
        if let hex = Color(integrationHex: text) { return hex }
        switch text?.lowercased() {
        case "green", "ok": return .green
        case "red", "error": return .red
        case "orange", "warn", "warning": return .orange
        case "yellow": return .yellow
        case "blue", "info": return .blue
        case "purple": return .purple
        case "gray", "grey": return .gray
        default: return nil
        }
    }
}

/// A header row: the title with a symbol, and a trailing note.
struct IntegrationHeader<Trailing: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 6) {
            if !title.isEmpty { WidgetHeader(title: title, symbol: symbol) }
            Spacer(minLength: 4)
            trailing()
        }
    }
}

extension IntegrationHeader where Trailing == EmptyView {
    init(title: String, symbol: String) {
        self.init(title: title, symbol: symbol) { EmptyView() }
    }
}

/// A one-shot command button that asks for a second tap within four seconds before it sends ("Tap again to …").
@MainActor
@Observable
final class IntegrationArmedTaps {
    private(set) var armed: String?
    @ObservationIgnored private var task: Task<Void, Never>?

    /// True when this tap should send now; false when it only armed `key`.
    func tap(_ key: String, askFirst: Bool) -> Bool {
        guard askFirst else { return true }
        if armed == key {
            disarm()
            return true
        }
        armed = key
        DeckHaptics.tap()
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.armed = nil
        }
        return false
    }

    func disarm() {
        task?.cancel()
        armed = nil
    }
}

/// Runs `refresh` every `seconds` while the view shows, for text that counts on its own ("5 min ago").
struct IntegrationTicking<Content: View>: View {
    var seconds: TimeInterval = 1
    @ViewBuilder let content: (Date) -> Content
    @Environment(\.panelLook) private var look

    var body: some View {
        TimelineView(.periodic(from: .now, by: max(seconds, look.refreshInterval))) { timeline in
            content(timeline.date)
        }
    }
}

/// A loader for one picture from the host (`/api/steam/avatar`, `/api/steam/cover`), shared per host.
struct IntegrationPicture<Placeholder: View>: View {
    let connection: HostConnection
    let path: String?
    var fill = true
    @ViewBuilder let placeholder: () -> Placeholder

    var body: some View {
        if let path, let image = AgentImageCache.of(connection).image(path) {
            Image(uiImage: image).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
        } else {
            placeholder()
        }
    }
}

/// The frame of an integration widget: the title with a trailing note (counts, last update), the feed's value or
/// why there is none, and the status line of the last command. Watches its feeds while on screen.
struct IntegrationCard<Value: Decodable & Sendable, Trailing: View, Content: View>: View {
    let title: String
    let symbol: String
    let feed: ServiceFeed<Value>
    var model: ServiceWidgetModel?
    var also: [ServiceWatchable] = []
    /// Drawn while the feed has no value (not read yet, or unreachable), instead of the spinner or the error: what
    /// the widget can show without the computer's answer (the Game library's own games).
    var fallback: Value?
    @ViewBuilder var trailing: (Value) -> Trailing
    @ViewBuilder let content: (Value) -> Content

    var body: some View {
        let shown = feed.lastError == .notAllowed ? nil : feed.value ?? fallback
        VStack(alignment: .leading, spacing: 6) {
            IntegrationHeader(title: title, symbol: symbol) {
                if let shown { trailing(shown) }
            }
            Group {
                if let shown {
                    content(shown)
                } else if let error = feed.lastError {
                    WidgetMessage(text: error.message, symbol: error == .notAllowed ? "lock" : "wifi.exclamationmark")
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .opacity(feed.lastError != nil && feed.value != nil ? 0.55 : 1)
            ServiceStatusLine(model: model)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        .watching([feed] + also)
    }
}

extension IntegrationCard where Trailing == EmptyView {
    init(title: String, symbol: String, feed: ServiceFeed<Value>, model: ServiceWidgetModel? = nil,
         also: [ServiceWatchable] = [], @ViewBuilder content: @escaping (Value) -> Content) {
        self.init(title: title, symbol: symbol, feed: feed, model: model, also: also, trailing: { _ in EmptyView() },
                  content: content)
    }
}

/// Lays its children out in rows, wrapping to the next row when one does not fit (temperature chips).
struct IntegrationFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: min(width, proposal.width ?? width), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let next = row.items.isEmpty ? size.width : row.width + spacing + size.width
            if !row.items.isEmpty, next > width {
                rows.append(row)
                row = Row()
            }
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append(index)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}

/// The button look of the container and MQTT controls.
struct ServiceButtonStyle: ButtonStyle {
    var tint: Color = .accentColor
    var selected = false
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(prominent || selected ? Color.white : Color.primary)
            .background(background(configuration.isPressed), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                if selected && !prominent {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(tint, lineWidth: 2)
                }
            }
            .modifier(DimsWhenDisabled())
    }

    private func background(_ pressed: Bool) -> Color {
        if prominent || selected { return tint.opacity(pressed ? 0.75 : 1) }
        return Color(.tertiarySystemFill).opacity(pressed ? 1 : 0.7)
    }
}

private struct DimsWhenDisabled: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View { content.opacity(isEnabled ? 1 : 0.45) }
}
