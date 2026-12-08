import DeskPanelKit
import SwiftUI

/// One widget on a page: its registered view, or the card that stands in for it.
struct WidgetView: View {
    let context: WidgetContext
    @Environment(\.panelLook) private var look

    var body: some View {
        Group {
            if let registration = WidgetRegistry.registration(for: context.widget.type) {
                if registration.bare {
                    registration.makeView(context)
                } else {
                    registration.makeView(context).widgetCard()
                }
            } else {
                StandInCard(context: context).widgetCard()
            }
        }
        .environment(\.widgetAppearance, look.widget(context.widget, on: context.page.id))
        .environment(\.widgetFill, look.fill(of: context.widget))
        .accessibilityIdentifier("widget-\(context.page.id)-\(context.widget.id)")
    }
}

extension View {
    /// The standard widget card: a rounded, filled tile the widget draws into, in the host's theme and the
    /// widget's appearance (corners, padding, fill, border, shadow, font).
    func widgetCard() -> some View {
        modifier(ThemedCard())
    }
}

enum WidgetMetrics {
    static let cornerRadius: CGFloat = 16
}

/// Shown for a widget that has no native view: a placeholder until its slice builds it, a note for a type iOS
/// cannot support, or a neutral card for a type this app does not know (a newer agent).
struct StandInCard: View {
    let context: WidgetContext

    private enum Kind { case placeholder, iosException, unknown }

    private var kind: Kind {
        guard let entry = context.catalogEntry else { return .unknown }
        return entry.status == .iosException ? .iosException : .placeholder
    }

    private var title: String { context.catalogEntry?.name ?? context.widget.type }

    private var caption: String {
        switch kind {
        case .placeholder: return "\(context.place.w)×\(context.place.h)"
        case .iosException: return L("Not available on iPhone and iPad")
        case .unknown: return L("Not supported yet")
        }
    }

    private var symbol: String {
        switch kind {
        case .unknown: return "questionmark.square.dashed"
        case .iosException: return "nosign"
        case .placeholder: return context.catalogEntry?.category.symbol ?? "square"
        }
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title2)
                Text(title).font(.headline).multilineTextAlignment(.center).lineLimit(2)
                Text(caption).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(2)
            }
            VStack(spacing: 2) {
                Image(systemName: symbol).font(.body)
                Text(title).font(.caption.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2)
            }
            Image(systemName: symbol).font(.caption)
        }
        .foregroundStyle(kind == .placeholder ? .primary : .secondary)
        .padding(6)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if kind != .placeholder {
                RoundedRectangle(cornerRadius: WidgetMetrics.cornerRadius, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(.tertiary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(title), \(caption)"))
    }
}

extension WidgetCategory {
    var symbol: String {
        switch self {
        case .webData: return "globe"
        case .time: return "clock"
        case .personal: return "person.crop.square"
        case .weatherSky: return "cloud.sun"
        case .computer: return "desktopcomputer"
        case .aiCode: return "sparkles"
        case .layout: return "square.grid.2x2"
        case .controlDeck: return "slider.horizontal.3"
        }
    }
}
