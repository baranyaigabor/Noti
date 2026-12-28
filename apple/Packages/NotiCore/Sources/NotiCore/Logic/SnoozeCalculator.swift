import Foundation

/// Snooze end times and their display text. Pure functions, so tests can pin the clock and time zone.
public enum SnoozeCalculator {
    public static func until(_ preset: SnoozePreset, from now: Date, calendar: Calendar) -> Date? {
        switch preset {
        case .off: return nil
        case .m15: return now.addingTimeInterval(15 * 60)
        case .h1: return now.addingTimeInterval(60 * 60)
        case .h8: return now.addingTimeInterval(8 * 60 * 60)
        case .tomorrow8: return nextMorningEight(after: now, calendar: calendar)
        }
    }

    /// 08:00 on the next calendar day. It moves by calendar days, not by 24 hours, so the 23-hour
    /// and 25-hour DST days still land on 08:00 local time.
    private static func nextMorningEight(after now: Date, calendar: Calendar) -> Date? {
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else { return nil }
        let dayStart = calendar.startOfDay(for: tomorrow)
        return calendar.nextDate(
            after: dayStart,
            matching: DateComponents(hour: 8, minute: 0, second: 0),
            matchingPolicy: .nextTime
        )
    }

    public static func isActive(_ until: Date?, now: Date) -> Bool {
        guard let until else { return false }
        return until > now
    }

    /// Localised "until HH:mm" text, with the clock shown in `timeZone`.
    public static func untilText(_ until: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return L10n.format("snooze.untilFormat", formatter.string(from: until))
    }

    /// Localised time left, rounded up to whole minutes: "45M", or "1H 05M" from one hour up.
    public static func remainingText(_ until: Date, now: Date) -> String {
        let minutes = max(0, Int((until.timeIntervalSince(now) / 60).rounded(.up)))
        let hours = minutes / 60
        if hours == 0 {
            return L10n.format("remaining.minutes", minutes)
        }
        return L10n.format("remaining.hoursMinutes", hours, minutes % 60)
    }
}
