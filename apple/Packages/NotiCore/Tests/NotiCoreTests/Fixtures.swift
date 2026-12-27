import Foundation
import Testing
@testable import NotiCore

/// Shared, deterministic fixtures. Nothing here touches the keychain or the network.
enum Fixture {
    static let exampleBaseURL: URL = {
        guard let url = URL(string: "https://api.example.test") else {
            preconditionFailure("literal URL must parse")
        }
        return url
    }()
    static let exampleBundleID = "com.example.noti"

    static func budapestCalendar() throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Budapest"))
        return calendar
    }

    /// Builds a date from local wall-clock components in the given calendar.
    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0,
                     calendar: Calendar) throws -> Date {
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        return try #require(calendar.date(from: components))
    }

    static func iso(_ string: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: string))
    }

    static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("noti-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func channel(_ token: String, name: String? = nil, createdAt: Date = Date(timeIntervalSince1970: 1_000)) -> LocalChannel {
        LocalChannel(
            hookToken: token,
            name: name ?? "Channel \(token)",
            webhookURL: exampleBaseURL.appendingPathComponent("h/\(token)"),
            createdAt: createdAt
        )
    }

    static func event(
        hookToken: String,
        level: AlertLevel = .green,
        receivedAt: Date,
        id: UUID = UUID(),
        title: String = "Title",
        body: String = "Body",
        channelName: String = "Channel"
    ) -> LocalEvent {
        LocalEvent(
            id: id,
            hookToken: hookToken,
            channelName: channelName,
            level: level,
            title: title,
            body: body,
            url: nil,
            receivedAt: receivedAt,
            isRead: false
        )
    }
}
