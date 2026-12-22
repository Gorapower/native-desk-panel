import DeskPanelKit
import SwiftUI
import UIKit

// Shared pieces of the agent-fed integration widgets (S9). Reads go through `ServiceFeed` (one per host and route,
// shared by that host's widgets) and commands through `ServiceWidgetModel` (S10), both bound to the widget's own host.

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
    var mark: StatusMark {
        switch self {
        case .ok: return StatusMark(tone: .good)
        case .warn: return StatusMark(tone: .warning)
        case .error: return StatusMark(tone: .bad)
        case .info: return StatusMark(tone: .info)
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

/// A caption over a picture, like a photo's title in Photos.
struct PictureCaption: View {
    let text: String
    var symbol: String?
    var fill = Color.black.opacity(0.5)

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.white)
        .lineLimit(1)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(fill, in: Capsule())
    }
}
