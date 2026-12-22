import DeskPanelKit
import SwiftUI

/// A Smart Stack (`stack`): its cards in one slot, one shown at a time. Cards turn every `interval` seconds while the
/// stack is on screen, a vertical swipe turns them by hand (sideways still turns the page), the dots pick one, and
/// the pause button or a long press on the dots stops the turning. Every card stays mounted, so a card keeps its
/// state while another one shows. Each card is a widget of its own, keyed `<stackId>:<cardId>`.
struct SmartStackWidget: View {
    let context: WidgetContext
    private let stack: SmartStack
    @State private var rotation: StackRotation
    @State private var dragStart: Date?
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(context: WidgetContext) {
        self.context = context
        let stack = SmartStack(options: context.options)
        self.stack = stack
        _rotation = State(initialValue: StackRotation(count: stack.cards.count, interval: stack.interval))
    }

    var body: some View {
        Group {
            if stack.cards.isEmpty {
                WidgetMessage(text: L("Empty stack"), symbol: "square.stack").widgetInsets().widgetCard()
            } else {
                cards
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stack-\(context.widget.id)")
        .accessibilityValue(L("card \(rotation.index + 1) of \(stack.cards.count)") + (rotation.isPaused ? L(", paused") : ""))
    }

    private var cards: some View {
        let hasDots = stack.showsDots && stack.cards.count > 1
        // The dots stand beside the cards, which are that much narrower.
        let lane: CGFloat = hasDots ? 18 : 0
        return ZStack(alignment: .trailing) {
            ForEach(Array(stack.cards.enumerated()), id: \.element.id) { index, card in
                let shown = index == rotation.index
                WidgetView(context: cardContext(card))
                    .opacity(shown ? 1 : 0)
                    .offset(y: shown || reduceMotion ? 0 : (index < rotation.index ? -16 : 16))
                    .allowsHitTesting(shown)
                    .accessibilityHidden(!shown)
                    .padding(.trailing, lane)
            }
            if hasDots { dots }
        }
        .environment(\.widgetSpace, WidgetSpace(size: CGSize(width: space.size.width - lane, height: space.size.height), cell: space.cell))
        .animation(.easeInOut(duration: 0.3), value: rotation.index)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 20)
                .onChanged { _ in if dragStart == nil { dragStart = Date() } }
                .onEnded { value in
                    let started = dragStart ?? Date()
                    dragStart = nil
                    if let next = StackRotation.swipeDirection(dx: value.translation.width, dy: value.translation.height,
                                                               duration: Date().timeIntervalSince(started)) {
                        rotation.swipe(next: next, at: Date())
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                }
        )
        .task(id: stack.cards.count) {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                rotation.tick(at: Date(), visible: true)
            }
        }
        .accessibilityAction(named: L("Next card")) { rotation.swipe(next: true, at: Date()) }
        .accessibilityAction(named: L("Previous card")) { rotation.swipe(next: false, at: Date()) }
    }

    /// The dots down the trailing edge, and the pause button.
    private var dots: some View {
        VStack(spacing: 5) {
            ForEach(stack.cards.indices, id: \.self) { index in
                Button {
                    rotation.show(index, at: Date())
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    Circle()
                        .fill(index == rotation.index ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                        .frame(width: 6, height: 6)
                        .padding(3)
                        .contentShape(Rectangle().inset(by: -2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(WidgetCatalog.type(stack.cards[index].type)?.name ?? stack.cards[index].type)
                .accessibilityAddTraits(index == rotation.index ? .isSelected : [])
            }
            Button {
                rotation.togglePause(at: Date())
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                Image(systemName: rotation.isPaused ? "play.fill" : "pause.fill")
                    .resizable().scaledToFit().frame(width: 8, height: 8)
                    .foregroundStyle(rotation.isPaused ? AnyShapeStyle(look.accentColor) : AnyShapeStyle(.secondary))
                    .padding(3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(rotation.isPaused ? L("Resume stack") : L("Pause stack"))
            .accessibilityIdentifier("stack-pause-\(context.widget.id)")
        }
        .padding(.vertical, 6)
        .foregroundStyle(look.text)
        .floatingSurface()
        .onLongPressGesture(minimumDuration: 0.45) {
            rotation.togglePause(at: Date())
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }

    private func cardContext(_ card: SmartStack.Card) -> WidgetContext {
        let widget = PanelWidget(id: "\(context.widget.id):\(card.id)", type: card.type, x: context.widget.x,
                                 y: context.widget.y, w: context.widget.w, h: context.widget.h,
                                 options: card.options, appearance: context.widget.appearance)
        return WidgetContext(connection: context.connection, page: context.page, widget: widget,
                             key: context.key.card(card.id), place: context.place, mode: context.mode)
    }
}
