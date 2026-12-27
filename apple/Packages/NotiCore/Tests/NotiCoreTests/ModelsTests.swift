import Foundation
import Testing
@testable import NotiCore

@Suite("Models")
struct ModelsTests {
    // MARK: AlertLevel / ChannelStatus

    @Test func alertLevelLenientAcceptsKnownValuesCaseInsensitively() {
        #expect(AlertLevel(lenient: "red") == .red)
        #expect(AlertLevel(lenient: "YELLOW") == .yellow)
        #expect(AlertLevel(lenient: " green ") == .green)
    }

    @Test func alertLevelLenientFallsBackToGreen() {
        #expect(AlertLevel(lenient: nil) == .green)
        #expect(AlertLevel(lenient: "") == .green)
        #expect(AlertLevel(lenient: "critical") == .green)
    }

    @Test func channelStatusMirrorsAlertLevel() {
        #expect(ChannelStatus(.red) == .red)
        #expect(ChannelStatus(.yellow) == .yellow)
        #expect(ChannelStatus(.green) == .green)
    }

    // MARK: LocalChannel

    @Test func localChannelIsSnoozedOnlyStrictlyBeforeUntil() throws {
        let now = Date(timeIntervalSince1970: 10_000)
        var channel = Fixture.channel("wh_a")
        #expect(channel.isSnoozed(at: now) == false)

        channel.snoozedUntil = now.addingTimeInterval(60)
        #expect(channel.isSnoozed(at: now) == true)

        channel.snoozedUntil = now
        #expect(channel.isSnoozed(at: now) == false)

        channel.snoozedUntil = now.addingTimeInterval(-60)
        #expect(channel.isSnoozed(at: now) == false)
    }

    @Test func localChannelIdentityIsHookToken() {
        let channel = Fixture.channel("wh_identity")
        #expect(channel.id == "wh_identity")
        #expect(channel.lastLevel == .idle)
        #expect(channel.lastMessage == nil)
        #expect(channel.lastEventAt == nil)
    }

    // MARK: RemoteChannel wire format

    @Test func remoteChannelDecodesSnakeCaseUnixSeconds() throws {
        let json = """
        {"hook_token":"wh_abc","webhook_url":"https://api.example.test/h/wh_abc",
         "name":"Prod","snoozed_until":1766950000,"created_at":1766900000}
        """
        let channel = try JSONDecoder().decode(RemoteChannel.self, from: Data(json.utf8))
        #expect(channel.hookToken == "wh_abc")
        #expect(channel.webhookURL.absoluteString == "https://api.example.test/h/wh_abc")
        #expect(channel.name == "Prod")
        #expect(channel.snoozedUntil == Date(timeIntervalSince1970: 1_766_950_000))
        #expect(channel.createdAt == Date(timeIntervalSince1970: 1_766_900_000))
    }

    @Test func remoteChannelDecodesNullSnooze() throws {
        let json = """
        {"hook_token":"wh_abc","webhook_url":"https://api.example.test/h/wh_abc",
         "name":"Prod","snoozed_until":null,"created_at":1766900000}
        """
        let channel = try JSONDecoder().decode(RemoteChannel.self, from: Data(json.utf8))
        #expect(channel.snoozedUntil == nil)
    }

