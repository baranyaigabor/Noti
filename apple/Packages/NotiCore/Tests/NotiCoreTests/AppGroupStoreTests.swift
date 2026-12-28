import Foundation
import Testing
@testable import NotiCore

@Suite("AppGroupStore")
struct AppGroupStoreTests {
    private func makeStore() throws -> (store: AppGroupStore, url: URL) {
        let url = try Fixture.temporaryDirectory().appendingPathComponent("noti.sqlite")
        return (try AppGroupStore(databaseURL: url), url)
    }

    private func remote(_ token: String, name: String = "Remote", created: TimeInterval = 1_000, snoozed: Date? = nil) throws -> RemoteChannel {
        RemoteChannel(
            hookToken: token,
            webhookURL: try #require(URL(string: "https://api.example.test/h/\(token)")),
            name: name,
            snoozedUntil: snoozed,
            createdAt: Date(timeIntervalSince1970: created)
        )
    }

    @Test func purgeOrphanEventsKeepsEventsOfExistingChannels() async throws {
        let (store, _) = try makeStore()
        try await store.upsert(try remote("wh_live"))
        try await store.insert(Fixture.event(hookToken: "wh_live", receivedAt: Date(timeIntervalSince1970: 10)))
        try await store.insert(Fixture.event(hookToken: "wh_dead", receivedAt: Date(timeIntervalSince1970: 20)))

        try await store.purgeOrphanEvents()

        #expect(try await store.events(for: "wh_live", limit: 10).count == 1)
        #expect(try await store.events(for: "wh_dead", limit: 10).isEmpty)
        #expect(try await store.channel("wh_live") != nil)
    }

    // MARK: Schema

    @Test func newDatabaseIsAtCurrentSchemaVersion() async throws {
        let (store, _) = try makeStore()
        #expect(try await store.schemaVersion() == 2)
    }

    @Test func reopeningKeepsDataAndSchemaVersion() async throws {
        let (store, url) = try makeStore()
        try await store.upsert(try remote("wh_keep"))
        let reopened = try AppGroupStore(databaseURL: url)
        #expect(try await reopened.channels().map(\.hookToken) == ["wh_keep"])
        #expect(try await reopened.schemaVersion() == 2)
    }

