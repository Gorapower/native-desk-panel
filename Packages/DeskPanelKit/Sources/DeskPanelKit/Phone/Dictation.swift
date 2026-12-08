// Behavior reproduced from PhoneBox `android/app/src/main/assets/www/widgets/dictate.js` (the widget) and
// `agent/PhoneBox.Agent/Dictation.cs`, `Program.cs` (POST /api/dictate, its keys, modifiers and limits).
// Copyright (c) 2026 Ersin KOÇ. MIT License; see THIRD-PARTY-NOTICES.md.
import Foundation
import Observation

/// The Dictation widget's options as the computer saved them.
public struct DictationOptions: Equatable, Sendable {
    /// "Type the text on the computer": the agent refuses every text and key without it.
    public var control: Bool
    /// "Press Enter after the text" (done by the agent; shown here only as a hint).
    public var enter: Bool
    /// "Show a text field and keys".
    public var keys: Bool
    /// A recognizer language such as `de-DE`; nil for the phone's own.
    public var language: String?
    /// Recognize on the phone only.
    public var offline: Bool

    public init(control: Bool = false, enter: Bool = false, keys: Bool = false, language: String? = nil, offline: Bool = false) {
        self.control = control
        self.enter = enter
        self.keys = keys
        self.language = language
        self.offline = offline
    }

    public init(_ options: JSONValue) {
        let language = options["language"]?.stringValue?.trimmingCharacters(in: .whitespaces)
        self.init(control: options["control"]?.boolValue == true, enter: options["enter"]?.boolValue == true,
                  keys: options["keys"]?.boolValue == true, language: language?.isEmpty == false ? language : nil,
                  offline: options["offline"]?.boolValue == true)
    }
}

/// The keys of the widget's key row: exactly the names the agent's `Dictation.Keys` takes.
public enum DictationKey: String, CaseIterable, Sendable {
    case esc, tab, backspace, left, up, down, right, enter
}

/// The modifiers the key row can hold for its next key (`Dictation.Mods`), in the row's order.
public enum DictationModifier: String, CaseIterable, Sendable {
    case ctrl, alt, shift
}

public enum DictationRequest {
    /// `Dictation.MaxChars` on the agent.
    public static let maxCharacters = 1000
    /// The agent's request line is 16 KB; the encoded text stays well below.
    public static let maxEncoded = 12_000
    /// The agent may take up to 25 s for the longest text (typing plus waiting for the previous one).
    public static let timeout: TimeInterval = 30

    static let allowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()

    static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    /// `POST /api/dictate?widget=<page>/<widget>&text=…`; nil when the agent would not take the text whole (nothing
    /// is cut short).
    public static func text(widget: String, _ text: String) -> String? {
        let query = encode(text)
        guard text.count <= maxCharacters, query.count <= maxEncoded else { return nil }
        return "/api/dictate?widget=\(encode(widget))&text=\(query)"
    }

    /// `POST /api/dictate?widget=…&key=left&mods=ctrl,shift` (modifiers in the row's order, so the combo is the same
    /// whichever was tapped first).
    public static func key(widget: String, _ key: DictationKey, modifiers: Set<DictationModifier>) -> String {
        let mods = DictationModifier.allCases.filter(modifiers.contains).map(\.rawValue).joined(separator: ",")
        return "/api/dictate?widget=\(encode(widget))&key=\(key.rawValue)" + (mods.isEmpty ? "" : "&mods=\(mods)")
    }
}

/// What the phone's recognizer reports for one session.
public enum SpeechEvent: Equatable, Sendable {
    /// The microphone is open.
    case ready
    case partial(String)
    case final(String)
    case failed(SpeechFailure)
}

public enum SpeechFailure: Equatable, Sendable {
    /// Stopped by the panel (left the screen) or by another session.
    case cancelled
    case noMatch
    case network
    /// Microphone or speech recognition not allowed yet (the prompt was answered no).
    case permission
    /// Not allowed and iOS will not ask again: Settings only.
    case permissionBlocked
    case unavailable
    /// On-device recognition was asked for and this language has none.
    case offlineUnsupported
}

