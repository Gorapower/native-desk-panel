// Behavior reproduced from PhoneBox `agent/PhoneBox.Agent/NoteEdit.cs`, `ChecklistEdit.cs` and `Program.cs`
// (`POST /api/widget/{pageId}/{widgetId}/note|checklist`), and from `android/app/src/main/assets/www/widgets/basic.js`
// (the `note` editor) and `widgets/time.js` (the `checklist` widget: clItems, remapTicks, the item editor).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
// Changes: the writes and their answers as value types over a `ServiceHost`; the ticks are kept per host in its
// `HostLocalStore`.
import Foundation

/// The answer to a note or checklist write.
public enum WidgetEditResult: Equatable, Sendable {
    /// Stored; the computer's settings now have `version`. A checklist write also brings the list as stored.
    case saved(version: String, items: [String]?)
    /// 409: the settings (or the list) changed on the computer since this phone read them. Nothing was stored.
    case conflict
    /// 404: the widget is gone from the computer's settings.
    case gone
    /// The agent refused it (400 with its reason, 403).
    case refused(String)
}

/// Why a write could not complete.
public enum WidgetEditError: Error, Equatable, Sendable {
    /// No address: nothing was sent.
    case notSent
    /// No answer: the write may have been stored, so it is not sent again.
    case unknownOutcome
}

/// The phone-side writes of the Note and Checklist widgets (DB-13). Each is one POST over the settings version the
/// phone has loaded, sent once: a 409 means someone else changed the settings, and the phone reloads rather than
/// writing over them.
public enum WidgetEdits {
    public static let noteMaxLength = 500
    public static let checklistMaxLength = 120
    public static let checklistMaxItems = 50

    /// The longest run of whole characters of `text` within the note limit (UTF-16 units, as the agent counts).
    public static func notePrefix(_ text: String) -> String {
        var units = 0
        var end = text.startIndex
        for c in text {
            units += c.utf16.count
            if units > noteMaxLength { break }
            end = text.index(after: end)
        }
        return String(text[..<end])
    }

    /// Smart Stack cards (`:` in the id) have no place of their own in the settings and are not edited.
    public static func canEdit(widgetID: String) -> Bool { !widgetID.isEmpty && !widgetID.contains(":") }

    public static func notePath(page: String, widget: String, text: String, version: String) -> String {
        ServicePath.make("/api/widget/\(DeckPath.encode(page))/\(DeckPath.encode(widget))/note",
                         [("text", text), ("version", version)])
    }

    public enum ChecklistOp: Equatable, Sendable {
        case add(text: String)
        case rename(index: Int, text: String, expect: String)
        case remove(index: Int, expect: String)

        var name: String {
            switch self {
            case .add: return "add"
            case .rename: return "rename"
            case .remove: return "remove"
            }
        }
    }

    public static func checklistPath(page: String, widget: String, op: ChecklistOp, version: String) -> String {
        var query: [(String, String?)] = [("op", op.name), ("version", version)]
        switch op {
        case let .add(text):
            query.append(("text", text))
        case let .rename(index, text, expect):
            query += [("index", String(index)), ("text", text), ("expect", expect)]
        case let .remove(index, expect):
            query += [("index", String(index)), ("expect", expect)]
        }
        return ServicePath.make("/api/widget/\(DeckPath.encode(page))/\(DeckPath.encode(widget))/checklist", query)
    }

    /// Why an item text would be refused by the agent (`ChecklistEdit.TextError`), or nil.
    public static func checklistTextError(_ text: String) -> String? {
        if text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control || $0 == "\u{2028}" || $0 == "\u{2029}" }) {
            return L("An item cannot hold a line break.")
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return L("An item needs some text.") }
        if trimmed.utf16.count > checklistMaxLength { return L("An item holds at most \(checklistMaxLength) characters.") }
        return nil
    }

    public static func result(status: Int, body: Data) -> WidgetEditResult {
        switch status {
        case 200:
            guard let value = try? JSONDecoder().decode(JSONValue.self, from: body),
                  let version = value["version"]?.stringValue ?? value["version"]?.int64Value.map(String.init)
            else { return .refused(L("The computer's answer could not be read.")) }
            let items = value["items"]?.arrayValue.map { $0.map(OptionLines.text) }
            return .saved(version: version, items: items)
        case 409: return .conflict
        case 404: return .gone
        case 403: return .refused(ServiceError.notAllowed.message)
        default: return .refused(ServiceAnswer.reason(body) ?? L("The computer did not save this (HTTP \(status))."))
        }
    }

    /// Saves a note's text, once.
    @MainActor
    public static func saveNote(_ host: any ServiceHost, page: String, widget: String, text: String,
                                version: String) async throws -> WidgetEditResult {
        guard text.utf16.count <= noteMaxLength else { return .refused(L("A note holds at most \(noteMaxLength) characters.")) }
        return try await send(host, notePath(page: page, widget: widget, text: text, version: version))
    }

    /// One add, rename or remove of a checklist item, once.
    @MainActor
    public static func editChecklist(_ host: any ServiceHost, page: String, widget: String, op: ChecklistOp,
                                     version: String) async throws -> WidgetEditResult {
        switch op {
        case let .add(text), let .rename(_, text, _):
            if let error = checklistTextError(text) { return .refused(error) }
        case .remove:
            break
        }
        return try await send(host, checklistPath(page: page, widget: widget, op: op, version: version))
    }

    @MainActor
    private static func send(_ host: any ServiceHost, _ path: String) async throws -> WidgetEditResult {
        do {
            let (status, body) = try await host.sendCommandAnswer(path, timeout: 8)
            return result(status: status, body: body)
        } catch let error as HostCommandError where error == .noAddress {
            throw WidgetEditError.notSent
        } catch {
            throw WidgetEditError.unknownOutcome
        }
    }

    /// The computer's current settings version and this widget's options, read without applying them (so an editor
    /// that is open is not rebuilt under the user). Nil options: the widget is gone.
    @MainActor
    public static func readWidget(_ host: any ServiceHost, page: String, widget: String) async -> (version: String, options: JSONValue?)? {
        guard let (status, body) = try? await host.serviceRead("/api/config", timeout: AgentRequest.stateTimeout), status == 200,
              let config = try? JSONDecoder().decode(AgentConfig.self, from: body), !config.version.isEmpty
        else { return nil }
        return (config.version, options(in: config.config, page: page, widget: widget))
    }

    /// A widget's options in a config, `.null` when it has none, nil when there is no such widget.
    public static func options(in config: JSONValue, page: String, widget: String) -> JSONValue? {
        let p = (config["pages"]?.arrayValue ?? []).first { $0["id"]?.stringValue == page }
        guard let w = (p?["widgets"]?.arrayValue ?? []).first(where: { $0["id"]?.stringValue == widget }) else { return nil }
        return w["options"] ?? .null
    }
}

