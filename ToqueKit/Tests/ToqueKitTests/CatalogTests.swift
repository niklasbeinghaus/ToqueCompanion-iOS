import Foundation
import XCTest
@testable import ToqueKit

/// The app's String Catalog (Shared/Localizable.xcstrings, compiled into the app and the widget) must have English,
/// German and French for every key, and every sentence ToqueKit can produce must be in it.
final class CatalogTests: XCTestCase {
    static let languages = ["en", "de", "fr"]

    private static var catalogURL: URL {
        // ToqueKit/Tests/ToqueKitTests/CatalogTests.swift -> the project root is four folders up.
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Shared/Localizable.xcstrings")
    }

    private func catalog() throws -> [String: Any] {
        let data = try Data(contentsOf: Self.catalogURL)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func entries() throws -> [String: [String: Any]] {
        let strings = try XCTUnwrap(try catalog()["strings"] as? [String: [String: Any]])
        return strings
    }

    func testEveryKeyHasEnglishGermanAndFrench() throws {
        let strings = try entries()
        XCTAssertFalse(strings.isEmpty)
        for (key, entry) in strings.sorted(by: { $0.key < $1.key }) {
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any], key)
            for language in Self.languages {
                let loc = try XCTUnwrap(localizations[language] as? [String: Any], "\(key) has no \(language)")
                let unit = try XCTUnwrap(loc["stringUnit"] as? [String: Any], "\(key) has no \(language) stringUnit")
                let value = try XCTUnwrap(unit["value"] as? String, "\(key) \(language)")
                XCTAssertFalse(value.trimmingCharacters(in: .whitespaces).isEmpty, "\(key) is empty in \(language)")
            }
        }
    }

    func testPlaceholdersMatchInEveryLanguage() throws {
        for (key, entry) in try entries() {
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any], key)
            let english = try value(localizations, "en", key)
            for language in ["de", "fr"] {
                let translated = try value(localizations, language, key)
                XCTAssertEqual(placeholders(english), placeholders(translated), "\(key) in \(language)")
            }
        }
    }

    func testEverySentenceToqueKitCanProduceIsInTheCatalog() throws {
        let strings = try entries()
        for key in Self.producibleKeys() {
            XCTAssertNotNil(strings[key], "missing from the catalog: \(key)")
        }
    }

    // MARK: helpers

    private func value(_ localizations: [String: Any], _ language: String, _ key: String) throws -> String {
        let loc = try XCTUnwrap(localizations[language] as? [String: Any], "\(key) has no \(language)")
        let unit = try XCTUnwrap(loc["stringUnit"] as? [String: Any], "\(key) has no \(language) stringUnit")
        return try XCTUnwrap(unit["value"] as? String, "\(key) \(language)")
    }

    /// The placeholders of a sentence, in order (%@ and %lld), so a translation cannot drop a value.
    private func placeholders(_ text: String) -> [String] {
        var found: [String] = []
        var rest = Substring(text)
        while let range = rest.range(of: "%") {
            let tail = rest[range.upperBound...]
            if tail.hasPrefix("@") { found.append("%@") }
            if tail.hasPrefix("lld") { found.append("%lld") }
            rest = tail
        }
        return found
    }

    /// Every catalog key that RobotText can return, from every code it knows and some it does not.
    static func producibleKeys() -> Set<String> {
        var keys = Set<String>()
        func collect(_ text: UIText) {
            if let key = text.key { keys.insert(key) }
            text.args.forEach(collect)
        }
        let codes = ["OFFLINE", "ARMING", "READY", "LOST", "??"]
        codes.forEach { collect(RobotText.link($0)) }
        ["MANUAL", "KNEAD", "STEAM", "TOAST", "", "NEW"].forEach { collect(RobotText.jobKind(kind: $0, kindLabel: "")) }
        ["STARTING", "RUNNING", "STOPPING", "PAUSED", "FINISHED", "ABORTED", "??"].forEach { collect(RobotText.jobState($0)) }
        ["USER", "LID", "SAFETY", ""].forEach { collect(RobotText.pausedNote(reason: $0)) }
        for code in ["weigh", "hand", "launch", "hot_blend", "resume", "finish", "??"] {
            for language in ["fr", "de", "en", "it"] {
                if let text = RobotText.waiting(code, language: language) { collect(text) }
            }
        }
        for code in refusalCodes { collect(RobotText.refusal(code: code, message: "")) }
        collect(RobotText.refusal(code: "??", message: "message"))
        collect(RobotText.refusal(code: "??", message: ""))
        collect(RobotText.permission(code: "", reason: ""))
        let errors: [ToqueError] = [
            .http(status: 409, code: "x", message: ""), .decoding(""), .transport(""), .robotNotProven,
            .robotIdMismatch, .notPaired, .invalidConfig,
        ]
        collect(RobotText.notConfirmed())
        for error in errors {
            collect(RobotText.error(error))
            collect(RobotText.unreachable(error))
            collect(RobotText.pauseFailed(error))
        }
        return keys
    }

    static let refusalCodes = [
        "hot_blend", "heated_speed", "temp_range", "bowl_removed", "lid_opened", "lid_opened_during_pause",
        "not_paused", "pause_unknown", "safety", "link", "busy", "fault", "clock", "past", "standing_too_long",
        "late", "changed", "early", "no_schedule", "read_only", "unsupported", "timeout", "no_answer",
        "not_found", "bad_request",
    ]
}
