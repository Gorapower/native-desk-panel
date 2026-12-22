import DeskPanelKit
import SwiftUI
import UIKit

/// Shortcut grid (`shortcuts`): the computer's shortcut keys, all or `options.ids`, in `options.columns` columns.
struct ShortcutGridWidget: View {
    let context: WidgetContext
    @Environment(\.widgetSpace) private var space
    @State private var client: DeckClient

    init(context: WidgetContext) {
        self.context = context
        _client = State(initialValue: DeckClient(host: context.connection))
    }

    var body: some View {
        let all = ShortcutKeys.all(in: context.session.config?.config)
        let keys = ShortcutKeys.gridKeys(options: context.options, all: all)
        if keys.isEmpty {
            WidgetMessage(text: all.isEmpty ? L("Waiting for the computer's shortcuts.") : L("The chosen shortcuts are no longer on the computer."),
                          symbol: "square.grid.3x3")
                .widgetInsets()
        } else {
            let columns = ShortcutKeys.columns(options: context.options, keyCount: keys.count)
            let rows = Int((Double(keys.count) / Double(columns)).rounded(.up))
            GeometryReader { proxy in
                let spacing: CGFloat = 8
                let height = max(30, (proxy.size.height - spacing * CGFloat(rows - 1)) / CGFloat(rows))
                // scrolls when the rows do not fit at their smallest height
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columns), spacing: spacing) {
                        ForEach(keys) { key in
                            ShortcutKeyView(key: key, all: all, context: context, client: client)
                                .frame(height: height)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .padding(space.isCompact ? 8 : 12)
        }
    }
}

/// Big button (`button`): one shortcut filling the widget (`options.id`, `cover`, `showLabel`).
struct BigButtonWidget: View {
    let context: WidgetContext
    @State private var client: DeckClient

    init(context: WidgetContext) {
        self.context = context
        _client = State(initialValue: DeckClient(host: context.connection))
    }

    var body: some View {
        let all = ShortcutKeys.all(in: context.session.config?.config)
        if let key = ShortcutKeys.buttonKey(options: context.options, all: all) {
            ShortcutKeyView(key: key, all: all, context: context, client: client,
                            cover: context.options["cover"]?.boolValue == true,
                            showLabel: context.options["showLabel"]?.boolValue != false, big: true)
        } else {
            WidgetMessage(text: L("Pick a shortcut for this button on the computer."), symbol: "button.programmable")
                .widgetInsets()
                .widgetCard()
        }
    }
}

/// One shortcut key. A tap runs it; a key with a long-press target runs that after half a second instead. Shows
/// busy, done and failed, a toggle key's on/off state and the key a cycle key ran last.
struct ShortcutKeyView: View {
    let key: PanelShortcut
    let all: [PanelShortcut]
    let context: WidgetContext
    let client: DeckClient
    var cover = false
    var showLabel = true
    var big = false

    @Environment(\.panelLook) private var look
    @Environment(\.widgetAppearance) private var appearance
    @Environment(\.widgetSpace) private var space
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .footnote) private var unit: CGFloat = 1
    @State private var feedback: KeyFeedback = .idle
    @State private var icon: UIImage?
    @State private var iconKey = ""
    @State private var feedbackTask: Task<Void, Never>?

    private var face: PanelShortcut {
        ShortcutKeys.face(of: key, cycles: context.session.state?.cycles ?? [:], all: all)
    }

    private var isOn: Bool { ShortcutKeys.isOn(key, toggles: context.session.state?.toggles ?? [:]) }

    /// The key's own color; nil leaves it a plain tile.
    private var fill: Color? { face.rgb.map { Color(red: $0.red, green: $0.green, blue: $0.blue) } }

    private var isLit: Bool { !key.toggle || isOn }

    private var showsCover: Bool { cover && face.iconUpload && icon != nil }

    /// Readable on the key's color: white, or black on a light one. A dark key (off) is a light tint of its color.
    private var labelStyle: AnyShapeStyle {
        if showsCover { return AnyShapeStyle(.white) }
        guard isLit, let rgb = face.rgb else { return AnyShapeStyle(.primary) }
        return AnyShapeStyle(0.299 * rgb.red + 0.587 * rgb.green + 0.114 * rgb.blue > 0.72 ? Color.black : .white)
    }