/// The phone's speech recognizer. The app's implementation uses `SFSpeechRecognizer` with `AVAudioEngine`; tests
/// use a scripted one.
@MainActor
public protocol SpeechRecognizing: AnyObject {
    /// Whether recognition can start at all (a recognizer exists for the phone's language).
    var isAvailable: Bool { get }
    /// Opens the microphone and recognizes until `stop()`, `cancel()` or a final result; events arrive on the main
    /// actor. Returns false when nothing started.
    func start(language: String?, onDevice: Bool, events: @escaping @MainActor (SpeechEvent) -> Void) -> Bool
    /// Ends listening and delivers the final text.
    func stop()
    /// Ends listening without a result (a `.failed(.cancelled)` follows or nothing).
    func cancel()
}

/// Sends the widget's POSTs to the host it is on.
@MainActor
public protocol DictationSender: AnyObject {
    func sendCommandAnswer(_ path: String, timeout: TimeInterval) async throws -> (status: Int, body: Data)
}

extension HostConnection: DictationSender {}

/// One Dictation widget: the microphone, the optional text field and key row, and what it last said. Speech becomes
/// text on the phone; the text goes once to the widget's own host, which types it only with the widget's "Type the
/// text on the computer" option on. The microphone is open only while the widget is on screen. Nothing is stored.
@MainActor
@Observable
public final class DictationModel {
    public enum Note: Equatable, Sendable {
        case tap, listening, sent, controlOff, tooLong, unavailable, noSpeech
        case failed(SpeechFailure)
        /// The agent's own reason, or why nothing reached it.
        case refused(String)

        public var text: String {
            switch self {
            case .tap: return L("Tap the microphone and speak")
            case .listening: return L("Listening…")
            case .sent: return L("Typed on the computer")
            case .controlOff: return L("Typing is off: turn on \u{201C}Type the text on the computer\u{201D} in this widget's settings")
            case .tooLong: return L("Too long to type at once")
            case .unavailable: return L("Speech recognition is not available on this device")
            case .noSpeech: return L("Didn't catch that")
            case let .failed(failure):
                switch failure {
                case .cancelled: return L("Tap the microphone and speak")
                case .noMatch: return L("Didn't catch that")
                case .network: return L("Speech recognition needs a connection")
                case .permission: return L("Allow the microphone and speech recognition to dictate")
                case .permissionBlocked: return L("Allow the microphone and speech recognition in Settings")
                case .unavailable: return L("Speech recognition is not available on this device")
                case .offlineUnsupported: return L("Offline recognition is not available for this language")
                }
            case let .refused(reason): return reason
            }
        }

        public var isError: Bool {
            switch self {
            case .refused, .tooLong, .controlOff: return true
            default: return false
            }
        }
    }

    public private(set) var options: DictationOptions
    public private(set) var listening = false
    /// What the recognizer heard last.
    public private(set) var heard = ""
    public private(set) var note: Note?
    public private(set) var held: Set<DictationModifier> = []
    /// A text is on its way (a second Send would type it twice).
    public private(set) var sending = false

    @ObservationIgnored private let widget: String
    @ObservationIgnored private weak var host: (any DictationSender)?
    @ObservationIgnored private let recognizer: (any SpeechRecognizing)?
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var visible = true
    /// Counts option changes: an answer to a request sent under older options does not overwrite the new note.
    @ObservationIgnored private var revision = 0
    /// Requests go out one after another, so a Backspace tapped right after Send reaches the agent after the text.
    @ObservationIgnored private var queue: Task<Bool, Never>?
    /// The send of the last recognized text (tests wait for it).
    @ObservationIgnored var spoken: Task<Bool, Never>?

    /// `widget`: the agent's `<pageId>/<widgetId>` (`WidgetKey.agentReference`).
    public init(options: DictationOptions, widget: String, host: any DictationSender, recognizer: (any SpeechRecognizing)?) {
        self.options = options
        self.widget = widget
        self.host = host
        self.recognizer = recognizer
        note = Self.startNote(options, hasRecognizer: recognizer != nil)
    }

    private static func startNote(_ options: DictationOptions, hasRecognizer: Bool) -> Note? {
        if !options.control { return .controlOff }
        if !hasRecognizer && !options.keys { return .unavailable }
        return options.keys ? nil : .tap
    }

