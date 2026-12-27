import Foundation

/// Channel as the server returns it. The wire format is snake_case with unix seconds for dates.
public struct RemoteChannel: Codable, Hashable, Sendable {
    public let hookToken: String
    public let webhookURL: URL
    public let name: String
    public let snoozedUntil: Date?
    public let createdAt: Date

    public init(hookToken: String, webhookURL: URL, name: String, snoozedUntil: Date?, createdAt: Date) {
        self.hookToken = hookToken
        self.webhookURL = webhookURL
        self.name = name
        self.snoozedUntil = snoozedUntil
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case hookToken = "hook_token"
        case webhookURL = "webhook_url"
        case name
        case snoozedUntil = "snoozed_until"
        case createdAt = "created_at"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hookToken = try container.decode(String.self, forKey: .hookToken)
        webhookURL = try container.decode(URL.self, forKey: .webhookURL)
        name = try container.decode(String.self, forKey: .name)
        snoozedUntil = try container.decodeIfPresent(Double.self, forKey: .snoozedUntil)
            .map { Date(timeIntervalSince1970: $0) }
        createdAt = Date(timeIntervalSince1970: try container.decode(Double.self, forKey: .createdAt))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(hookToken, forKey: .hookToken)
        try container.encode(webhookURL, forKey: .webhookURL)
        try container.encode(name, forKey: .name)
        if let snoozedUntil {
            try container.encode(Int(snoozedUntil.timeIntervalSince1970.rounded()), forKey: .snoozedUntil)
        } else {
            try container.encodeNil(forKey: .snoozedUntil)
        }
        try container.encode(Int(createdAt.timeIntervalSince1970.rounded()), forKey: .createdAt)
    }
}
