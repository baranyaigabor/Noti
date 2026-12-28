import Foundation

/// A channel as stored on this device. Mirrors the server channel plus the `last*` fields
/// that the Notification Service Extension keeps up to date.
public struct LocalChannel: Identifiable, Hashable, Codable, Sendable {
    public var hookToken: String
    public var name: String
    public var webhookURL: URL
    public var snoozedUntil: Date?
    public var lastLevel: ChannelStatus
    public var lastMessage: String?
    public var lastEventAt: Date?
    public var createdAt: Date
    /// Where a tap opens (docs/CONTRACT-RICH.md, section 3). Set on this device only; `sync(remote:)` keeps it.
    public var target: ChannelTarget?

    public var id: String { hookToken }

    public init(
        hookToken: String,
        name: String,
        webhookURL: URL,
        snoozedUntil: Date? = nil,
        lastLevel: ChannelStatus = .idle,
        lastMessage: String? = nil,
        lastEventAt: Date? = nil,
        createdAt: Date = Date(),
        target: ChannelTarget? = nil
    ) {
        self.hookToken = hookToken
        self.name = name
        self.webhookURL = webhookURL
        self.snoozedUntil = snoozedUntil
        self.lastLevel = lastLevel
        self.lastMessage = lastMessage
        self.lastEventAt = lastEventAt
        self.createdAt = createdAt
        self.target = target
    }

    /// True while a channel snooze is in effect. The end instant itself is not snoozed.
    public func isSnoozed(at now: Date) -> Bool {
        guard let snoozedUntil else { return false }
        return snoozedUntil > now
    }
}
