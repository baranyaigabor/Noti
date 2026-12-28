import Foundation
import Testing
@testable import NotiCore

@Suite("Rich push payload")
struct RichPushPayloadTests {
    private func payload(
        alert: Any = ["title": "CPU 96% on home-server", "body": "Above 90% for 5 min", "subtitle": "NodeStats · Critical"],
        noti: [String: Any] = [:]
    ) -> [AnyHashable: Any] {
        var merged: [String: Any] = [
            "event_id": "55555555-5555-4555-8555-555555555555",
            "hook_token": "wh_push",
            "channel_name": "NodeStats",
            "level": "red",
            "sent_at": 1_766_000_000,
        ]
        merged.merge(noti) { _, new in new }
        return ["aps": ["alert": alert], "noti": merged]
    }

    @Test func readsSubtitleCardAndOpenPath() throws {
        let event = try #require(PushPayload.event(from: payload(noti: [
            "card": [
                "template": "metric", "source": "NodeStats", "badge": "CRITICAL", "title": "CPU",
                "value": "96.4%", "label": "CPU USAGE", "bar": ["value": 96.4, "min": 0, "max": 100, "limit": 90, "unit": "%"],
                "image": "https://img.example.test/cpu.png", "open": "Open node",
            ],
            "open_path": "/nodes/7",
        ]), now: Date(timeIntervalSince1970: 0)))

        #expect(event.subtitle == "NodeStats · Critical")
        #expect(event.openPath == "/nodes/7")
        #expect(event.card?.template == .metric)
        #expect(event.card?.value == "96.4%")
        #expect(event.card?.bar == NotiCard.Bar(value: 96.4, min: 0, max: 100, limit: 90, unit: "%"))
        #expect(event.card?.image == URL(string: "https://img.example.test/cpu.png"))
        #expect(event.card?.open == "Open node")
        #expect(event.displayCard == event.card)
    }

    @Test func aBrokenCardNeverLosesTheEvent() throws {
        let asText = try #require(PushPayload.event(from: payload(noti: ["card": "not an object"]), now: Date()))
        #expect(asText.card == nil)
        #expect(asText.channelName == "NodeStats")

        let wrongTypes = try #require(PushPayload.event(from: payload(noti: ["card": ["template": 7, "value": 5]]), now: Date()))
        #expect(wrongTypes.card?.template == .data)
        #expect(wrongTypes.card?.value == nil)
    }

    @Test func openPathNeedsExactlyOneLeadingSlash() throws {
        #expect(PushPayload.openPath("/requests/12") == "/requests/12")
        #expect(PushPayload.openPath("/") == "/")
        for raw in ["//evil.test/x", "requests/12", "", nil] {
            #expect(PushPayload.openPath(raw) == nil)
        }
        let event = try #require(PushPayload.event(from: payload(noti: ["open_path": "//evil.test"]), now: Date()))
        #expect(event.openPath == nil)
    }

    @Test func missingSubtitleAndCardGiveNilAndFallbackCardIsText() throws {
        let plain = try #require(PushPayload.event(from: payload(alert: "Plain body"), now: Date()))
        #expect(plain.subtitle == nil)
        #expect(plain.card == nil)
        #expect(plain.displayCard.template == .text)
        #expect(plain.displayCard.source == "NodeStats")
        #expect(plain.displayCard.text == "Plain body")
    }

    @Test func fallbackCardDoesNotRepeatTheTitle() {
        let event = LocalEvent(hookToken: "wh", channelName: "NodeStats", level: .green, title: "Same", body: "Same", receivedAt: Date())
        #expect(EventCard.fallback(for: event).text == nil)
        #expect(EventCard.fallback(for: event).title == "Same")
    }
}