/// A write this phone stored whose new settings it has not loaded yet: shown until the host's config changes
/// (its version is no longer `base`), and the next write goes over `version`.
public struct WidgetEditOverride<Value: Equatable & Sendable>: Equatable, Sendable {
    public var base: String
    public var version: String
    public var value: Value

    public init(base: String, version: String, value: Value) {
        self.base = base
        self.version = version
        self.value = value
    }

    /// The value to show and the version to write over, given the loaded config.
    public static func effective(_ override: Self?, loaded: Value, configVersion: String) -> (value: Value, version: String) {
        if let override, override.base == configVersion { return (override.value, override.version) }
        return (loaded, configVersion)
    }
}

// MARK: - Note

public enum NoteOptions {
    public static func text(_ options: JSONValue) -> String {
        guard let value = options["text"], value != .null else { return "" }
        return OptionLines.text(value)
    }

    /// `#fbbf24` unless the widget has its own colour.
    public static func color(_ options: JSONValue) -> String {
        options["color"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? "#fbbf24"
    }

    /// The text size step the stock note uses: short notes big, long ones small.
    public static func size(for text: String) -> Double {
        text.count < 25 ? 15 : text.count < 70 ? 10.5 : text.count < 160 ? 8 : 6.5
    }
}

// MARK: - Checklist

public enum ChecklistItems {
    public static let defaults = ["Water the plants", "Stretch", "Inbox zero"]

    /// The items as the agent reads them (`ChecklistEdit.Read`): a list (texts, numbers and true/false count; other
    /// entries are left out, so a row's index is the same on both sides), or a text with one item per line.
    public static func read(_ value: JSONValue?) -> [String] {
        switch value {
        case let .array(items)?:
            return OptionLines.read(.array(items.filter {
                switch $0 {
                case .string, .number, .bool: return true
                default: return false
                }
            }), default: defaults)
        case .string?:
            return OptionLines.read(value, default: defaults)
        default:
            return defaults
        }
    }

    /// The ticked rows once the list changed from `before` to `after`: a row with the same text at the same place
    /// keeps its tick; other ticks follow their text (same rank among duplicates, else the first unticked one).
    public static func remapTicks(before: [String], done: [Int], after: [String]) -> [Int] {
        var keep = Set<Int>()
        var moved: [(text: String, rank: Int)] = []
        for i in done where i >= 0 && i < before.count {
            if i < after.count, after[i] == before[i] {
                keep.insert(i)
            } else {
                moved.append((before[i], before[..<i].filter { $0 == before[i] }.count))
            }
        }
        for (text, rank) in moved {
            let rows = after.indices.filter { after[$0] == text }
            if rank < rows.count, !keep.contains(rows[rank]) {
                keep.insert(rows[rank])
            } else if let j = rows.first(where: { !keep.contains($0) }) {
                keep.insert(j)
            }
        }
        return keep.sorted()
    }
}

/// The ticks of one Checklist widget on this phone: row indexes, kept with the texts they were ticked against so they
/// follow their items when the list changes elsewhere. With `daily` (the default) everything is unticked each day.
public struct ChecklistTicks: Codable, Equatable, Sendable {
    public var day: String
    public var done: [Int]
    public var items: [String]?

    public init(day: String, done: [Int] = [], items: [String]? = nil) {
        self.day = day
        self.done = done
        self.items = items
    }

    /// The ticks for today's list.
    public func current(items list: [String], today: String, daily: Bool) -> ChecklistTicks {
        if daily, day != today { return ChecklistTicks(day: today, items: list) }
        var copy = self
        if let before = items, before != list {
            copy.done = ChecklistItems.remapTicks(before: before, done: done, after: list)
        }
        copy.items = list
        return copy
    }

    public mutating func toggle(_ index: Int, items list: [String], today: String, daily: Bool) {
        self = current(items: list, today: today, daily: daily)
        if done.contains(index) { done.removeAll { $0 == index } } else { done.append(index) }
        day = today
    }

    /// After this phone's own add, rename or remove over `before` was stored as `after`: a removed row's tick goes,
    /// the ticks below it move up, and a renamed row keeps its tick.
    public mutating func applyOwnEdit(_ op: WidgetEdits.ChecklistOp, before: [String], after: [String]) {
        if let items, items != before { done = ChecklistItems.remapTicks(before: items, done: done, after: before) }
        if case let .remove(index, _) = op {
            done = done.filter { $0 != index }.map { $0 > index ? $0 - 1 : $0 }
        }
        items = after
    }
}
