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
    /// `aps.alert.subtitle`, for example `NodeStats · Critical` (docs/CONTRACT-RICH.md, section 2).
    public var subtitle: String?
    /// `noti.card`, the expanded content. Nil when the sender sent none or it was unreadable.
    public var card: NotiCard?
    /// `noti.open_path`: one leading slash, joined to the channel's web address when that exists.
    public var openPath: String?

    public init(
        id: UUID = UUID(),
        hookToken: String,
        channelName: String,
        level: AlertLevel,
        title: String,
        body: String = "",
        url: URL? = nil,
        receivedAt: Date,
        isRead: Bool = false,
        subtitle: String? = nil,
        card: NotiCard? = nil,
        openPath: String? = nil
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
        self.subtitle = subtitle
        self.card = card
        self.openPath = openPath
    }

    /// The card to show: the sender's card, or a plain text card built from the title and body.
    public var displayCard: NotiCard {
        EventCard.card(for: self)
    }

    /// One line for the channel list: what happened. A message without its own title carries the channel name there,
    /// so its text is used.
    public var headline: String {
        title == channelName && !body.isEmpty ? body : title
    }
}
