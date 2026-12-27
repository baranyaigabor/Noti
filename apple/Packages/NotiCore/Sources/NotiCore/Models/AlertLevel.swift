import Foundation

/// Severity of one notification event.
public enum AlertLevel: String, Codable, Sendable, CaseIterable {
    case red
    case yellow
    case green

    /// Accepts any string, case-insensitively. Unknown or missing values become `.green`,
    /// matching the backend parser's default.
    public init(lenient raw: String?) {
        let normalised = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        self = AlertLevel(rawValue: normalised) ?? .green
    }
}

/// State shown on a channel row. `idle` means no event has arrived yet.
public enum ChannelStatus: String, Codable, Sendable {
    case idle
    case green
    case yellow
    case red

    public init(_ level: AlertLevel) {
        switch level {
        case .red: self = .red
        case .yellow: self = .yellow
        case .green: self = .green
        }
    }
}