    var body: some View {
        let face = face
        let shape = RoundedRectangle(cornerRadius: big ? look.cornerRadius(appearance) : 14, style: .continuous)
        GeometryReader { proxy in
            content(face: face, size: proxy.size)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .overlay(alignment: .topTrailing) { badge(size: proxy.size).padding(min(10, proxy.size.height * 0.1)) }
        }
        .foregroundStyle(labelStyle)
        .background { background(face: face) }
        .clipShape(shape)
        .overlay {
            if contrast == .increased || (key.toggle && !isOn) { shape.strokeBorder((fill ?? .secondary).opacity(0.6), lineWidth: 1) }
        }
        .contentShape(shape)
        .scaleEffect(feedback == .busy && !reduceMotion ? 0.97 : 1)
        .animation(.easeOut(duration: 0.15), value: feedback)
        .onTapGesture { run(.tap(id: key.id)) }
        .onLongPressGesture(minimumDuration: 0.5, maximumDistance: 12) {
            if key.hold { run(.hold(id: key.id)) } else { run(.tap(id: key.id)) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(face.spokenName)
        .accessibilityValue(accessibilityValue)
        .accessibilityAction { run(.tap(id: key.id)) }
        .accessibilityAction(named: L("Long press")) { if key.hold { run(.hold(id: key.id)) } }
        .accessibilityIdentifier("shortcut-\(key.id)")
        .task(id: "\(face.id)/\(face.iconRev.map(String.init) ?? "-")") { await loadIcon(face) }
    }

    private var accessibilityValue: String {
        var parts: [String] = []
        if key.toggle { parts.append(isOn ? L("On") : L("Off")) }
        switch feedback {
        case .busy: parts.append(L("Running"))
        case .done: parts.append(L("Done"))
        case let .failed(text): parts.append(text)
        case .idle: break
        }
        return parts.joined(separator: ", ")
    }

    @ViewBuilder private func background(face: PanelShortcut) -> some View {
        if showsCover, let icon {
            Image(uiImage: icon).resizable().scaledToFill()
                .overlay { LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .center, endPoint: .bottom) }
        } else {
            ZStack {
                if big { look.surface }
                (fill ?? Color(.tertiarySystemFill)).opacity(isLit || fill == nil ? 1 : 0.22)
            }
        }
    }

    /// Like a tile in Shortcuts: the icon at the top, the name at the bottom, both leading. A small key, or one with an
    /// icon size of its own, centers them.
    @ViewBuilder private func content(face: PanelShortcut, size: CGSize) -> some View {
        let label = showLabel ? face.label : ""
        let side = min(size.width, size.height)
        let icon = showsCover ? nil : iconView(face: face, side: side)
        if !label.isEmpty, face.iconSize == nil, size.width >= 84 * unit, size.height >= 72 * unit {
            VStack(alignment: .leading, spacing: 1) {
                icon
                Spacer(minLength: 2)
                Text(label)
                    .font(big && !space.isCompact ? .headline : .footnote.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if key.toggle { Text(isOn ? L("On") : L("Off")).font(.caption).opacity(0.8) }
            }
            .padding(big && !space.isCompact ? 16 : 11)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(spacing: max(2, side * 0.04)) {
                icon
                if !label.isEmpty {
                    Text(label)
                        .font(big && !space.isCompact ? .headline : .caption.weight(.semibold))
                        .lineLimit(size.height >= 64 * unit ? 2 : 1)
                        .minimumScaleFactor(0.7)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(5)
            .frame(maxHeight: .infinity, alignment: showsCover ? .bottom : .center)
        }
    }

    @ViewBuilder private func iconView(face: PanelShortcut, side: CGFloat) -> some View {
        let scale: CGFloat = {
            switch face.iconSize {
            case "m": return 0.42
            case "l": return 0.55
            case "max": return 0.75
            default: return side > 160 ? 0.26 : 0.34
            }
        }()
        if let icon {
            Image(uiImage: icon).resizable().scaledToFit()
                .frame(width: side * scale, height: side * scale)
        } else if !face.icon.isEmpty {
            // Artwork, sized with the key like a picture.
            Text(face.icon)
                .font(.system(size: max(12, side * scale * 0.8)))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }

    /// What the last tap did, or whether a toggle key too small for the word is on.
    @ViewBuilder private func badge(size: CGSize) -> some View {
        switch feedback {
        case .busy:
            ProgressView().controlSize(.small).tint(isLit && fill != nil ? .white : nil)
        case .done:
            Image(systemName: "checkmark.circle.fill").font(.body).foregroundStyle(.white, .green)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill").font(.body).foregroundStyle(.white, .red)
        case .idle:
            if key.toggle, size.width < 84 * unit || size.height < 72 * unit || face.iconSize != nil || !showLabel {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.caption)
            }
        }
    }

    private func run(_ run: ShortcutRun) {
        guard feedback != .busy else { return }
        if case .hold = run { DeckHaptics.heavy() } else { DeckHaptics.tap() }
        feedback = .busy
        feedbackTask?.cancel()
        Task {
            do {
                try await client.run(run)
                feedback = .done
            } catch let error as ShortcutRunError {
                feedback = .failed(error.message)
                DeckHaptics.failure()
            } catch {
                feedback = .failed(L("No answer."))
            }
            feedbackTask = Task {
                try? await Task.sleep(nanoseconds: UInt64(KeyFeedback.shownFor * 1_000_000_000))
                guard !Task.isCancelled else { return }
                feedback = .idle
            }
        }
    }

    private func loadIcon(_ face: PanelShortcut) async {
        let wanted = "\(face.id)/\(face.iconRev.map(String.init) ?? "-")"
        guard wanted != iconKey else { return }
        iconKey = wanted
        guard let rev = face.iconRev else { icon = nil; return }
        let cacheKey = "\(context.connection.id.rawValue)/\(wanted)"
        if let cached = ShortcutIconCache.images[cacheKey] { icon = cached; return }
        icon = nil
        if let data = await client.shortcutIcon(id: face.id, rev: rev), let image = UIImage(data: data) {
            ShortcutIconCache.images[cacheKey] = image
            if iconKey == wanted { icon = image }
        }
    }
}

/// Shortcut pictures already read, by host, shortcut and picture revision (a new revision is a new key).
@MainActor
enum ShortcutIconCache {
    static var images: [String: UIImage] = [:]
}
