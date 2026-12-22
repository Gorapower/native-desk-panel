import DeskPanelKit
import SwiftUI

/// Volume (`volume`): the computer's master volume as a bar to drag (vertical in a tall tile), with mute, down and
/// up. Each change is one `POST /api/volume` to this widget's host; a drag sends while it moves (at most every
/// 150 ms) and once more where it ends.
struct VolumeWidget: View {
    let context: WidgetContext
    @State private var feed: MediaFeed
    @State private var drag: Double?
    @State private var lastSent: (level: Int, at: TimeInterval)?
    /// Counts taps and holds; `gestureSent` is the last level sent, with the gesture that sent it.
    @State private var gesture = 0
    @State private var holding = false
    /// True while a hold drags; SwiftUI resets it also when the hold is cancelled (when `onEnded` never comes).
    @GestureState private var holdActive = false
    @State private var gestureSent: (gesture: Int, level: Int)?
    @State private var pending: Task<Void, Never>?
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space

    init(context: WidgetContext) {
        self.context = context
        _feed = State(initialValue: MediaFeed(connection: context.connection))
    }

    var body: some View {
        let level = feed.level(perApp: false)
        let usable = level?.canControl == true
        let muted = level?.muted == true
        // vertical only when there is room for the title, the readout and three buttons beside the bar
        let vertical = space.size.height > space.size.width * 1.15 && space.size.height >= 200
        VStack(alignment: .leading, spacing: space.isCompact ? 5 : 12) {
            let symbol = muted ? "speaker.slash.fill" : "speaker.wave.2.fill"
            if space.size.width < 150, !vertical {
                // The symbol says what it is; the line has room for the level.
                HStack(spacing: 6) {
                    Image(systemName: symbol).foregroundStyle(look.accentColor).accessibilityHidden(true)
                    value(level, style: .footnote)
                }
                .font(.footnote)
            } else {
                WidgetHeader(title: L("Volume"), symbol: symbol, tint: look.accentColor) {
                    if space.isCompact, !vertical { value(level, style: .footnote).fixedSize() }
                }
            }
            if vertical {
                HStack(spacing: 14) {
                    bar(level, vertical: true).frame(maxWidth: 96)
                    VStack(spacing: 8) {
                        value(level, style: .title2)
                        Spacer(minLength: 0)
                        buttons(usable: usable, muted: muted, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                if !space.isCompact { value(level, style: .title) }
                bar(level, vertical: false).frame(maxHeight: 56)
                if !space.isCompact { Spacer(minLength: 0) }
                buttons(usable: usable, muted: muted, vertical: false)
            }
            MediaStatusLine(feed: feed)
        }
        .opacity(usable ? 1 : 0.55)
        .widgetInsets()
        // on the widget's root: the bar is replaced when the tile switches layout, and this must still see the reset
        .onChange(of: holdActive) { _, active in
            guard !active else { return }
            let mine = gesture
            DispatchQueue.main.async {
                // `onEnded` (a release) runs before this; still holding means the hold was cancelled: drop its
                // preview and send nothing more
                guard holding else { return }
                holding = false
                if gesture == mine { drag = nil }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("volume-widget")
    }

    private func value(_ level: AudioLevel?, style: Font.TextStyle) -> some View {
        Text(level.map { $0.muted && drag == nil ? L("Muted") : "\(Int((drag ?? Double($0.volume)).rounded()))%" } ?? L("n/a"))
            .font(.system(style, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(level?.muted == true ? .secondary : .primary)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .accessibilityIdentifier("volume-value")
    }

    private func bar(_ level: AudioLevel?, vertical: Bool) -> some View {
        let shown = (drag ?? Double(level?.volume ?? 0)) / 100
        return GeometryReader { geo in
            ZStack(alignment: vertical ? .bottom : .leading) {
                Color(.tertiarySystemFill)
                Rectangle()
                    .fill(level?.muted == true ? AnyShapeStyle(.tertiary) : AnyShapeStyle(look.accentColor))
                    .frame(width: vertical ? nil : geo.size.width * shown, height: vertical ? geo.size.height * shown : nil)
            }
            .clipShape(RoundedRectangle(cornerRadius: min(18, min(geo.size.width, geo.size.height) / 2), style: .continuous))
            .contentShape(Rectangle())
            // a quick swipe turns the page: a tap sets the level, and the bar follows the finger only after a short
            // hold (so a page swipe that crosses the bar never changes the volume)
            .gesture(SimultaneousGesture(
                SpatialTapGesture().onEnded { tap in
                    guard level?.canControl == true else { return }
                    let v = levelAt(tap.location, size: geo.size, vertical: vertical)
                    drag = Double(v)
                    gesture += 1
                    finish(v)
                },
                LongPressGesture(minimumDuration: 0.25)
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .updating($holdActive) { value, active, _ in
                        if case .second(true, _?) = value { active = true }
                    }
                    .onChanged { value in
                        guard level?.canControl == true, case let .second(true, g?) = value else { return }
                        let v = levelAt(g.location, size: geo.size, vertical: vertical)
                        if !holding { holding = true; MediaHaptics.tap(); gesture += 1 } // a new hold, its own number
                        drag = Double(v)
                        sendWhileMoving(v)
                    }
                    .onEnded { _ in
                        holding = false
                        guard let v = drag else { return }
                        finish(Int(v))
                    }
            ))
        }
        .accessibilityElement()
        .accessibilityLabel("Volume")
        .accessibilityValue(level.map { L("\($0.volume) percent") } ?? L("unavailable"))
        .accessibilityAdjustableAction { direction in
            Task { await feed.send(.volume(direction == .increment ? .up : .down, perApp: false), key: "step") }
        }
        .accessibilityIdentifier("volume-bar")
    }

    private func levelAt(_ point: CGPoint, size: CGSize, vertical: Bool) -> Int {
        let f = vertical ? 1 - point.y / max(1, size.height) : point.x / max(1, size.width)
        return Int((min(1, max(0, f)) * 100).rounded())
    }

    /// The level where the finger lifted: sent after any level still on its way, unless this same gesture already
    /// sent it while moving.
    private func finish(_ final: Int) {
        let mine = gesture
        enqueue {
            if gestureSent?.gesture != mine || gestureSent?.level != final { await send(final, gesture: mine) }
            if gesture == mine { drag = nil }
        }
    }

    /// Every level goes through one queue: one write at a time, in order, none dropped as busy.
    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = pending
        pending = Task {
            await previous?.value
            await work()
        }
    }

    /// At most one level every 150 ms while the finger moves; the last one waits for the release.
    private func sendWhileMoving(_ level: Int) {
        let now = MediaFeed.now
        guard (lastSent.map { now - $0.at >= 0.15 } ?? true), !feed.isBusy("level") else { return }
        let mine = gesture
        lastSent = (level, now)
        enqueue { await send(level, gesture: mine) }
    }

    private func send(_ level: Int, gesture: Int) async {
        lastSent = (level, MediaFeed.now)
        gestureSent = (gesture, level)
        await feed.send(.setVolume(level: level, perApp: false), key: "level")
    }

    private func buttons(usable: Bool, muted: Bool, vertical: Bool) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: space.isCompact ? 4 : 8))
        return layout {
            step(.mute, symbol: muted ? "speaker.slash.fill" : "speaker.fill", label: muted ? L("Unmute") : L("Mute"), usable: usable)
            step(.down, symbol: "minus", label: L("Volume down"), usable: usable)
            step(.up, symbol: "plus", label: L("Volume up"), usable: usable)
        }
    }

    private func step(_ op: MediaCommand.VolumeOp, symbol: String, label: String, usable: Bool) -> some View {
        Button {
            Task { await feed.send(.volume(op, perApp: false), key: op.rawValue) }
        } label: {
            Image(systemName: symbol)
        }
        .font(space.isCompact ? .footnote : .body)
        .dynamicTypeSize(...DynamicTypeSize.xLarge) // symbols only: larger ones would push the card out of its cells
        .buttonStyle(CapsuleControlStyle(tint: .secondary, minHeight: space.isCompact ? 26 : 40))
        .frame(maxHeight: space.isCompact ? 32 : 44)
        .disabled(!usable || feed.isBusy(op.rawValue))
        .accessibilityLabel(label)
        .accessibilityIdentifier("volume-\(op.rawValue)")
    }
}
