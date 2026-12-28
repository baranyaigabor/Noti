import Foundation
import Testing
@testable import NotiCore

@Suite("Localization")
struct LocalizationTests {
    /// Every key of SPEC 2.5 (Copy & Localization Table).
    static let specKeys: [String] = [
        "app.name", "summary.24h", "empty.title", "empty.subtitle",
        "action.newChannel", "action.create", "action.copyUrl", "action.copyCurl", "action.copied",
        "action.testPing", "action.done", "action.snooze", "action.delete", "action.deleteChannel",
        "snooze.off", "snooze.15m", "snooze.1h", "snooze.8h", "snooze.tomorrow", "snooze.untilFormat",
        "field.channelName", "delete.confirmTitle", "delete.confirmBody",
        "push.action.snooze15m", "push.action.snooze1h", "push.action.snooze8h",
    ]

    /// Keys added for the logic and error messages (not in SPEC 2.5).
    static let extraKeys: [String] = [
        "remaining.minutes", "remaining.hoursMinutes",
        "error.unauthorized", "error.notFound", "error.gone", "error.rateLimited",
        "error.rateLimitedNoRetry", "error.http", "error.offline", "error.invalidResponse",
        "error.deviceNotRegistered", "error.invalidCode", "error.ownCode", "error.groupFull",
        "platform.ios", "platform.macos", "platform.watchos", "platform.other",
    ]

    private func catalog() throws -> [String: Any] {
        // Tests/NotiCoreTests/LocalizationTests.swift -> Sources/NotiCore/Resources/Localizable.xcstrings
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/NotiCore/Resources/Localizable.xcstrings")
        let data = try Data(contentsOf: source)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return json
    }

    private func value(_ key: String, language: String, in catalog: [String: Any]) throws -> String? {
        let strings = try #require(catalog["strings"] as? [String: Any])
        let entry = try #require(strings[key] as? [String: Any], "missing key \(key)")
        let localizations = try #require(entry["localizations"] as? [String: Any])
        let localization = localizations[language] as? [String: Any]
        let unit = localization?["stringUnit"] as? [String: Any]
        return unit?["value"] as? String
    }

    @Test func catalogHasEnglishForEveryKey() throws {
        let catalog = try catalog()
        #expect(catalog["sourceLanguage"] as? String == "en")
        for key in Self.specKeys + Self.extraKeys {
            #expect(try value(key, language: "en", in: catalog)?.isEmpty == false, "en missing for \(key)")
        }
        #expect(try value("summary.24h", language: "en", in: catalog) == "24H")
        #expect(try value("snooze.untilFormat", language: "en", in: catalog) == "UNTIL %@")
    }

    @Test func appIsEnglishOnly() throws {
        let strings = try #require(try catalog()["strings"] as? [String: [String: Any]])
        for (key, entry) in strings {
            let languages = (entry["localizations"] as? [String: Any])?.keys.sorted()
            #expect(languages == ["en"], "unexpected languages for \(key)")
        }
        #expect(Bundle.module.localizations == ["en"])
        #expect(L10n.string("snooze.8h") == "8H")
        #expect(L10n.format("remaining.hoursMinutes", 1, 5) == "1H 05M")
    }

    @Test func l10nFormatSubstitutesArguments() {
        #expect(L10n.format("snooze.untilFormat", "14:30").contains("14:30"))
        #expect(L10n.string("app.name").isEmpty == false)
    }

    @Test func everyAPIErrorHasAUserFacingMessage() {
        let errors: [NotiAPIError] = [
            .unauthorized, .notFound, .gone, .rateLimited(retryAfter: nil), .rateLimited(retryAfter: 12),
            .http(500), .offline, .invalidResponse,
            .deviceNotRegistered, .invalidCode, .ownCode, .groupFull,
        ]
        for error in errors {
            let message = error.localizedMessage
            #expect(message.isEmpty == false)
            #expect(message.hasPrefix("error.") == false, "untranslated key for \(error)")
        }
        #expect(NotiAPIError.rateLimited(retryAfter: 12).localizedMessage.contains("12"))
        #expect(NotiAPIError.http(503).localizedMessage.contains("503"))
    }
}
