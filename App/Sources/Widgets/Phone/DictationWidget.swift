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
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onScreenChange { onScreen = $0 }
        .onChange(of: visible, initial: true) { _, visible in model.setVisible(visible) }
        // the computer's editor changed the widget's options: start over with them
        .onChange(of: DictationOptions(context.options)) { _, options in model.update(options: options) }
        .onDisappear { model.close() }
    }

    private var microphoneLayout: some View {
        VStack(spacing: 6) {
            microphone(size: 54)
            if !model.heard.isEmpty {
                Text(model.heard)
                    .font(.callout)
                    .lineLimit(3)
                    .multilineTextAlignment(.center)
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
                .textFieldStyle(.roundedBorder)
                .submitLabel(.send)
                .focused($fieldFocused)
                .onSubmit(sendField)
                .accessibilityIdentifier("dictate-field")
            Button("Send", action: sendField)
                .buttonStyle(.borderedProminent)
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
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Keys")
    }

    private func modifierButton(_ modifier: DictationModifier) -> some View {
        let on = model.held.contains(modifier)
        return Button(modifier.rawValue.capitalized) {
            Haptics.phone.tap()
            model.toggle(modifier)
        }
        .buttonStyle(KeyStyle(on: on))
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
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Keys")
    }

    private func keyButton(_ key: (DictationKey, String, LocalizedText)) -> some View {
        Button(key.1) {
            Haptics.phone.tap()
            Task { await model.press(key.0) }
        }
        .buttonStyle(KeyStyle(on: false, wide: key.0 == .enter))
        .accessibilityLabel(L(key.2))
        .accessibilityIdentifier("dictate-key-\(key.0.rawValue)")
    }

    private func microphone(size: CGFloat) -> some View {
        Button {
            Haptics.phone.tap()
            model.toggleMicrophone()
        } label: {
            Image(systemName: model.listening ? "stop.fill" : "mic.fill")
                .font(.system(size: size * 0.42, weight: .semibold))
                .frame(width: size, height: size)
                .foregroundStyle(model.listening ? Color.white : Color.accentColor)
                .background(Circle().fill(model.listening ? Color.red : Color.accentColor.opacity(0.15)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.listening ? L("Stop listening") : L("Dictate"))
        .accessibilityIdentifier("dictate-mic")
    }

    @ViewBuilder
    private var note: some View {
        if let note = model.note {
            Text(note.text)
                .font(.caption2)
                .foregroundStyle(note.isError ? Color.orange : Color.secondary)
                .lineLimit(model.options.keys ? 2 : 3)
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
    var wide = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: wide ? .infinity : 64, minHeight: 32)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(on ? Color.accentColor : Color.primary.opacity(configuration.isPressed ? 0.2 : 0.08)))
            .foregroundStyle(on ? Color.white : Color.primary)
    }
}
