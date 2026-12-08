import Foundation
import Observation
import XCTest
@testable import DeskPanelKit

/// S18 (DS-21): the catalog keys `L(_:)` builds, the lookup in a chosen language, the language a host's config
/// selects, and the app's string catalogs (every key in all 24 languages with the same placeholders).
final class LocalizationTests: XCTestCase {
    override func tearDown() {
        Localization.setBundle { Bundle.main }
        super.tearDown()
    }

    func testKeysFromInterpolation() {
        let plain: LocalizedText = "Pair a Computer"
        XCTAssertEqual(plain.key, "Pair a Computer")
        XCTAssertEqual(plain.arguments, [])

        let tool = "Bash"
        let one: LocalizedText = "Allowed \(tool)"
        XCTAssertEqual(one.key, "Allowed %@")
        XCTAssertEqual(one.arguments, ["Bash"])

        let n = 3, name = "Studio PC"
        let two: LocalizedText = "\(n) prompts on \(name)"
        XCTAssertEqual(two.key, "%1$@ prompts on %2$@")
        XCTAssertEqual(two.arguments, ["3", "Studio PC"])

        let percent: LocalizedText = "Battery \(n)%"
        XCTAssertEqual(percent.key, "Battery %@%%")
        let bare: LocalizedText = "100% done"
        XCTAssertEqual(bare.key, "100% done") // no values: the text is not a format
    }

    func testEnglishWithoutCatalog() {
        let n = 2
        XCTAssertEqual(L("Allowed \("Bash")"), "Allowed Bash")
        XCTAssertEqual(L("Battery \(n)%"), "Battery 2%")
        XCTAssertEqual(L("100% done"), "100% done")
        XCTAssertEqual(L(LT("\(n) of \(5)")), "2 of 5")
    }

    func testFillReordersAndKeepsPercent() {
        XCTAssertEqual(Localization.fill("%2$@ auf %1$@", with: ["A", "B"]), "B auf A")
        XCTAssertEqual(Localization.fill("%@ %%", with: ["7"]), "7 %")
        XCTAssertEqual(Localization.fill("50%", with: []), "50%")
        XCTAssertEqual(Localization.placeholders(in: "%2$@ – %1$@ %%"), [1, 2])
        XCTAssertEqual(Localization.placeholders(in: "%@ and %@"), [1, 2])
        XCTAssertEqual(Localization.placeholders(in: "%d"), [-1])
    }

    func testPseudoLanguageKeepsPlaceholders() {
        XCTAssertEqual(Localization.pseudo("Pair"), "[Þàîŕ ··]")
        let p = Localization.pseudo("%1$@ prompts on %2$@ (%%)")
        XCTAssertTrue(p.hasPrefix("[%1$@ þŕöɱþţš öñ %2$@ (%%) "), p)
        XCTAssertEqual(Localization.placeholders(in: p).filter { $0 > 0 }, [1, 2])
        XCTAssertEqual(Localization.fill(p, with: ["3", "PC"]).prefix(18), "[3 þŕöɱþţš öñ PC (")
        XCTAssertEqual(Localization.pseudo("•"), "•")
    }

    func testHostLanguage() {
        func config(_ language: String?) -> JSONValue {
            var display: [String: JSONValue] = [:]
            if let language { display["language"] = .string(language) }
            return .object(["display": .object(display)])
        }
        XCTAssertNil(Localization.hostLanguage(config: nil))
        XCTAssertNil(Localization.hostLanguage(config: config(nil)))
        XCTAssertNil(Localization.hostLanguage(config: config("auto")))
        XCTAssertNil(Localization.hostLanguage(config: config("xx")))
        XCTAssertEqual(Localization.hostLanguage(config: config("de")), "de")
        XCTAssertEqual(Localization.hostLanguage(config: config("PT-br")), "pt-BR")
        XCTAssertEqual(Localization.hostLanguage(config: config("pt")), "pt-PT")
        XCTAssertEqual(Localization.hostLanguage(config: config("zh")), "zh-Hans")
        XCTAssertEqual(Localization.hostLanguage(config: config(" zh-hant ")), "zh-Hant")
        XCTAssertEqual(Localization.agentLanguages.count, 24)
        XCTAssertTrue(Localization.isRightToLeft("ar"))
        XCTAssertFalse(Localization.isRightToLeft("de"))
    }