    /// The computer's editor changed the widget's options: the microphone closes, and texts and keys already on
    /// their way keep their order (the same queue and send guard carry on).
    public func update(options: DictationOptions) {
        guard options != self.options else { return }
        closeMicrophone()
        revision += 1
        self.options = options
        held = []
        note = Self.startNote(options, hasRecognizer: recognizer != nil)
    }

    public var hasMicrophone: Bool { recognizer != nil }

    /// The microphone button: start listening, or stop and send what was heard.
    public func toggleMicrophone() {
        guard let recognizer else { note = .unavailable; return }
        if listening {
            recognizer.stop()
            return
        }
        guard recognizer.isAvailable else { note = .unavailable; return }
        guard visible else { return }
        session += 1
        let current = session
        let started = recognizer.start(language: options.language, onDevice: options.offline) { [weak self] event in
            self?.receive(event, session: current)
        }
        guard started else {
            note = .unavailable
            return
        }
        listening = true
        heard = ""
        note = .listening
    }

    /// The widget came on screen or left it (another page or card, the night screen, the app in the background): the
    /// microphone closes when it leaves.
    public func setVisible(_ visible: Bool) {
        self.visible = visible
        if !visible { closeMicrophone() }
    }

    /// The widget is going away.
    public func close() {
        closeMicrophone()
    }

    private func closeMicrophone() {
        guard listening else { return }
        recognizer?.cancel()
        session += 1 // late events of the cancelled session are ignored
        listening = false
        note = options.control ? .tap : .controlOff
    }

    func receive(_ event: SpeechEvent, session current: Int) {
        guard current == session else { return }
        switch event {
        case .ready:
            heard = ""
            note = .listening
        case let .partial(text):
            heard = text
        case let .final(text):
            listening = false
            session += 1
            heard = text
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                note = .noSpeech
            } else {
                spoken = Task { await self.send(text) }
            }
        case let .failed(failure):
            listening = false
            session += 1
            note = failure == .cancelled ? .tap : .failed(failure)
        }
    }

    /// Types `text` on the computer; true when it was.
    @discardableResult
    public func send(_ text: String) async -> Bool {
        guard options.control else { note = .controlOff; return false }
        guard let path = DictationRequest.text(widget: widget, text) else { note = .tooLong; return false }
        let sentUnder = revision
        let ok = await post(path, revision: sentUnder)
        if ok, sentUnder == revision { note = .sent }
        return ok
    }

    /// The text field's Send: true when the text was typed (the field is cleared then).
    public func sendField(_ text: String) async -> Bool {
        guard !sending, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        sending = true
        defer { sending = false }
        let ok = await send(text)
        if ok { heard = "" }
        return ok
    }

    public func toggle(_ modifier: DictationModifier) {
        if held.contains(modifier) { held.remove(modifier) } else { held.insert(modifier) }
    }

    /// One key of the key row, with the held modifiers (released at once).
    public func press(_ key: DictationKey) async {
        guard options.control else { note = .controlOff; return }
        let path = DictationRequest.key(widget: widget, key, modifiers: held)
        held = []
        let sentUnder = revision
        if await post(path, revision: sentUnder), sentUnder == revision { note = nil }
    }

    /// `revision`: the options revision the request was made under (it may wait in the queue past a change).
    private func post(_ path: String, revision sentUnder: Int) async -> Bool {
        let previous = queue
        let task = Task { @MainActor [weak self] () -> Bool in
            _ = await previous?.value
            guard let self else { return false }
            return await self.request(path, revision: sentUnder)
        }
        queue = task
        return await task.value
    }

    private func request(_ path: String, revision sentUnder: Int) async -> Bool {
        guard let host else { return false }
        let failure: Note
        do {
            let (status, body) = try await host.sendCommandAnswer(path, timeout: DictationRequest.timeout)
            if status == 200 { return true }
            failure = .refused(ServiceAnswer.reason(body) ?? L("The computer refused it (HTTP \(status))"))
        } catch HostCommandError.noAddress {
            failure = .refused(L("No address for this computer"))
        } catch {
            failure = .refused(L("No answer from the computer. The text may still have been typed."))
        }
        if sentUnder == revision { note = failure }
        return false
    }
}
