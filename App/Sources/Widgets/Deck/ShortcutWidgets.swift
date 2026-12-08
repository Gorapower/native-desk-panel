import DeskPanelKit
import SwiftUI
import UIKit

/// Shortcut grid (`shortcuts`): the computer's shortcut keys, all or `options.ids`, in `options.columns` columns.
struct ShortcutGridWidget: View {
    let context: WidgetContext
    @State private var client: DeckClient

    init(context: WidgetContext) {
        self.context = context
        _client = State(initialValue: DeckClient(host: context.connection))
    }

    var body: some View {
        let all = ShortcutKeys.all(in: context.session.config?.config)
        let keys = ShortcutKeys.gridKeys(options: context.options, all: all)
        if keys.isEmpty {
            DeckMessage(text: all.isEmpty ? L("Waiting for the computer's shortcuts.") : L("The chosen shortcuts are no longer on the computer."),
                        symbol: "square.grid.3x3")
                .padding(8)
        } else {
            let columns = ShortcutKeys.columns(options: context.options, keyCount: keys.count)
            let rows = Int((Double(keys.count) / Double(columns)).rounded(.up))
            GeometryReader { proxy in
                let spacing: CGFloat = 6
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
            .padding(8)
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
            DeckMessage(text: L("Pick a shortcut for this button on the computer."), symbol: "button.programmable")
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

    @State private var feedback: KeyFeedback = .idle
    @State private var icon: UIImage?
    @State private var iconKey = ""
    @State private var feedbackTask: Task<Void, Never>?

    private var face: PanelShortcut {
        ShortcutKeys.face(of: key, cycles: context.session.state?.cycles ?? [:], all: all)
    }

    private var isOn: Bool { ShortcutKeys.isOn(key, toggles: context.session.state?.toggles ?? [:]) }

    private var tint: Color {
        guard let rgb = face.rgb else { return Color(.systemGray) }
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    var body: some View {
        let face = face
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                background(face: face)
                VStack(spacing: max(2, side * 0.04)) {
                    if !(cover && face.iconUpload && icon != nil) {
                        iconView(face: face, side: side)
                    }
                    if showLabel && !face.label.isEmpty {
                        Text(face.label)
                            .font(big ? .headline : .caption.weight(.semibold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.35), radius: 1, y: 1)
                    }
                }
                .padding(4)
                overlay
                if key.toggle {
                    VStack {
                        HStack {
                            Spacer()
                            Circle().fill(isOn ? Color.green : Color.white.opacity(0.35))
                                .frame(width: max(6, side * 0.08), height: max(6, side * 0.08))
                                .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1))
                        }
                        Spacer()
                    }
                    .padding(max(4, side * 0.06))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .clipShape(RoundedRectangle(cornerRadius: big ? WidgetMetrics.cornerRadius : 12, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: big ? WidgetMetrics.cornerRadius : 12, style: .continuous))
        .scaleEffect(feedback == .busy ? 0.97 : 1)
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
        let lit = !key.toggle || isOn
        ZStack {
            Rectangle().fill(tint.gradient).opacity(lit ? 1 : 0.4)
            if cover, face.iconUpload, let icon {
                Image(uiImage: icon).resizable().scaledToFill()
                LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom)
            }
        }
    }

    @ViewBuilder private func iconView(face: PanelShortcut, side: CGFloat) -> some View {
        let scale: CGFloat = {
            switch face.iconSize {
            case "m": return 0.42
            case "l": return 0.55
            case "max": return 0.75
            default: return big ? 0.38 : 0.34
            }
        }()
        if let icon {
            Image(uiImage: icon).resizable().scaledToFit()
                .frame(width: side * scale, height: side * scale)
        } else {
            Text(face.icon.isEmpty ? "•" : face.icon)
                .font(.system(size: max(12, side * scale * 0.8)))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(.white)
        }
    }

    @ViewBuilder private var overlay: some View {
        switch feedback {
        case .busy:
            ProgressView().tint(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.2))
        case .done:
            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.white, .green)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(6)
        case .failed:
            Image(systemName: "xmark.octagon.fill").font(.title2).foregroundStyle(.white, .red)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(6)
        case .idle:
            EmptyView()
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
