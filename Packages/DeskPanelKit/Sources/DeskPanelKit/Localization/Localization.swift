import Foundation
import Observation

// Language list and `display.language` rules adapted from PhoneBox (MIT, Copyright (c) 2026 Ersin KOÇ):
// `android/app/src/main/assets/www/i18n.js` (LANGUAGES) and `agent/PhoneBox.Agent/Config.cs` (DisplayConfig.Languages).

// The app's own words in the 24 languages the PhoneBox panel ships (DS-21). The translations live in the app's
// string catalog (`App/Resources/Localizable.xcstrings`, table `Localizable`); `Tools/l10n/l10n.py` keeps it in step
// with the sources. See AGENTS.md › Localization.

/// A user-visible text in English, with its interpolated values kept apart so the translation can place them.
///
/// `"Allowed \(tool)"` becomes the catalog key `Allowed %@` with the argument `tool`; two or more values become
/// `%1$@`, `%2$@`, … so a translation can reorder them. Every value is inserted as text (`String(describing:)`).
/// A `%` in the English text of a key with values is written `%%` in the key.
public struct LocalizedText: ExpressibleByStringInterpolation, Hashable, Sendable {
    public let key: String
    public let arguments: [String]

    public init(stringLiteral value: String) {
        key = value
        arguments = []
    }

    public init(stringInterpolation: Interpolation) {
        let parts = stringInterpolation.parts
        let count = parts.reduce(0) { $0 + ($1.isArgument ? 1 : 0) }
        var key = ""
        var arguments: [String] = []
        for part in parts {
            switch part {
            case let .literal(text):
                key += count == 0 ? text : text.replacingOccurrences(of: "%", with: "%%")
            case let .argument(value):
                arguments.append(value)
                key += count == 1 ? "%@" : "%\(arguments.count)$@"
            }
        }
        self.key = key
        self.arguments = arguments
    }

    /// A text already in the catalog's form: `key` with `%@` / `%1$@` placeholders for `arguments`.
    public init(key: String, arguments: [String] = []) {
        self.key = key
        self.arguments = arguments
    }

    public struct Interpolation: StringInterpolationProtocol {
        enum Part {
            case literal(String)
            case argument(String)
            var isArgument: Bool { if case .argument = self { return true } else { return false } }
        }

        var parts: [Part] = []

        public init(literalCapacity: Int, interpolationCount: Int) {}

        public mutating func appendLiteral(_ literal: String) {
            if !literal.isEmpty { parts.append(.literal(literal)) }
        }

        public mutating func appendInterpolation<T>(_ value: T) {
            parts.append(.argument(String(describing: value)))
        }

        public mutating func appendInterpolation(_ value: String) {
            parts.append(.argument(value))
        }
    }
}

/// The English text, translated into the language the app shows now (see `Localization`), with its values in place.
/// A key the catalog does not have stays English.
public func L(_ text: LocalizedText) -> String {
    Localization.string(text)
}

/// Marks an English text for the catalog without translating it yet: for tables and other values built once and
/// shown later (translate them with `L(_:)` where they are shown, so they follow a language change).
public func LT(_ text: LocalizedText) -> LocalizedText {
    text
}

/// The languages and the lookup behind `L(_:)`.
public enum Localization {
    /// The 24 languages of the PhoneBox panel (`www/i18n.js` LANGUAGES), as the agent's `display.language` names them.
    public static let agentLanguages = [
        "en", "tr", "de", "fr", "es", "it", "pt", "pt-BR", "ro", "nl", "pl", "ru",
        "el", "vi", "zh", "ja", "ko", "id", "th", "uk", "hi", "cs", "ar", "zh-Hant",
    ]

    /// The same languages as this app's localizations (lproj names): Portuguese is Portugal's, Chinese is Simplified.
    public static let appLanguages = agentLanguages.map(appLanguage(forAgent:))

    /// The app localization for an agent language code (`pt` → `pt-PT`, `zh` → `zh-Hans`).
    public static func appLanguage(forAgent code: String) -> String {
        switch code {
        case "pt": return "pt-PT"
        case "zh": return "zh-Hans"
        default: return code
        }
    }

    /// The language a host's `/api/config` selects (`display.language`, matched like the agent does, ignoring case),
    /// as an app localization; nil for `auto`, a missing value or a code the panel does not ship.
    public static func hostLanguage(config: JSONValue?) -> String? {
        guard let raw = config?["display"]?["language"]?.stringValue?.trimmingCharacters(in: .whitespaces),
              let code = agentLanguages.first(where: { $0.caseInsensitiveCompare(raw) == .orderedSame })
        else { return nil }
        return appLanguage(forAgent: code)
    }

    /// The locale for dates and numbers shown in the app's language (the override language's, else the phone's).
    public static var locale: Locale {
        _ = changes.count
        return overrideLanguage.map { Locale(identifier: $0) } ?? .current
    }