    @Test func databaseNewerThanThisBuildIsRejected() throws {
        let url = try Fixture.temporaryDirectory().appendingPathComponent("noti.sqlite")
        let raw = try SQLiteDatabase(path: url.path)
        try raw.exec("PRAGMA user_version = 99")
        #expect(throws: AppGroupStoreError.schemaTooNew(version: 99)) {
            try AppGroupStore(databaseURL: url)
        }
    }

    // MARK: Channels

    @Test func channelsAreNewestCreatedFirst() async throws {
        let (store, _) = try makeStore()
        try await store.upsert(try remote("wh_old", created: 100))
        try await store.upsert(try remote("wh_new", created: 300))
        try await store.upsert(try remote("wh_mid", created: 200))
        #expect(try await store.channels().map(\.hookToken) == ["wh_new", "wh_mid", "wh_old"])
    }

    @Test func upsertReplacesRemoteFieldsAndKeepsLastFields() async throws {
        let (store, _) = try makeStore()
        try await store.upsert(try remote("wh_a", name: "Before"))
        try await store.insert(Fixture.event(hookToken: "wh_a", level: .red, receivedAt: Date(timeIntervalSince1970: 500), title: "Disk full"))

        try await store.upsert(try remote("wh_a", name: "After", snoozed: Date(timeIntervalSince1970: 9_000)))

        let channel = try #require(try await store.channel("wh_a"))
        #expect(channel.name == "After")
        #expect(channel.snoozedUntil == Date(timeIntervalSince1970: 9_000))
        #expect(channel.lastLevel == .red)
        #expect(channel.lastMessage == "Disk full")
        #expect(channel.lastEventAt == Date(timeIntervalSince1970: 500))
    }

    @Test func syncAddsUpdatesAndRemovesMissingChannels() async throws {
        let (store, _) = try makeStore()
        try await store.upsert(try remote("wh_keep", name: "Old name"))
        try await store.upsert(try remote("wh_gone"))
        try await store.insert(Fixture.event(hookToken: "wh_gone", receivedAt: Date(timeIntervalSince1970: 1)))

        try await store.sync(remote: [try remote("wh_keep", name: "New name"), try remote("wh_new")])

        let tokens = try await store.channels().map(\.hookToken)
        #expect(Set(tokens) == ["wh_keep", "wh_new"])
        #expect(try await store.channel("wh_keep")?.name == "New name")
        #expect(try await store.channel("wh_gone") == nil)
        #expect(try await store.events(for: "wh_gone", limit: 10).isEmpty)
    }

    @Test func syncWithEmptyListRemovesEverything() async throws {
        let (store, _) = try makeStore()
        try await store.upsert(try remote("wh_a"))
        try await store.sync(remote: [])
        #expect(try await store.channels().isEmpty)
    }

    @Test func lastMessageIsTheTitleAndTheTextOnlyWhenThereIsNoOwnTitle() async throws {
        let (store, _) = try makeStore()
        try await store.upsert(try remote("wh_a"))
        try await store.insert(Fixture.event(hookToken: "wh_a", receivedAt: Date(timeIntervalSince1970: 1), title: "CPU 96% on nas", body: "Above 90%"))
        #expect(try await store.channel("wh_a")?.lastMessage == "CPU 96% on nas")
        try await store.insert(Fixture.event(hookToken: "wh_a", receivedAt: Date(timeIntervalSince1970: 2), title: "Channel", body: "hi"))
        #expect(try await store.channel("wh_a")?.lastMessage == "hi")
    }

    @Test func syncBackfillsLastFieldsFromEventsThatArrivedFirst() async throws {
        let (store, _) = try makeStore()
        try await store.insert(Fixture.event(hookToken: "wh_early", level: .yellow, receivedAt: Date(timeIntervalSince1970: 700), title: "Slow"))
        try await store.sync(remote: [try remote("wh_early")])

        let channel = try #require(try await store.channel("wh_early"))
        #expect(channel.lastLevel == .yellow)
        #expect(channel.lastMessage == "Slow")
        #expect(channel.lastEventAt == Date(timeIntervalSince1970: 700))
    }

    @Test func deleteChannelRemovesItsEventsOnly() async throws {
        let (store, _) = try makeStore()
        try await store.upsert(try remote("wh_a"))
        try await store.upsert(try remote("wh_b"))
        try await store.insert(Fixture.event(hookToken: "wh_a", receivedAt: Date(timeIntervalSince1970: 10)))
        try await store.insert(Fixture.event(hookToken: "wh_b", receivedAt: Date(timeIntervalSince1970: 11)))

        try await store.deleteChannel("wh_a")

        #expect(try await store.channel("wh_a") == nil)
        #expect(try await store.events(for: "wh_a", limit: 10).isEmpty)
        #expect(try await store.events(for: "wh_b", limit: 10).count == 1)
    }

    @Test func deletedChannelIsNotResurrectedByLateEventsOrSyncWithoutIt() async throws {
        let (store, _) = try makeStore()
        try await store.upsert(try remote("wh_dead"))
        try await store.deleteChannel("wh_dead")

        // A late push for the deleted channel keeps its event but must not recreate the channel row.
        try await store.insert(Fixture.event(hookToken: "wh_dead", receivedAt: Date(timeIntervalSince1970: 50)))
        #expect(try await store.channel("wh_dead") == nil)

        // A sync whose remote list no longer contains the token must not bring it back either.
        try await store.sync(remote: [try remote("wh_alive")])
        #expect(try await store.channel("wh_dead") == nil)
        #expect(try await store.channels().map(\.hookToken) == ["wh_alive"])
    }

    @Test func setSnoozeUpdatesOnlyThatChannel() async throws {
        let (store, _) = try makeStore()
        try await store.upsert(try remote("wh_a"))
        try await store.upsert(try remote("wh_b"))
        let until = Date(timeIntervalSince1970: 5_000)
        try await store.setSnooze(until, for: "wh_a")
        #expect(try await store.channel("wh_a")?.snoozedUntil == until)
        #expect(try await store.channel("wh_b")?.snoozedUntil == nil)
        try await store.setSnooze(nil, for: "wh_a")
        #expect(try await store.channel("wh_a")?.snoozedUntil == nil)
    }

    @Test func globalSnoozeRoundTripsAndClears() async throws {
        let (store, _) = try makeStore()
        #expect(try await store.globalSnooze() == nil)
        let until = Date(timeIntervalSince1970: 7_777)
        try await store.setGlobalSnooze(until)
        #expect(try await store.globalSnooze() == until)
        try await store.setGlobalSnooze(nil)
        #expect(try await store.globalSnooze() == nil)
    }

    // MARK: Events

    @Test func insertIsIdempotentById() async throws {
        let (store, _) = try makeStore()
        let event = Fixture.event(hookToken: "wh_a", receivedAt: Date(timeIntervalSince1970: 1))
        #expect(try await store.insert(event) == true)
        #expect(try await store.insert(event) == false)
        #expect(try await store.events(for: "wh_a", limit: 10).count == 1)
    }

    @Test func insertForUnknownChannelKeepsEventButCreatesNoChannel() async throws {
        let (store, _) = try makeStore()
        let event = Fixture.event(hookToken: "wh_unknown", level: .red, receivedAt: Date(timeIntervalSince1970: 1))
        try await store.insert(event)
        #expect(try await store.channel("wh_unknown") == nil)
        #expect(try await store.events(for: "wh_unknown", limit: 10) == [event])
        #expect(try await store.events(since: .distantPast).count == 1)
    }

    @Test func insertUpdatesChannelLastFieldsOnlyWhenNewer() async throws {
        let (store, _) = try makeStore()
        try await store.upsert(try remote("wh_a"))

        try await store.insert(Fixture.event(hookToken: "wh_a", level: .red, receivedAt: Date(timeIntervalSince1970: 200), title: "newer"))
        try await store.insert(Fixture.event(hookToken: "wh_a", level: .green, receivedAt: Date(timeIntervalSince1970: 100), body: "older"))

        let channel = try #require(try await store.channel("wh_a"))
        #expect(channel.lastLevel == .red)
        #expect(channel.lastMessage == "newer")
        #expect(channel.lastEventAt == Date(timeIntervalSince1970: 200))
    }

    @Test func eventsForChannelAreNewestFirstAndLimited() async throws {
        let (store, _) = try makeStore()
        for second in [10, 30, 20, 40] {
            try await store.insert(Fixture.event(hookToken: "wh_a", receivedAt: Date(timeIntervalSince1970: TimeInterval(second))))
        }
        let limited = try await store.events(for: "wh_a", limit: 2)
        #expect(limited.map(\.receivedAt) == [Date(timeIntervalSince1970: 40), Date(timeIntervalSince1970: 30)])
    }

    @Test func eventsSinceCrossesChannelsNewestFirst() async throws {
        let (store, _) = try makeStore()
        try await store.insert(Fixture.event(hookToken: "wh_a", receivedAt: Date(timeIntervalSince1970: 100)))
        try await store.insert(Fixture.event(hookToken: "wh_b", receivedAt: Date(timeIntervalSince1970: 300)))
        try await store.insert(Fixture.event(hookToken: "wh_a", receivedAt: Date(timeIntervalSince1970: 200)))
        let since = try await store.events(since: Date(timeIntervalSince1970: 150))
        #expect(since.map(\.receivedAt) == [Date(timeIntervalSince1970: 300), Date(timeIntervalSince1970: 200)])
    }

    @Test func eventFieldsSurviveRoundTripIncludingAwkwardText() async throws {
        let (store, _) = try makeStore()
        let url = try #require(URL(string: "https://example.test/path?q=1&x='y'"))
        let original = LocalEvent(
            id: UUID(),
            hookToken: "wh_a",
            channelName: "Quote \"name\" 'x'",
            level: .yellow,
            title: "Line\nbreak",
            body: "Semi; DROP TABLE events; --",
            url: url,
            receivedAt: Date(timeIntervalSince1970: 1_234.5),
            isRead: false
        )
        try await store.insert(original)
        let loaded = try #require(try await store.events(for: "wh_a", limit: 1).first)
        #expect(loaded == original)
    }

    @Test func markReadAffectsOnlyThatChannel() async throws {
        let (store, _) = try makeStore()
        try await store.insert(Fixture.event(hookToken: "wh_a", receivedAt: Date(timeIntervalSince1970: 1)))
        try await store.insert(Fixture.event(hookToken: "wh_b", receivedAt: Date(timeIntervalSince1970: 2)))
        try await store.markRead(hookToken: "wh_a")
        #expect(try await store.events(for: "wh_a", limit: 10).allSatisfy(\.isRead))
        #expect(try await store.events(for: "wh_b", limit: 10).allSatisfy { !$0.isRead })
    }

    // MARK: Pruning

    @Test func insertKeepsNewestHundredPerChannel() async throws {
        let (store, _) = try makeStore()
        for index in 0..<105 {
            try await store.insert(Fixture.event(hookToken: "wh_a", receivedAt: Date(timeIntervalSince1970: TimeInterval(1_000 + index))))
        }
        let kept = try await store.events(for: "wh_a", limit: 1_000)
        #expect(kept.count == 100)
        #expect(kept.first?.receivedAt == Date(timeIntervalSince1970: 1_104))
        #expect(kept.last?.receivedAt == Date(timeIntervalSince1970: 1_005))
    }

    @Test func pruneDropsEventsOlderThanThirtyDays() async throws {
        let (store, _) = try makeStore()
        let now = Date(timeIntervalSince1970: 10_000_000)
        let thirtyDays: TimeInterval = 30 * 86_400
        try await store.insert(Fixture.event(hookToken: "wh_a", receivedAt: now.addingTimeInterval(-thirtyDays - 1)))
        try await store.insert(Fixture.event(hookToken: "wh_a", receivedAt: now.addingTimeInterval(-thirtyDays + 60)))
        try await store.prune(now: now)
        #expect(try await store.events(for: "wh_a", limit: 10).count == 1)
    }

    // MARK: Concurrency across processes (two connections on one file)

    @Test func twoStoreInstancesOnOneFileAcceptConcurrentInserts() async throws {
        let url = try Fixture.temporaryDirectory().appendingPathComponent("noti.sqlite")
        let appSide = try AppGroupStore(databaseURL: url)
        let extensionSide = try AppGroupStore(databaseURL: url)

        // Each side writes its own channel, 100 events each (the per-channel cap), so nothing is pruned
        // and the exact count shows that no write was lost.
        try await appSide.upsert(try remote("wh_app"))
        try await appSide.upsert(try remote("wh_ext"))

        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<100 {
                let receivedAt = Date(timeIntervalSince1970: TimeInterval(index))
                group.addTask {
                    try await appSide.insert(Fixture.event(hookToken: "wh_app", receivedAt: receivedAt))
                }
                group.addTask {
                    try await extensionSide.insert(Fixture.event(hookToken: "wh_ext", receivedAt: receivedAt.addingTimeInterval(0.5)))
                }
            }
            try await group.waitForAll()
        }

        let events = try await appSide.events(since: .distantPast)
        #expect(events.count == 200)
        #expect(Set(events.map(\.id)).count == 200)
        #expect(try await extensionSide.events(since: .distantPast).count == 200)
        #expect(try await appSide.channel("wh_app")?.lastEventAt == Date(timeIntervalSince1970: 99))
        #expect(try await extensionSide.channel("wh_ext")?.lastEventAt == Date(timeIntervalSince1970: 99.5))
    }
}
