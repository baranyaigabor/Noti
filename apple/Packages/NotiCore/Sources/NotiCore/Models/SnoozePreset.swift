import Foundation

/// Snooze choices offered in the UI. Localisation keys follow SPEC 2.5.
public enum SnoozePreset: String, CaseIterable, Identifiable, Sendable {
    case off
    case m15
    case h1
    case h8
    case tomorrow8

    public var id: String { rawValue }

    public var titleKey: String {
        switch self {
        case .off: return "snooze.off"
        case .m15: return "snooze.15m"
        case .h1: return "snooze.1h"
        case .h8: return "snooze.8h"
        case .tomorrow8: return "snooze.tomorrow"
        }
    }
}
