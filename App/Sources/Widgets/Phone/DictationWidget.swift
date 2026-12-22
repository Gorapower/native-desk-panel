import DeskPanelKit
import SwiftUI

/// Dictation (`dictate`): tap the microphone and speak; the phone's recognizer turns it into text, typed into the app
/// in front on the computer this widget's page belongs to (PH-1). With "Show a text field and keys" it also has a
/// field and a key row (Esc, Tab, Backspace, arrows, Enter, with Ctrl, Alt and Shift for the next key). The
/// computer types only with the widget's "Type the text on the computer" option on.
struct DictationWidget: View {
    let context: WidgetContext
    @State private var model: DictationModel
    @State private var field = ""
    @FocusState private var fieldFocused: Bool
    @State private var onScreen = true
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.panelCovered) private var covered
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space

    init(context: WidgetContext) {
        self.context = context
        _model = State(initialValue: DictationModel(options: DictationOptions(context.options),
                                                    widget: context.key.agentReference,
                                                    host: context.connection, recognizer: SystemSpeechRecognizer()))
    }

    /// The microphone may stay open only while the widget is on screen, not under the night screen, app in front.
    private var visible: Bool { onScreen && !covered && scenePhase == .active }

    var body: some View {
        Group {
            if model.options.keys {
                keyboardLayout
            } else {
                microphoneLayout
            }
        }
        .widgetInsets(compact: model.options.keys)
        .onScreenChange { onScreen = $0 }
        .onChange(of: visible, initial: true) { _, visible in model.setVisible(visible) }
        // the computer's editor changed the widget's options: start over with them
        .onChange(of: DictationOptions(context.options)) { _, options in model.update(options: options) }
        .onDisappear { model.close() }
    }

    private var microphoneLayout: some View {
        let layout = space.isWide && space.size.width >= 200 && !(model.heard.isEmpty && model.note == nil)
            ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: space.isCompact ? 4 : 10))
        return layout {
            microphone(size: space.isCompact ? 44 : 64)
            if !model.heard.isEmpty {
                Text(model.heard)
                    .font(space.isCompact ? .footnote : .body)
                    .lineLimit(3)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
                    .accessibilityIdentifier("dictate-heard")
            }
            note
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The field, what was heard, the note and the key row; on a short cell (the phone's keyboard is up) the key row
    /// and the note give way rather than spill over the next widget.
    private var keyboardLayout: some View {
        GeometryReader { geo in
            // one structure, so the field keeps its focus while the phone's keyboard shrinks the cell
            let height = geo.size.height
            let showKeys = height >= 116
            // eleven keys on one line need room for each to stay tappable
            let oneRow = !showKeys && height >= 80 && geo.size.width >= 380
            VStack(spacing: 6) {
                fieldRow
                if !model.heard.isEmpty && (!showKeys || height >= 180) {
                    Text(model.heard).font(.caption).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }
                if height >= 64 && (!showKeys || height >= 150) {
                    note.frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer(minLength: 0)
                if showKeys { keyRow } else if oneRow { compactKeyRow }
            }
            .frame(width: geo.size.width, height: height, alignment: .top)
        }
    }

    private var fieldRow: some View {
        HStack(spacing: 6) {
            TextField("Type here", text: $field)
                .font(.subheadline)
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .background(Color(.tertiarySystemFill), in: Capsule())
                .submitLabel(.send)
                .focused($fieldFocused)
                .onSubmit(sendField)
                .accessibilityIdentifier("dictate-field")
            RoundControl(symbol: "arrow.up", label: L("Send"), prominent: true, size: 34, action: sendField)
                .disabled(model.sending || field.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier("dictate-send")
            if model.hasMicrophone { microphone(size: 34) }
        }
    }

    private static let keys: [(DictationKey, String, LocalizedText)] = [
        (.esc, "Esc", LT("Escape")), (.tab, "Tab", LT("Tab")), (.backspace, "⌫", LT("Backspace")), (.left, "←", LT("Left")),
        (.up, "↑", LT("Up")), (.down, "↓", LT("Down")), (.right, "→", LT("Right")), (.enter, "⏎", LT("Enter")),
    ]

    /// Every modifier and key on one line, for a short cell (a two-row widget in landscape).
    private var compactKeyRow: some View {
        HStack(spacing: 3) {
            ForEach(DictationModifier.allCases, id: \.self) { modifierButton($0) }
            ForEach(Self.keys, id: \.0) { key in keyButton(key) }
        }
        .environment(\.layoutDirection, .leftToRight) // a keyboard: the arrows keep their places
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Keys")
    }

    private func modifierButton(_ modifier: DictationModifier) -> some View {
        let on = model.held.contains(modifier)
        return Button(modifier.rawValue.capitalized) {
            Haptics.phone.tap()
            model.toggle(modifier)
        }
        .buttonStyle(KeyStyle(on: on, look: look))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var keyRow: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(DictationModifier.allCases, id: \.self) { modifierButton($0) }
                ForEach(Self.keys.prefix(3), id: \.0) { key in keyButton(key) }
            }
            HStack(spacing: 4) {
                ForEach(Self.keys.dropFirst(3), id: \.0) { key in keyButton(key) }
            }
        }
        .environment(\.layoutDirection, .leftToRight) // a keyboard: the arrows keep their places
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Keys")
    }

    private func keyButton(_ key: (DictationKey, String, LocalizedText)) -> some View {
        Button(key.1) {
            Haptics.phone.tap()
            Task { await model.press(key.0) }
        }
        .buttonStyle(KeyStyle(on: false, look: look))
        .accessibilityLabel(L(key.2))
        .accessibilityIdentifier("dictate-key-\(key.0.rawValue)")
    }

    private func microphone(size: CGFloat) -> some View {
        RoundControl(symbol: model.listening ? "stop.fill" : "mic.fill", label: model.listening ? L("Stop listening") : L("Dictate"),
                     prominent: model.listening || !model.options.keys, tint: model.listening ? .red : nil, size: size) {
            Haptics.phone.tap()
            model.toggleMicrophone()
        }
        .accessibilityIdentifier("dictate-mic")
    }

    @ViewBuilder
    private var note: some View {
        if let note = model.note {
            Text(note.text)
                .font(.caption)
                .foregroundStyle(note.isError ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                .minimumScaleFactor(0.8)
                .lineLimit(model.options.keys ? 2 : space.isCompact ? 3 : 6)
                .multilineTextAlignment(model.options.keys ? .leading : .center)
                .accessibilityIdentifier("dictate-note")
        }
    }

    private func sendField() {
        let text = field
        guard !model.sending, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        Haptics.phone.tap()
        Task {
            // a line changed while this one was on its way stays in the field
            if await model.sendField(text), field == text { field = "" }
        }
    }
}

private struct KeyStyle: ButtonStyle {
    let on: Bool
    let look: PanelLook

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(on ? look.accentColor : Color(configuration.isPressed ? .systemFill : .tertiarySystemFill),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .foregroundStyle(on ? AnyShapeStyle(look.onAccent) : AnyShapeStyle(.primary))
            .contentShape(Rectangle().inset(by: -3))
    }
}