    @Test func remoteChannelEncodesExactWireShape() throws {
        let channel = RemoteChannel(
            hookToken: "wh_abc",
            webhookURL: try #require(URL(string: "https://api.example.test/h/wh_abc")),
            name: "Prod",
            snoozedUntil: nil,
            createdAt: Date(timeIntervalSince1970: 1_766_900_000)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(channel)
        #expect(String(decoding: data, as: UTF8.self) ==
            #"{"created_at":1766900000,"hook_token":"wh_abc","name":"Prod","snoozed_until":null,"webhook_url":"https:\/\/api.example.test\/h\/wh_abc"}"#)
    }

    // MARK: PushPayload

    private static let eventIDString = "6F1C2B2E-1D2A-4C4B-9E7A-0B1C2D3E4F50"

    private func userInfo(noti: [String: Any]?, aps: Any? = ["alert": ["title": "Prod", "body": "Down"]]) -> [AnyHashable: Any] {
        var info: [AnyHashable: Any] = [:]
        if let noti { info["noti"] = noti }
        if let aps { info["aps"] = aps }
        return info
    }

    private func validNoti(url: String? = "https://example.test/logs") -> [String: Any] {
        var noti: [String: Any] = [
            "event_id": Self.eventIDString,
            "hook_token": "wh_abc",
            "channel_name": "Prod",
            "level": "red",
            "sent_at": 1_766_900_123,
        ]
        if let url { noti["url"] = url }
        return noti
    }

    @Test func pushPayloadParsesValidNotification() throws {
        let now = Date(timeIntervalSince1970: 1_766_900_200)
        let event = try #require(PushPayload.event(from: userInfo(noti: validNoti()), now: now))
        #expect(event.id == UUID(uuidString: Self.eventIDString))
        #expect(event.hookToken == "wh_abc")
        #expect(event.channelName == "Prod")
        #expect(event.level == .red)
        #expect(event.title == "Prod")
        #expect(event.body == "Down")
        #expect(event.url == URL(string: "https://example.test/logs"))
        #expect(event.receivedAt == Date(timeIntervalSince1970: 1_766_900_123))
        #expect(event.isRead == false)
    }

    @Test func pushPayloadUsesNowWhenSentAtIsMissing() throws {
        var noti = validNoti()
        noti["sent_at"] = nil
        let now = Date(timeIntervalSince1970: 42)
        let event = try #require(PushPayload.event(from: userInfo(noti: noti), now: now))
        #expect(event.receivedAt == now)
    }

    @Test func pushPayloadAcceptsFractionalSentAt() throws {
        var noti = validNoti()
        noti["sent_at"] = 1_766_900_123.5
        let event = try #require(PushPayload.event(from: userInfo(noti: noti), now: .distantPast))
        #expect(event.receivedAt == Date(timeIntervalSince1970: 1_766_900_123.5))
    }

    @Test func pushPayloadKeepsOnlyHTTPURLs() throws {
        let now = Date(timeIntervalSince1970: 1)
        let secure = try #require(PushPayload.event(from: userInfo(noti: validNoti(url: "https://a.test/x")), now: now))
        #expect(secure.url != nil)
        let plain = try #require(PushPayload.event(from: userInfo(noti: validNoti(url: "http://a.test/x")), now: now))
        #expect(plain.url != nil)
        let script = try #require(PushPayload.event(from: userInfo(noti: validNoti(url: "javascript:alert(1)")), now: now))
        #expect(script.url == nil)
        let file = try #require(PushPayload.event(from: userInfo(noti: validNoti(url: "file:///etc/passwd")), now: now))
        #expect(file.url == nil)
        let none = try #require(PushPayload.event(from: userInfo(noti: validNoti(url: nil)), now: now))
        #expect(none.url == nil)
    }

    @Test func pushPayloadNormalisesUnknownLevelToGreen() throws {
        var noti = validNoti()
        noti["level"] = "purple"
        let event = try #require(PushPayload.event(from: userInfo(noti: noti), now: .distantPast))
        #expect(event.level == .green)
    }

    @Test func pushPayloadUsesStringAlertAsBodyWithChannelTitle() throws {
        let info = userInfo(noti: validNoti(), aps: ["alert": "Plain text"])
        let event = try #require(PushPayload.event(from: info, now: .distantPast))
        #expect(event.title == "Prod")
        #expect(event.body == "Plain text")
    }

    @Test func pushPayloadWithoutAlertUsesChannelNameAndEmptyBody() throws {
        let info = userInfo(noti: validNoti(), aps: ["sound": "default"])
        let event = try #require(PushPayload.event(from: info, now: .distantPast))
        #expect(event.title == "Prod")
        #expect(event.body == "")
    }

    @Test func pushPayloadRejectsMissingOrInvalidNotiFields() {
        let now = Date.distantPast
        #expect(PushPayload.event(from: userInfo(noti: nil), now: now) == nil)

        var badID = validNoti(); badID["event_id"] = "not-a-uuid"
        #expect(PushPayload.event(from: userInfo(noti: badID), now: now) == nil)

        var noID = validNoti(); noID["event_id"] = nil
        #expect(PushPayload.event(from: userInfo(noti: noID), now: now) == nil)

        var emptyToken = validNoti(); emptyToken["hook_token"] = ""
        #expect(PushPayload.event(from: userInfo(noti: emptyToken), now: now) == nil)

        var noName = validNoti(); noName["channel_name"] = nil
        #expect(PushPayload.event(from: userInfo(noti: noName), now: now) == nil)
    }

    // MARK: NotiConfig

    private let validInfo: [String: Any] = [
        "NotiAPIBaseURL": "https://api.example.test",
        "NotiAppGroup": "group.example.noti",
        "NotiAPNsEnvironment": "sandbox",
    ]

    @Test func notiConfigReadsAllKeys() throws {
        let config = try NotiConfig(info: validInfo, bundleID: Fixture.exampleBundleID)
        #expect(config.apiBaseURL == URL(string: "https://api.example.test"))
        #expect(config.appGroup == "group.example.noti")
        #expect(config.apnsEnvironment == "sandbox")
        #expect(config.bundleID == Fixture.exampleBundleID)
    }

    @Test func notiConfigReportsMissingKey() throws {
        var info = validInfo
        info["NotiAppGroup"] = nil
        #expect(throws: NotiConfigError.missing("NotiAppGroup")) {
            try NotiConfig(info: info, bundleID: Fixture.exampleBundleID)
        }
    }

    @Test func notiConfigReportsMissingBundleID() throws {
        #expect(throws: NotiConfigError.missing("CFBundleIdentifier")) {
            try NotiConfig(info: validInfo, bundleID: nil)
        }
    }

    @Test func notiConfigRejectsInvalidValues() throws {
        var emptyURL = validInfo; emptyURL["NotiAPIBaseURL"] = ""
        #expect(throws: NotiConfigError.missing("NotiAPIBaseURL")) {
            try NotiConfig(info: emptyURL, bundleID: Fixture.exampleBundleID)
        }
        var ftpURL = validInfo; ftpURL["NotiAPIBaseURL"] = "ftp://api.example.test"
        #expect(throws: NotiConfigError.invalid("NotiAPIBaseURL")) {
            try NotiConfig(info: ftpURL, bundleID: Fixture.exampleBundleID)
        }
        var env = validInfo; env["NotiAPNsEnvironment"] = "staging"
        #expect(throws: NotiConfigError.invalid("NotiAPNsEnvironment")) {
            try NotiConfig(info: env, bundleID: Fixture.exampleBundleID)
        }
    }
}
