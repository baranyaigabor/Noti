import Foundation

/// Counts per level over the summary window.
public struct AlertSummary: Equatable, Sendable {
    public var red: Int
    public var yellow: Int
    public var green: Int
    public var total: Int

    public init(red: Int, yellow: Int, green: Int) {
        self.red = red
        self.yellow = yellow
        self.green = green
        self.total = red + yellow + green
    }
}

public enum SummaryFilter: String, CaseIterable, Sendable {
    case all, red, yellow, green
}

/// The 24-hour summary. Every function takes `now` explicitly so the window is testable.
public enum SummaryAggregator {
    static let window: TimeInterval = 24 * 60 * 60

    public static func summarize(_ events: [LocalEvent], now: Date) -> AlertSummary {
        var red = 0, yellow = 0, green = 0
        for event in events where isInWindow(event, now: now) {
            switch event.level {
            case .red: red += 1
            case .yellow: yellow += 1
            case .green: green += 1
            }
        }
        return AlertSummary(red: red, yellow: yellow, green: green)
    }

    /// Events inside the window that match the filter, in input order.
    public static func filter(_ events: [LocalEvent], by selected: SummaryFilter, now: Date) -> [LocalEvent] {
        events.filter { isInWindow($0, now: now) && matches($0.level, selected) }
    }

    /// With `.all`, every channel. Otherwise only channels with at least one windowed event of that level,
    /// so the list matches what the counters count. Input order is kept.
    public static func channels(
        _ channels: [LocalChannel],
        events: [LocalEvent],
        matching selected: SummaryFilter,
        now: Date
    ) -> [LocalChannel] {
        guard let level = level(for: selected) else { return channels }
        let active = Set(events.filter { isInWindow($0, now: now) && $0.level == level }.map(\.hookToken))
        return channels.filter { active.contains($0.hookToken) }
    }

    private static func isInWindow(_ event: LocalEvent, now: Date) -> Bool {
        event.receivedAt >= now.addingTimeInterval(-window)
    }

    private static func matches(_ level: AlertLevel, _ selected: SummaryFilter) -> Bool {
        guard let wanted = self.level(for: selected) else { return true }
        return level == wanted
    }

    private static func level(for selected: SummaryFilter) -> AlertLevel? {
        switch selected {
        case .all: return nil
        case .red: return .red
        case .yellow: return .yellow
        case .green: return .green
        }
    }
}