    func testOverrideLanguageLooksUpItsLproj() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("l10n-\(UUID().uuidString).bundle")
        let de = root.appendingPathComponent("de.lproj")
        let en = root.appendingPathComponent("en.lproj")
        try FileManager.default.createDirectory(at: de, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: en, withIntermediateDirectories: true)
        // English is the source language: its table holds each key as its own text, as the built app's does
        try #""Allowed %@" = "Allowed %@";"#.write(to: en.appendingPathComponent("Localizable.strings"),
                                                   atomically: true, encoding: .utf8)
        try #"""
        "Allowed %@" = "%@ erlaubt";
        "%1$@ prompts on %2$@" = "Auf %2$@: %1$@ Anfragen";
        """#.write(to: de.appendingPathComponent("Localizable.strings"), atomically: true, encoding: .utf8)
        let ar = root.appendingPathComponent("ar.lproj")
        try FileManager.default.createDirectory(at: ar, withIntermediateDirectories: true)
        try #""Allowed %@" = "مسموح %@";"#.write(to: ar.appendingPathComponent("Localizable.strings"),
                                                atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: root) }
        let bundle = try XCTUnwrap(Bundle(url: root))
        Localization.setBundle { bundle }

        XCTAssertTrue(Localization.setOverrideLanguage("de"))
        XCTAssertFalse(Localization.setOverrideLanguage("de"))
        XCTAssertEqual(Localization.overrideLanguage, "de")
        XCTAssertEqual(L("Allowed \("Bash")"), "Bash erlaubt")
        XCTAssertEqual(L("\(3) prompts on \("Studio PC")"), "Auf Studio PC: 3 Anfragen")
        XCTAssertEqual(L("Not in the table"), "Not in the table")

        // right to left: each value is isolated so "src/*" keeps its order inside Arabic text
        XCTAssertTrue(Localization.setOverrideLanguage("ar"))
        XCTAssertEqual(L("Allowed \("src/*")"), "مسموح \u{2068}src/*\u{2069}")
        XCTAssertEqual(L("Not in the table"), "Not in the table")

        // a language without an lproj follows the system again
        Localization.setOverrideLanguage("fr")
        XCTAssertNil(Localization.overrideLanguage)
        XCTAssertEqual(L("Allowed \("Bash")"), "Allowed Bash")

        // the pseudo-language: catalog texts accented and bracketed with their values in place, others plain
        Localization.pseudoLanguage = true
        defer { Localization.pseudoLanguage = false }
        XCTAssertEqual(L("Allowed \("Bash")"), "[Åļļöŵéð Bash ··]")
        XCTAssertEqual(L("Not in the table"), "Not in the table")
    }

    /// A view that showed an `L(_:)` text is told when the language changes, so it draws again in the new one.
    func testReadingATextObservesLanguageChanges() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("l10n-\(UUID().uuidString).bundle")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("de.lproj"),
                                                withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let bundle = try XCTUnwrap(Bundle(url: root))
        Localization.setBundle { bundle }

        let told = expectation(description: "language change observed")
        withObservationTracking {
            _ = L("Pair a Computer")
        } onChange: {
            told.fulfill()
        }
        XCTAssertTrue(Localization.setOverrideLanguage("de"))
        wait(for: [told], timeout: 2)
    }

    // MARK: - The app's catalogs

    private static var repoRoot: URL {
        // …/Packages/DeskPanelKit/Tests/DeskPanelKitTests/LocalizationTests.swift
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    func testCatalogsHaveEveryKeyInAllLanguagesWithTheSamePlaceholders() throws {
        let languages = Localization.appLanguages.filter { $0 != "en" }
        XCTAssertEqual(languages.count, 23)
        for name in ["Localizable", "InfoPlist"] {
            let url = Self.repoRoot.appendingPathComponent("App/Resources/\(name).xcstrings")
            let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
            XCTAssertEqual(catalog?["sourceLanguage"] as? String, "en")
            let strings = try XCTUnwrap(catalog?["strings"] as? [String: [String: Any]], name)
            XCTAssertFalse(strings.isEmpty, name)
            var problems: [String] = []
            for (key, entry) in strings {
                let localizations = entry["localizations"] as? [String: [String: Any]] ?? [:]
                // InfoPlist keys are Info.plist keys; their English text is the "en" entry
                let english = name == "InfoPlist"
                    ? ((localizations["en"]?["stringUnit"] as? [String: Any])?["value"] as? String) : key
                guard let english else { problems.append("\(name): \(key) has no English text"); continue }
                let want = Localization.placeholders(in: english).filter { $0 > 0 }
                for language in languages {
                    let unit = localizations[language]?["stringUnit"] as? [String: Any]
                    guard unit?["state"] as? String == "translated", let value = unit?["value"] as? String,
                          !value.isEmpty
                    else { problems.append("\(name): \(key) has no \(language) translation"); continue }
                    let got = Localization.placeholders(in: value).filter { $0 > 0 }
                    if got != want { problems.append("\(name): \(key) \(language) placeholders \(got) != \(want)") }
                }
            }
            XCTAssertTrue(problems.isEmpty, problems.prefix(40).joined(separator: "\n"))
        }
    }

    #if os(macOS)
    /// Every text the sources use is in the catalog, and no source text breaks the extraction rules
    /// (`Tools/l10n/l10n.py check`, the same rules the catalog is kept with).
    func testSourcesAreCoveredByTheCatalog() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", Self.repoRoot.appendingPathComponent("Tools/l10n/l10n.py").path, "check"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, String(output.suffix(4000)))
    }
    #endif
}
