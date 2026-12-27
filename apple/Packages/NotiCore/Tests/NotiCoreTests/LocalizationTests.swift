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

    @Test func catalogHasHungarianAndEnglishForEverySpecKey() throws {
        let catalog = try catalog()
        #expect(catalog["sourceLanguage"] as? String == "en")
        for key in Self.specKeys {
            let hu = try value(key, language: "hu", in: catalog)
            let en = try value(key, language: "en", in: catalog)
            #expect(hu?.isEmpty == false, "hu missing for \(key)")
            #expect(en?.isEmpty == false, "en missing for \(key)")
        }
    }

    @Test func catalogHasHungarianAndEnglishForEveryExtraKey() throws {
        let catalog = try catalog()
        for key in Self.extraKeys {
            #expect(try value(key, language: "hu", in: catalog)?.isEmpty == false, "hu missing for \(key)")
            #expect(try value(key, language: "en", in: catalog)?.isEmpty == false, "en missing for \(key)")
        }
    }

    @Test func spotCheckedSpecValuesMatchTheTable() throws {
        let catalog = try catalog()
        #expect(try value("summary.24h", language: "hu", in: catalog) == "24 ÓRA")
        #expect(try value("summary.24h", language: "en", in: catalog) == "24H")
        #expect(try value("snooze.untilFormat", language: "hu", in: catalog) == "%@-IG")
        #expect(try value("snooze.untilFormat", language: "en", in: catalog) == "UNTIL %@")
        #expect(try value("snooze.8h", language: "hu", in: catalog) == "8Ó")
    }

    @Test func compiledBundleContainsBothLanguagesAndResolvesThem() throws {
        let bundle = Bundle.module
        #expect(bundle.localizations.contains("hu"))
        #expect(bundle.localizations.contains("en"))

        let hu = try #require(bundle.path(forResource: "hu", ofType: "lproj").flatMap(Bundle.init(path:)))
        let en = try #require(bundle.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:)))
        #expect(hu.localizedString(forKey: "snooze.8h", value: "MISSING", table: nil) == "8Ó")
        #expect(en.localizedString(forKey: "snooze.8h", value: "MISSING", table: nil) == "8H")
        #expect(hu.localizedString(forKey: "remaining.hoursMinutes", value: "MISSING", table: nil) == "%ldÓ %02ldP")
        #expect(en.localizedString(forKey: "remaining.hoursMinutes", value: "MISSING", table: nil) == "%ldH %02ldM")
    }

    @Test func l10nFormatSubstitutesArguments() {
        #expect(L10n.format("snooze.untilFormat", "14:30").contains("14:30"))
        #expect(L10n.string("app.name").isEmpty == false)
    }

    @Test func everyAPIErrorHasAUserFacingMessage() {
        let errors: [NotiAPIError] = [
            .unauthorized, .notFound, .gone, .rateLimited(retryAfter: nil), .rateLimited(retryAfter: 12),
            .http(500), .offline, .invalidResponse,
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
