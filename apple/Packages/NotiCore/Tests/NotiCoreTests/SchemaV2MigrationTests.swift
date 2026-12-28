import Foundation
import Testing
@testable import NotiCore

/// Schema 2 (docs/CONTRACT-RICH.md). The v1 fixture was written by the v1 code, so these tests read a real old file.
@Suite("Schema v2 migration")
struct SchemaV2MigrationTests {
    /// A copy of the v1 fixture, so the migration never changes the checked-in file.
    private func copyOfV1Fixture() throws -> URL {
        let source = try #require(Bundle.module.url(forResource: "noti-v1", withExtension: "sqlite", subdirectory: "Fixtures"))
        let url = try Fixture.temporaryDirectory().appendingPathComponent("noti.sqlite")
        try FileManager.default.copyItem(at: source, to: url)
        return url
    }

    @Test func v1FileWithDataOpensAndKeepsEverything() async throws {
        let store = try AppGroupStore(databaseURL: try copyOfV1Fixture())
        #expect(try await store.schemaVersion() == 2)

        let channels = try await store.channels()
        #expect(Set(channels.map(\.hookToken)) == ["wh_v1_nodestats", "wh_v1_seerr"])
        #expect(channels.first { $0.hookToken == "wh_v1_seerr" }?.snoozedUntil == Date(timeIntervalSince1970: 1_767_000_000))
        #expect(channels.allSatisfy { $0.target == nil })

        let nodestats = try await store.events(for: "wh_v1_nodestats", limit: 10)
        #expect(nodestats.map(\.title) == ["Disk back to normal", "CPU 96% on home-server"])
        #expect(nodestats.last?.level == .red)
        #expect(nodestats.last?.url == URL(string: "https://status.example.test/node/7"))
        #expect(nodestats.allSatisfy { $0.subtitle == nil && $0.card == nil && $0.openPath == nil })

        #expect(try await store.globalSnooze() == Date(timeIntervalSince1970: 1_767_100_000))
    }

    @Test func migratedFileAcceptsNewFieldsAndSurvivesReopen() async throws {
        let url = try copyOfV1Fixture()
        let store = try AppGroupStore(databaseURL: url)
        let card = NotiCard(template: .metric, source: "NodeStats", badge: "CRITICAL", title: "CPU 96% on home-server", value: "96.4%", label: "CPU USAGE")
        try await store.insert(LocalEvent(
            hookToken: "wh_v1_nodestats", channelName: "NodeStats", level: .red, title: "CPU 96% on home-server",
            body: "Above 90% for 5 min", receivedAt: Date(timeIntervalSince1970: 1_800_000_000),
            subtitle: "NodeStats · Critical", card: card, openPath: "/nodes/7"
        ))

        let reopened = try AppGroupStore(databaseURL: url)
        let newest = try #require(try await reopened.events(for: "wh_v1_nodestats", limit: 1).first)
        #expect(newest.subtitle == "NodeStats · Critical")
        #expect(newest.card == card)
        #expect(newest.openPath == "/nodes/7")
        #expect(try await reopened.schemaVersion() == 2)
        #expect(try await reopened.events(for: "wh_v1_nodestats", limit: 10).count == 3)
    }

    @Test func openingAMigratedFileAgainChangesNothing() async throws {
        let url = try copyOfV1Fixture()
        _ = try AppGroupStore(databaseURL: url)
        let again = try AppGroupStore(databaseURL: url)
        #expect(try await again.schemaVersion() == 2)
        #expect(try await again.events(for: "wh_v1_nodestats", limit: 10).count == 2)
    }

    @Test func openTargetSurvivesSyncAndIsRemovedWithTheChannel() async throws {
        let store = try AppGroupStore(databaseURL: try copyOfV1Fixture())
        let nodestats = try #require(try await store.channel("wh_v1_nodestats"))
        let remote = RemoteChannel(
            hookToken: nodestats.hookToken,
            webhookURL: nodestats.webhookURL,
            name: nodestats.name,
            snoozedUntil: nil,
            createdAt: nodestats.createdAt
        )
        let target = ChannelTarget.link(try #require(URL(string: "nodestats://")))
        try await store.setTarget(target, for: nodestats.hookToken)

        try await store.sync(remote: [remote])
        #expect(try await store.channel(nodestats.hookToken)?.target == target)

        try await store.sync(remote: [])
        #expect(try await store.channel(nodestats.hookToken) == nil)
    }

    @Test func setTargetStoresAndClearsPerChannel() async throws {
        let store = try AppGroupStore(databaseURL: try copyOfV1Fixture())
        let app = ChannelTarget.app(bundleID: "com.example.nodestats", name: "NodeStats")
        try await store.setTarget(app, for: "wh_v1_nodestats")
        #expect(try await store.channel("wh_v1_nodestats")?.target == app)
        #expect(try await store.channel("wh_v1_seerr")?.target == nil)

        try await store.setTarget(nil, for: "wh_v1_nodestats")
        #expect(try await store.channel("wh_v1_nodestats")?.target == nil)
    }

    @Test func brokenStoredCardKeepsTheEvent() async throws {
        let url = try copyOfV1Fixture()
        let store = try AppGroupStore(databaseURL: url)
        let id = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!
        try await store.insert(LocalEvent(
            id: id, hookToken: "wh_v1_seerr", channelName: "Seerr", level: .yellow, title: "Request waiting",
            receivedAt: Date(timeIntervalSince1970: 1_900_000), card: NotiCard(template: .text, text: "Waiting")
        ))
        let raw = try SQLiteDatabase(path: url.path)
        _ = try raw.run("UPDATE events SET card = ? WHERE id = ?", [.text("{not json"), .text(id.uuidString)])

        let event = try #require(try await store.events(for: "wh_v1_seerr", limit: 10).first { $0.id == id })
        #expect(event.title == "Request waiting")
        #expect(event.card == nil)
    }

    @Test func eventWithoutCardAndOpenPathStoresNulls() async throws {
        let store = try AppGroupStore(databaseURL: try copyOfV1Fixture())
        let id = UUID(uuidString: "44444444-4444-4444-8444-444444444444")!
        try await store.insert(LocalEvent(id: id, hookToken: "wh_v1_seerr", channelName: "Seerr", level: .green, title: "Done", receivedAt: Date(timeIntervalSince1970: 1_900_001)))
        let event = try #require(try await store.events(for: "wh_v1_seerr", limit: 10).first { $0.id == id })
        #expect(event.subtitle == nil)
        #expect(event.card == nil)
        #expect(event.openPath == nil)
    }
}
