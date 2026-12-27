import Foundation
import Testing
@testable import NotiCore

@Suite("SnoozeCalculator")
struct SnoozeCalculatorTests {
    @Test func offHasNoEndDate() throws {
        let calendar = try Fixture.budapestCalendar()
        #expect(SnoozeCalculator.until(.off, from: Date(), calendar: calendar) == nil)
    }

    @Test func relativePresetsAddFixedSeconds() throws {
        let calendar = try Fixture.budapestCalendar()
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(SnoozeCalculator.until(.m15, from: now, calendar: calendar) == now.addingTimeInterval(900))
        #expect(SnoozeCalculator.until(.h1, from: now, calendar: calendar) == now.addingTimeInterval(3_600))
        #expect(SnoozeCalculator.until(.h8, from: now, calendar: calendar) == now.addingTimeInterval(28_800))
    }

    @Test func tomorrowEightIsNextLocalDayAtEightInSummer() throws {
        let calendar = try Fixture.budapestCalendar()
        let now = try Fixture.date(2026, 6, 15, 22, 30, calendar: calendar)
        let until = try #require(SnoozeCalculator.until(.tomorrow8, from: now, calendar: calendar))
        #expect(until == (try Fixture.date(2026, 6, 16, 8, calendar: calendar)))
        #expect(calendar.component(.hour, from: until) == 8)
        #expect(calendar.component(.minute, from: until) == 0)
    }

    // Budapest DST 2026: spring forward Sun 29 Mar 02:00 -> 03:00 (CET -> CEST),
    // fall back Sun 25 Oct 03:00 -> 02:00 (CEST -> CET).

    @Test func tomorrowEightAcrossSpringForward() throws {
        let calendar = try Fixture.budapestCalendar()
        // Monday 28 Mar 12:00 CET. The next day is the 23-hour DST day, and 08:00 is CEST (06:00Z).
        let now = try Fixture.date(2026, 3, 28, 12, calendar: calendar)
        let until = try #require(SnoozeCalculator.until(.tomorrow8, from: now, calendar: calendar))
        #expect(until == (try Fixture.iso("2026-03-29T06:00:00Z")))
        #expect(calendar.component(.hour, from: until) == 8)
    }

    @Test func tomorrowEightFromInsideSpringForwardDay() throws {
        let calendar = try Fixture.budapestCalendar()
        // Sunday 29 Mar 00:30 CET. Tomorrow (Mon 30 Mar) is CEST, so 08:00 is 06:00Z.
        let now = try Fixture.date(2026, 3, 29, 0, 30, calendar: calendar)
        let until = try #require(SnoozeCalculator.until(.tomorrow8, from: now, calendar: calendar))
        #expect(until == (try Fixture.iso("2026-03-30T06:00:00Z")))
        #expect(calendar.component(.hour, from: until) == 8)
    }

    @Test func tomorrowEightAcrossFallBack() throws {
        let calendar = try Fixture.budapestCalendar()
        // Saturday 24 Oct 12:00 CEST. Tomorrow (Sun 25 Oct) has 08:00 CET, which is 07:00Z.
        let now = try Fixture.date(2026, 10, 24, 12, calendar: calendar)
        let until = try #require(SnoozeCalculator.until(.tomorrow8, from: now, calendar: calendar))
        #expect(until == (try Fixture.iso("2026-10-25T07:00:00Z")))
        #expect(calendar.component(.hour, from: until) == 8)
    }

    @Test func tomorrowEightFromInsideFallBackDay() throws {
        let calendar = try Fixture.budapestCalendar()
        // Sunday 25 Oct 00:30 CEST. Tomorrow (Mon 26 Oct) is CET, so 08:00 is 07:00Z.
        let now = try Fixture.date(2026, 10, 25, 0, 30, calendar: calendar)
        let until = try #require(SnoozeCalculator.until(.tomorrow8, from: now, calendar: calendar))
        #expect(until == (try Fixture.iso("2026-10-26T07:00:00Z")))
        #expect(calendar.component(.hour, from: until) == 8)
    }

    @Test func isActiveOnlyStrictlyBeforeUntil() {
        let now = Date(timeIntervalSince1970: 500)
        #expect(SnoozeCalculator.isActive(nil, now: now) == false)
        #expect(SnoozeCalculator.isActive(now.addingTimeInterval(1), now: now) == true)
        #expect(SnoozeCalculator.isActive(now, now: now) == false)
        #expect(SnoozeCalculator.isActive(now.addingTimeInterval(-1), now: now) == false)
    }

    @Test func untilTextFormatsTimeInTheGivenZone() throws {
        // 12:30Z in June is 14:30 in Budapest (CEST).
        let until = try Fixture.iso("2026-06-15T12:30:00Z")
        let budapest = try #require(TimeZone(identifier: "Europe/Budapest"))
        let text = SnoozeCalculator.untilText(until, timeZone: budapest)
        #expect(text == L10n.format("snooze.untilFormat", "14:30"))
    }

    @Test func remainingTextUsesMinutesUnderAnHour() {
        let now = Date(timeIntervalSince1970: 1_000)
        let until = now.addingTimeInterval(45 * 60)
        #expect(SnoozeCalculator.remainingText(until, now: now) == L10n.format("remaining.minutes", 45))
    }

    @Test func remainingTextRoundsPartialMinutesUp() {
        let now = Date(timeIntervalSince1970: 1_000)
        let until = now.addingTimeInterval(44 * 60 + 30)
        #expect(SnoozeCalculator.remainingText(until, now: now) == L10n.format("remaining.minutes", 45))
        let oneSecond = now.addingTimeInterval(1)
        #expect(SnoozeCalculator.remainingText(oneSecond, now: now) == L10n.format("remaining.minutes", 1))
    }

    @Test func remainingTextUsesHoursAndPaddedMinutes() {
        let now = Date(timeIntervalSince1970: 1_000)
        let until = now.addingTimeInterval(3_600 + 5 * 60)
        #expect(SnoozeCalculator.remainingText(until, now: now) == L10n.format("remaining.hoursMinutes", 1, 5))
    }

    @Test func remainingTextForExpiredSnoozeIsZeroMinutes() {
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(SnoozeCalculator.remainingText(now.addingTimeInterval(-10), now: now) == L10n.format("remaining.minutes", 0))
    }
}
