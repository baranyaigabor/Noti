import Foundation

/// One received notification, kept on device only (zero-retention on the server).
public struct LocalEvent: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var hookToken: String
    public var channelName: String
    public var level: AlertLevel
    public var title: String
    public var body: String
    public var url: URL?
    public var receivedAt: Date
    public var isRead: Bool

    public init(
        id: UUID = UUID(),
        hookToken: String,
        channelName: String,
        level: AlertLevel,
        title: String,
        body: String = "",
        url: URL? = nil,
        receivedAt: Date,
        isRead: Bool = false
    ) {
        self.id = id
        self.hookToken = hookToken
        self.channelName = channelName
        self.level = level
        self.title = title
        self.body = body
        self.url = url
        self.receivedAt = receivedAt
        self.isRead = isRead
    }
}