    /// Whether text in this language runs right to left.
    public static func isRightToLeft(_ language: String) -> Bool {
        Locale.Language(identifier: language).characterDirection == .rightToLeft
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var override: (language: String, bundle: Bundle)?
    nonisolated(unsafe) private static var bundleProvider: () -> Bundle = { Bundle.main }

    /// The language chosen over the system's (a host's `display.language`), or nil to follow the system.
    public static var overrideLanguage: String? {
        lock.lock(); defer { lock.unlock() }
        return override?.language
    }

    /// Shows the app in `language` (an app localization such as `de` or `pt-PT`) instead of the system's language;
    /// nil, or a language the app has no localization for, follows the system again. Returns whether it changed.
    @discardableResult
    public static func setOverrideLanguage(_ language: String?) -> Bool {
        let base = bundle(in: nil)
        let next = language.flatMap { lang in
            base.path(forResource: lang, ofType: "lproj").flatMap(Bundle.init(path:)).map { (lang, $0) }
        }
        lock.lock()
        guard override?.language != next?.0 else { lock.unlock(); return false }
        override = next
        lock.unlock()
        // Views that showed `L(_:)` texts read `changes`, so they draw again in the new language. Told after the
        // current update, since this is called while SwiftUI computes a view.
        DispatchQueue.main.async { changes.changed() }
        return true
    }

    nonisolated(unsafe) private static var windowLanguages: [String: String?] = [:]

    /// The language one window asks for (`nil`: the system's). `L(_:)` texts are app-wide, so with several windows
    /// (iPad) the app follows a language only while every open window asks for the same one; else the system's.
    /// Returns the language now in force.
    @discardableResult
    public static func setOverrideLanguage(_ language: String?, window: String) -> String? {
        lock.lock()
        windowLanguages[window] = .some(language)
        let common = commonLanguage(Array(windowLanguages.values))
        lock.unlock()
        setOverrideLanguage(common)
        return common
    }

    /// A window closed: its language no longer counts.
    public static func removeWindow(_ window: String) {
        lock.lock()
        guard windowLanguages.removeValue(forKey: window) != nil else { lock.unlock(); return }
        let common = commonLanguage(Array(windowLanguages.values))
        lock.unlock()
        setOverrideLanguage(common)
    }

    /// The language all of `languages` ask for, or nil when one asks for none or two differ (the All Computers
    /// overview shows several computers, and an iPad can show several windows).
    public static func commonLanguage(_ languages: [String?]) -> String? {
        guard let first = languages.first, let language = first,
              languages.allSatisfy({ $0 == language }) else { return nil }
        return language
    }

    /// Counts language changes; reading it (every `L(_:)` does) makes a SwiftUI view that shows a text depend on it.
    public static let changes = LanguageChanges()

    /// The bundle whose lproj folders hold the translations (the app's main bundle; tests may give another).
    public static func setBundle(_ provider: @escaping () -> Bundle) {
        lock.lock(); defer { lock.unlock() }
        bundleProvider = provider
        override = nil
        windowLanguages = [:]
        sourceTable = nil
    }

    /// The bundle the app's texts come from now: the override language's lproj, or the main bundle.
    public static var currentBundle: Bundle { bundle(in: overrideLanguageBundle) }

    /// The override language's lproj bundle, or nil while the app follows the system.
    public static var overrideLanguageBundle: Bundle? {
        lock.lock(); defer { lock.unlock() }
        return override?.bundle
    }

    private static func bundle(in lproj: Bundle?) -> Bundle {
        if let lproj { return lproj }
        lock.lock(); defer { lock.unlock() }
        return bundleProvider()
    }

    /// Shows every `L(_:)` text in the pseudo-language (`pseudo(_:)`): the truncation check. Set at launch.
    nonisolated(unsafe) public static var pseudoLanguage = false
    nonisolated(unsafe) private static var sourceTable: [String: String]?

    /// Translates `text` and puts its values in place.
    public static func string(_ text: LocalizedText) -> String {
        _ = changes.count
        if pseudoLanguage {
            // The English table as built, read directly so the system's own pseudo-language flags (which do not keep
            // `%@`) never touch it; a text the catalog lacks stays plain, so a missed text shows.
            let table = pseudoSourceTable()
            return fill(table[text.key].map(pseudo) ?? text.key, with: text.arguments)
        }
        let bundle = currentBundle
        let format = bundle.localizedString(forKey: text.key, value: text.key, table: "Localizable")
        // In a right-to-left language each value is a first-strong isolate, so a path or name written left to right
        // keeps its own order inside the sentence (as the PhoneBox panel's `t()` does).
        let language = overrideLanguage ?? bundle.preferredLocalizations.first ?? "en"
        let arguments = isRightToLeft(language) ? text.arguments.map { "\u{2068}" + $0 + "\u{2069}" } : text.arguments
        return fill(format, with: arguments)
    }

    private static func pseudoSourceTable() -> [String: String] {
        lock.lock(); defer { lock.unlock() }
        if let sourceTable { return sourceTable }
        let path = bundleProvider().path(forResource: "Localizable", ofType: "strings", inDirectory: nil,
                                         forLocalization: "en")
        let table = path.flatMap { NSDictionary(contentsOfFile: $0) as? [String: String] } ?? [:]
        sourceTable = table
        return table
    }

    /// Puts `arguments` into `format`'s `%@` / `%n$@` placeholders (`%%` is a percent sign). Without arguments the
    /// text is returned as it is.
    public static func fill(_ format: String, with arguments: [String]) -> String {
        guard !arguments.isEmpty else { return format }
        var out = ""
        var next = 0
        var i = format.startIndex
        while i < format.endIndex {
            let c = format[i]
            guard c == "%" else { out.append(c); i = format.index(after: i); continue }
            let rest = format[format.index(after: i)...]
            if rest.hasPrefix("%") { out.append("%"); i = format.index(i, offsetBy: 2); continue }
            if rest.hasPrefix("@") {
                out += next < arguments.count ? arguments[next] : ""
                next += 1
                i = format.index(i, offsetBy: 2)
                continue
            }
            let digits = rest.prefix { $0.isASCII && $0.isNumber }
            let after = rest.dropFirst(digits.count)
            if !digits.isEmpty, after.hasPrefix("$@"), let n = Int(digits) {
                out += n >= 1 && n <= arguments.count ? arguments[n - 1] : ""
                i = format.index(i, offsetBy: 1 + digits.count + 2)
                continue
            }
            out.append(c)
            i = format.index(after: i)
        }
        return out
    }

    /// The pseudo-language for the truncation check (`-NDPPseudoLanguage YES`): every letter accented, the text about
    /// 40 % longer and bracketed (`[Ƥàîŕ à Çöɱƥûţéŕ ·····]`) so a cut-off end shows, placeholders and `%%` kept.
    public static func pseudo(_ text: String) -> String {
        let accents: [Character: Character] = [
            "a": "à", "b": "ƀ", "c": "ç", "d": "ð", "e": "é", "f": "ƒ", "g": "ĝ", "h": "ĥ", "i": "î", "j": "ĵ", "k": "ķ",
            "l": "ļ", "m": "ɱ", "n": "ñ", "o": "ö", "p": "þ", "r": "ŕ", "s": "š", "t": "ţ", "u": "û", "w": "ŵ", "y": "ý",
            "z": "ž", "A": "Å", "B": "Ɓ", "C": "Ç", "D": "Ð", "E": "É", "G": "Ĝ", "H": "Ĥ", "I": "Î", "J": "Ĵ", "K": "Ķ",
            "L": "Ļ", "N": "Ñ", "O": "Ö", "P": "Þ", "R": "Ŕ", "S": "Š", "T": "Ţ", "U": "Û", "W": "Ŵ", "Y": "Ý", "Z": "Ž",
        ]
        var out = ""
        var letters = 0
        var i = text.startIndex
        while i < text.endIndex {
            let c = text[i]
            if c == "%" {
                // copy a placeholder (%@, %12$@) or %% unchanged
                var j = text.index(after: i)
                while j < text.endIndex, text[j].isASCII, text[j].isNumber || text[j] == "$" { j = text.index(after: j) }
                if j < text.endIndex, text[j] == "@" || text[j] == "%" { j = text.index(after: j) }
                out += text[i..<j]
                i = j
                continue
            }
            if c.isLetter { letters += 1 }
            out.append(accents[c] ?? c)
            i = text.index(after: i)
        }
        guard letters > 0 else { return text }
        return "[" + out + " " + String(repeating: "·", count: max(2, letters * 2 / 5)) + "]"
    }

    /// The placeholders in a catalog text, normalised to their argument numbers (`%@` counts up from 1), for checks.
    public static func placeholders(in format: String) -> [Int] {
        var result: [Int] = []
        var next = 1
        var i = format.startIndex
        while i < format.endIndex {
            guard format[i] == "%" else { i = format.index(after: i); continue }
            let rest = format[format.index(after: i)...]
            if rest.hasPrefix("%") { i = format.index(i, offsetBy: 2); continue }
            if rest.hasPrefix("@") { result.append(next); next += 1; i = format.index(i, offsetBy: 2); continue }
            let digits = rest.prefix { $0.isASCII && $0.isNumber }
            if !digits.isEmpty, rest.dropFirst(digits.count).hasPrefix("$@"), let n = Int(digits) {
                result.append(n)
                i = format.index(i, offsetBy: 1 + digits.count + 2)
                continue
            }
            result.append(-1) // anything else is not a placeholder this app uses
            i = format.index(after: i)
        }
        return result.sorted()
    }
}

/// Observable: the number of times the app's language changed (see `Localization.changes`).
public final class LanguageChanges: Observable, @unchecked Sendable {
    private let registrar = ObservationRegistrar()
    private let lock = NSLock()
    private var value = 0

    public var count: Int {
        registrar.access(self, keyPath: \.count)
        lock.lock(); defer { lock.unlock() }
        return value
    }

    func changed() {
        registrar.withMutation(of: self, keyPath: \.count) {
            lock.lock(); value += 1; lock.unlock()
        }
    }
}
