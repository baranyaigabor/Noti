import Foundation
import Testing
@testable import NotiCore

/// `EventCard.card(for:)`, the card's `at` field and the step limit (docs/CONTRACT-RICH.md, sections 1 and 2).
/// Existing files: RichPushPayloadTests (payload parsing) and SchemaV2MigrationTests (store). No file covered these rules.
@Suite("Event card rules")
struct EventCardTests {
    private func event(card: NotiCard?, title: String = "CPU 96% on home-server", body: String = "Above 90% for 5 min") -> LocalEvent {
        LocalEvent(
            hookToken: "wh_card",
            channelName: "NodeStats",
            level: .red,
            title: title,
            body: body,
            receivedAt: Date(timeIntervalSince1970: 1_766_000_000),
            card: card
        )
    }

    @Test func eventWithoutCardGetsTheTextFallback() {
        let card = EventCard.card(for: event(card: nil))
        #expect(card.template == .text)
        #expect(card.source == "NodeStats")
        #expect(card.title == "CPU 96% on home-server")
        #expect(card.text == "Above 90% for 5 min")
    }

    @Test func quietTemplatesWithoutTitleGetTheEventTitle() {
        for template in [NotiCard.Template.data, .text, .image, .error, .status, .media] {
            let card = EventCard.card(for: event(card: NotiCard(template: template, value: "x")))
            #expect(card.title == "CPU 96% on home-server", "template \(template.rawValue)")
        }
    }

    @Test func focalTemplatesWithoutTitleKeepTheirOwnFocus() {
        for template in [NotiCard.Template.metric, .progress, .amount, .message] {
            let card = EventCard.card(for: event(card: NotiCard(template: template, value: "96.4%")))
            #expect(card.title == nil, "template \(template.rawValue)")
        }
    }

    @Test func cardWithTitleIsKeptAsItIs() {
        let original = NotiCard(template: .data, title: "Sender's own title", fields: [.init(k: "SIZE", v: "1.2 GB")])
        #expect(EventCard.card(for: event(card: original)) == original)
    }

    @Test func displayCardUsesTheSameRule() {
        let plain = event(card: nil)
        #expect(plain.displayCard == EventCard.card(for: plain))
        let quiet = event(card: NotiCard(template: .image, label: "CAMERA"))
        #expect(quiet.displayCard.title == "CPU 96% on home-server")
    }

    @Test func fieldWithAtKeepsItsKeyAndShowsAValue() throws {
        let json = Data(#"{"k":"SINCE","v":"17:15 UTC","at":1798478100}"#.utf8)
        let field = try JSONDecoder().decode(NotiCard.Field.self, from: json)
        #expect(field.k == "SINCE")
        #expect(!field.v.isEmpty)
    }

    @Test func stepsUpToFiftyAreKeptAndMoreAreDropped() throws {
        func card(total: Int) throws -> NotiCard {
            let json = Data(#"{"template":"progress","steps":{"total":\#(total),"current":\#(total),"state":"done"}}"#.utf8)
            return try JSONDecoder().decode(NotiCard.self, from: json)
        }
        #expect(try card(total: 50).steps?.total == 50)
        #expect(try card(total: 51).steps == nil)
    }

    @Test func twoEventsOfOneIncidentBothStayInHistory() async throws {
        // One incident can send several events with one collapse id. Each has its own event_id, so both stay.
        let store = try AppGroupStore(databaseURL: try Fixture.temporaryDirectory().appendingPathComponent("noti.sqlite"))
        let recovered = Date(timeIntervalSince1970: 1_766_000_600)
        let triggered = event(card: nil)
        var resolved = event(card: nil, title: "CPU back to normal on home-server", body: "Below 70% again")
        resolved.receivedAt = recovered
        try await store.insert(triggered)
        try await store.insert(resolved)
        let history = try await store.events(for: "wh_card", limit: 10)
        #expect(history.count == 2)
        #expect(history.first?.title == "CPU back to normal on home-server")
    }
}
