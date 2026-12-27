import Foundation
import Testing
@testable import NotiCore

@Suite("SummaryAggregator")
struct SummaryAggregatorTests {
    private let now = Date(timeIntervalSince1970: 2_000_000)
    private func ago(_ seconds: TimeInterval) -> Date { now.addingTimeInterval(-seconds) }

    @Test func summarizeCountsLastTwentyFourHoursPerLevel() {
        let events = [
            Fixture.event(hookToken: "a", level: .red, receivedAt: ago(3_600)),
            Fixture.event(hookToken: "a", level: .red, receivedAt: ago(23 * 3_600)),
            Fixture.event(hookToken: "b", level: .yellow, receivedAt: ago(2 * 3_600)),
            Fixture.event(hookToken: "b", level: .green, receivedAt: ago(600)),
            Fixture.event(hookToken: "b", level: .green, receivedAt: ago(24 * 3_600)),      // boundary: included
            Fixture.event(hookToken: "a", level: .red, receivedAt: ago(25 * 3_600)),        // excluded
            Fixture.event(hookToken: "a", level: .green, receivedAt: ago(24 * 3_600 + 1)),  // excluded
        ]
        let summary = SummaryAggregator.summarize(events, now: now)
        #expect(summary == AlertSummary(red: 2, yellow: 1, green: 2))
        #expect(summary.total == 5)
    }

    @Test func summarizeOfNothingIsZero() {
        #expect(SummaryAggregator.summarize([], now: now) == AlertSummary(red: 0, yellow: 0, green: 0))
    }

    @Test func filterAllKeepsWindowEventsInInputOrder() {
        let recent = Fixture.event(hookToken: "a", level: .yellow, receivedAt: ago(60))
        let old = Fixture.event(hookToken: "a", level: .red, receivedAt: ago(90_000))
        let older = Fixture.event(hookToken: "b", level: .green, receivedAt: ago(120))
        let result = SummaryAggregator.filter([recent, old, older], by: .all, now: now)
        #expect(result.map(\.id) == [recent.id, older.id])
    }

    @Test func filterByLevelKeepsOnlyThatLevelInWindow() {
        let red = Fixture.event(hookToken: "a", level: .red, receivedAt: ago(60))
        let yellow = Fixture.event(hookToken: "a", level: .yellow, receivedAt: ago(60))
        let oldRed = Fixture.event(hookToken: "a", level: .red, receivedAt: ago(90_000))
        #expect(SummaryAggregator.filter([red, yellow, oldRed], by: .red, now: now).map(\.id) == [red.id])
        #expect(SummaryAggregator.filter([red, yellow, oldRed], by: .yellow, now: now).map(\.id) == [yellow.id])
        #expect(SummaryAggregator.filter([red, yellow, oldRed], by: .green, now: now).isEmpty)
    }

    @Test func channelsAllReturnsEveryChannelInOrder() {
        let channels = [Fixture.channel("a"), Fixture.channel("b"), Fixture.channel("c")]
        let result = SummaryAggregator.channels(channels, events: [], matching: .all, now: now)
        #expect(result.map(\.hookToken) == ["a", "b", "c"])
    }

    @Test func channelsMatchingLevelNeedsAnEventOfThatLevelInWindow() {
        let channels = [Fixture.channel("a"), Fixture.channel("b"), Fixture.channel("c"), Fixture.channel("d")]
        let events = [
            Fixture.event(hookToken: "a", level: .red, receivedAt: ago(3_600)),
            Fixture.event(hookToken: "b", level: .red, receivedAt: ago(25 * 3_600)),   // outside window
            Fixture.event(hookToken: "c", level: .yellow, receivedAt: ago(3_600)),
            Fixture.event(hookToken: "x", level: .red, receivedAt: ago(3_600)),        // no channel row
        ]
        #expect(SummaryAggregator.channels(channels, events: events, matching: .red, now: now).map(\.hookToken) == ["a"])
        #expect(SummaryAggregator.channels(channels, events: events, matching: .yellow, now: now).map(\.hookToken) == ["c"])
        #expect(SummaryAggregator.channels(channels, events: events, matching: .green, now: now).isEmpty)
    }
}
