import DeskPanelKit
import SwiftUI

// Note and Checklist: two of the phone's few writes into the computer's settings (DB-13). Each write is one POST
// over the settings version this phone has loaded, sent once; a 409 means the settings changed elsewhere, and the
// phone reloads them instead of writing over them.

/// The config version this host's panel shows.
private extension WidgetContext {
    @MainActor var configVersion: String { session.config?.version ?? "" }
}

/// Note (`note`, bare): a card in the note's own color. A tap opens the editor; Save writes the text to the computer.
struct NoteWidget: View {
    let context: WidgetContext
    @State private var override: WidgetEditOverride<String>?
    @State private var editing = false

    var body: some View {
        let shown = WidgetEditOverride.effective(override, loaded: NoteOptions.text(context.options),
                                                 configVersion: context.configVersion)
        let color = context.optionColor("color", default: "#fbbf24")
        Button {
            guard WidgetEdits.canEdit(widgetID: context.widget.id), !context.configVersion.isEmpty else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            editing = true
        } label: {
            FittedText(text: shown.value, weight: .medium)
                .foregroundStyle(color.readableLabel)
                .multilineTextAlignment(.leading)
                .widgetInsets()
                .widgetCard(signal: color)
                .overlay {
                    if shown.value.isEmpty {
                        Image(systemName: "square.and.pencil").font(.title2).foregroundStyle(color.readableLabel).opacity(0.5)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Note: \(shown.value)"))
        .accessibilityHint(WidgetEdits.canEdit(widgetID: context.widget.id) ? L("Opens the editor") : "")
        .accessibilityIdentifier("note-\(context.widget.id)")
        .sheet(isPresented: $editing) {
            NoteEditor(context: context, text: shown.value, version: shown.version) { saved in
                override = saved
            }
        }
    }
}

private struct NoteEditor: View {
    let context: WidgetContext
    @State var text: String
    /// The settings version the text was opened over.
    @State var version: String
    let saved: (WidgetEditOverride<String>) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var message: String?
    /// The text of a save whose answer never came: it may have been stored.
    @State private var unsure: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                TextEditor(text: $text)
                    .focused($focused)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                    .disabled(saving)
                    .onChange(of: text) { if text.utf16.count > WidgetEdits.noteMaxLength { text = WidgetEdits.notePrefix(text) } }
                    .accessibilityIdentifier("note-editor-text")
                HStack {
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(.orange).accessibilityIdentifier("note-editor-message")
                    }
                    Spacer()
                    Text(verbatim: "\(text.utf16.count)/\(WidgetEdits.noteMaxLength)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding()
            .navigationTitle("Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else {
                        Button("Save") { Task { await save() } }.accessibilityIdentifier("note-editor-save")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { focused = true }
    }

    private func save() async {
        let submitted = text
        let base = context.session.config?.version ?? version
        saving = true
        defer { saving = false }
        do {
            let result = try await WidgetEdits.saveNote(context.connection, page: context.page.id, widget: context.widget.id,
                                                        text: submitted, version: version)
            switch result {
            case let .saved(newVersion, _):
                saved(WidgetEditOverride(base: base, version: newVersion, value: submitted))
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
            case .conflict:
                // a save that timed out may have been stored: then this conflict is our own
                if let earlier = unsure,
                   let current = await WidgetEdits.readWidget(context.connection, page: context.page.id, widget: context.widget.id),
                   let options = current.options, NoteOptions.text(options) == earlier {
                    unsure = nil
                    version = current.version
                    if earlier == submitted {
                        saved(WidgetEditOverride(base: base, version: current.version, value: submitted))
                        dismiss()
                    } else {
                        message = L("Your earlier save reached the computer. Save again to keep this text.")
                    }
                    return
                }
                // someone changed the settings meanwhile: show their text instead of writing over it
                context.connection.reloadConfigForEdit()
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                if let current = await WidgetEdits.readWidget(context.connection, page: context.page.id, widget: context.widget.id),
                   let options = current.options {
                    text = NoteOptions.text(options)
                    version = current.version
                    message = L("The note was changed on the computer. This is its text now; nothing was saved.")
                } else {
                    message = L("The note was changed on the computer. Nothing was saved.")
                }
            case .gone:
                context.connection.reloadConfigForEdit()
                message = L("This note is no longer on the computer.")
            case let .refused(reason):
                message = reason
            }
        } catch WidgetEditError.unknownOutcome {
            unsure = submitted
            message = L("No answer from the computer. The note may have been saved.")
        } catch {
            message = L("No address for this computer. Nothing was sent.")
        }
    }
}

/// Checklist (`checklist`): tick items on this phone (unticked every day by default); ✎ adds, renames and removes
/// items on the computer, one version-checked write at a time.
struct ChecklistWidget: View {
    let context: WidgetContext
    @State private var override: WidgetEditOverride<[String]>?
    @State private var editing = false
    @Environment(\.panelLook) private var look
    @Environment(\.widgetSpace) private var space
    @Environment(\.dynamicTypeSize) private var typeSize

    private var storeKey: String { TimeStoreKey.checklist(context.key) }

    var body: some View {
        let shown = WidgetEditOverride.effective(override, loaded: ChecklistItems.read(context.options["items"]),
                                                 configVersion: context.configVersion)
        let items = shown.value
        let daily = context.options["daily"]?.boolValue != false
        TimelineView(.everyMinute) { timeline in
            let today = LocalDay.key(timeline.date)
            let ticks = (context.localValue(ChecklistTicks.self, storeKey) ?? ChecklistTicks(day: today, items: items))
                .current(items: items, today: today, daily: daily)
            let count = items.indices.filter { ticks.done.contains($0) }.count
            VStack(alignment: .leading, spacing: space.isCompact ? 6 : 12) {
                let complete = count == items.count && count > 0
                WidgetHeader(title: context.optionText("title") ?? L("Today"),
                             symbol: complete ? "checkmark.circle.fill" : "checklist", tint: complete ? .green : look.accentColor,
                             note: space.size.width < (typeSize > .xLarge ? 230 : 150) ? "" : "\(count) / \(items.count)", shrinks: true) {
                    if WidgetEdits.canEdit(widgetID: context.widget.id) {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            editing = true
                        } label: {
                            Image(systemName: "pencil").fontWeight(.semibold).foregroundStyle(look.accentColor)
                                .padding(.leading, 4)
                                .contentShape(Rectangle().inset(by: -14))
                        }
                        .buttonStyle(.plain)
                        .disabled(context.configVersion.isEmpty)
                        .accessibilityLabel("Edit items")
                        .accessibilityIdentifier("checklist-edit-\(context.widget.id)")
                    }
                }
                // An item may take two lines, so the list does not stop at whole rows.
                WidgetRows(data: IndexedRow.rows(items), spacing: space.isCompact ? 6 : 12, scrolls: true, snaps: false) { item in
                    let done = ticks.done.contains(item.id)
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        var next = context.localValue(ChecklistTicks.self, storeKey) ?? ChecklistTicks(day: today, items: items)
                        next.toggle(item.id, items: items, today: LocalDay.key(Date()), daily: daily)
                        context.setLocalValue(next, storeKey)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                .imageScale(.large)
                                .foregroundStyle(done ? AnyShapeStyle(look.accentColor) : AnyShapeStyle(.tertiary))
                            Text(item.value).foregroundStyle(done ? .secondary : .primary)
                                .lineLimit(2)
                            Spacer(minLength: 0)
                        }
                        .font(space.isCompact ? .footnote : .subheadline)
                        .contentShape(Rectangle().inset(by: -6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(done ? .isSelected : [])
                    .accessibilityIdentifier("checklist-item-\(item.id)")
                }
            }
            .widgetInsets()
        }
        .accessibilityIdentifier("checklist-\(context.widget.id)")
        .sheet(isPresented: $editing) {
            ChecklistEditor(context: context, items: items, version: shown.version) { op, before, after, base, version in
                override = WidgetEditOverride(base: base, version: version, value: after)
                var ticks = context.localValue(ChecklistTicks.self, storeKey) ?? ChecklistTicks(day: LocalDay.key(Date()), items: before)
                ticks.applyOwnEdit(op, before: before, after: after)
                context.setLocalValue(ticks, storeKey)
            }
        }
    }
}

private struct ChecklistEditor: View {
    let context: WidgetContext
    /// The list the editor shows: the one each answer brings, or the computer's after a conflict.
    @State var items: [String]
    @State var version: String
    let saved: (_ op: WidgetEdits.ChecklistOp, _ before: [String], _ after: [String], _ base: String, _ version: String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var message: String?
    @State private var newItem = ""
    @State private var renaming: Int?
    @State private var renameText = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                        if renaming == i {
                            HStack {
                                TextField("Item", text: $renameText)
                                    .onSubmit { commitRename(i, item) }
                                    .accessibilityIdentifier("checklist-rename-field")
                                Button("Save") { commitRename(i, item) }.buttonStyle(.borderless).disabled(busy)
                                Button("Cancel", role: .cancel) { renaming = nil }.buttonStyle(.borderless)
                            }
                        } else {
                            HStack {
                                Button(item) {
                                    renaming = i
                                    renameText = item
                                }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.primary)
                                Spacer()
                                Button(role: .destructive) {
                                    Task { await send(.remove(index: i, expect: item)) }
                                } label: { Image(systemName: "minus.circle.fill") }
                                .buttonStyle(.plain)
                                .foregroundStyle(.red)
                                .disabled(busy)
                                .accessibilityLabel(L("Remove \(item)"))
                            }
                        }
                    }
                }
                Section {
                    HStack {
                        TextField("New item", text: $newItem)
                            .onSubmit { add() }
                            .accessibilityIdentifier("checklist-new-field")
                        Button("Add") { add() }
                            .disabled(busy || newItem.trimmingCharacters(in: .whitespaces).isEmpty
                                      || items.count >= WidgetEdits.checklistMaxItems)
                            .accessibilityIdentifier("checklist-add")
                    }
                } footer: {
                    if let message {
                        Text(message).foregroundStyle(.orange).accessibilityIdentifier("checklist-editor-message")
                    }
                }
            }
            .navigationTitle(context.optionText("title") ?? L("Today"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else { Button("Done") { dismiss() } }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func add() {
        let text = newItem.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        Task { await send(.add(text: text)) }
    }

    private func commitRename(_ index: Int, _ old: String) {
        let text = renameText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, text != old else { renaming = nil; return }
        Task { await send(.rename(index: index, text: text, expect: old)) }
    }

    private func send(_ op: WidgetEdits.ChecklistOp) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        message = nil
        let before = items
        let base = context.session.config?.version ?? version
        do {
            let result = try await WidgetEdits.editChecklist(context.connection, page: context.page.id, widget: context.widget.id,
                                                             op: op, version: version)
            switch result {
            case let .saved(newVersion, list):
                let after = list ?? before
                items = after
                version = newVersion
                renaming = nil
                if case .add = op { newItem = "" }
                saved(op, before, after, base, newVersion)
            case .conflict:
                // the list changed elsewhere: show the computer's list (no write over it)
                await reload()
                message = L("The list was changed on the computer. This is its list now.")
            case .gone:
                context.connection.reloadConfigForEdit()
                dismiss()
            case let .refused(reason):
                message = reason
            }
        } catch WidgetEditError.unknownOutcome {
            // the change may have been stored: show the computer's list. Its version makes a repeat safe, and the
            // draft is cleared so a second Add of the same text is the user's own choice.
            if case let .add(sent) = op, newItem.trimmingCharacters(in: .whitespaces) == sent { newItem = "" }
            await reload()
            message = L("No answer from the computer. Showing its list as it is now.")
        } catch {
            message = L("No address for this computer. Nothing was sent.")
        }
    }

    private func reload() async {
        context.connection.reloadConfigForEdit()
        guard let current = await WidgetEdits.readWidget(context.connection, page: context.page.id, widget: context.widget.id) else { return }
        guard let options = current.options else { dismiss(); return }
        items = ChecklistItems.read(options["items"])
        version = current.version
        renaming = nil
    }
}
