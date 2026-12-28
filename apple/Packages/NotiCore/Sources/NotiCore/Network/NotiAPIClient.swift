import Foundation

/// Async client for the Noti backend (SPEC 4.3). Authenticated calls send `X-Device-Secret`.
/// The webhook test send is public and sends no secret.
public struct NotiAPIClient: Sendable {
    /// Value for the `platform` field of `PUT /v1/device` (SPEC 4.1: ios | macos | watchos).
    static var devicePlatform: String {
        #if os(macOS)
        return "macos"
        #elseif os(watchOS)
        return "watchos"
        #else
        return "ios"
        #endif
    }

    /// Body of the test notification from SPEC 5.4, view 2. Sent byte for byte.
    private static let testBody = Data(#"{"level":"green","title":"Noti","body":"Test notification received."}"#.utf8)

    private let baseURL: URL
    private let deviceSecret: String
    private let session: URLSession

    public init(baseURL: URL, deviceSecret: String, session: URLSession) {
        self.baseURL = baseURL
        self.deviceSecret = deviceSecret
        self.session = session
    }

    /// `PUT /v1/device`. Returns the server's global snooze, if any.
    public func registerDevice(apnsToken: String, environment: String, bundleID: String) async throws -> Date? {
        let body = try Self.encode(RegisterBody(
            platform: Self.devicePlatform,
            apnsToken: apnsToken,
            apnsEnv: environment,
            bundleID: bundleID
        ))
        let data = try await perform("PUT", url: url("v1/device"), body: body)
        let reply = try Self.decode(DeviceReply.self, from: data)
        try Self.requireOK(reply.ok)
        return reply.globalSnoozeUntil.map(Self.date(fromUnix:))
    }

    /// `PATCH /v1/device/snooze`. `nil` clears the snooze.
    public func setGlobalSnooze(until: Date?) async throws -> Date? {
        let body = try Self.encode(SnoozeBody(untilUnix: until.map(Self.unix)))
        let data = try await perform("PATCH", url: url("v1/device/snooze"), body: body)
        let reply = try Self.decode(DeviceReply.self, from: data)
        try Self.requireOK(reply.ok)
        return reply.globalSnoozeUntil.map(Self.date(fromUnix:))
    }

    /// `GET /v1/channels`.
    public func listChannels() async throws -> [RemoteChannel] {
        let data = try await perform("GET", url: url("v1/channels"), body: nil)
        return try Self.decode(ChannelListReply.self, from: data).channels
    }

    /// `POST /v1/channels`.
    public func createChannel(name: String) async throws -> RemoteChannel {
        let body = try Self.encode(CreateChannelBody(name: name))
        let data = try await perform("POST", url: url("v1/channels"), body: body)
        return try Self.decode(RemoteChannel.self, from: data)
    }

    /// `PATCH /v1/channels/:hook_token/snooze`. `nil` clears the snooze.
    public func setSnooze(until: Date?, hookToken: String) async throws -> Date? {
        let body = try Self.encode(SnoozeBody(untilUnix: until.map(Self.unix)))
        let data = try await perform("PATCH", url: url("v1/channels/\(hookToken)/snooze"), body: body)
        let reply = try Self.decode(ChannelSnoozeReply.self, from: data)
        try Self.requireOK(reply.ok)
        return reply.snoozedUntil.map(Self.date(fromUnix:))
    }

    /// `DELETE /v1/channels/:hook_token`. The server answers 200 `{ "deleted": true }`; only the status is checked.
    public func deleteChannel(hookToken: String) async throws {
        _ = try await perform("DELETE", url: url("v1/channels/\(hookToken)"), body: nil)
    }

    // MARK: - Device group (docs/CONTRACT-PHASE3.md)

    /// `POST /v1/sync/pair-code`. The code is valid for 5 minutes and works once.
    public func requestPairCode() async throws -> PairCode {
        let data = try await perform("POST", url: url("v1/sync/pair-code"), body: nil)
        let reply = try Self.decode(PairCodeReply.self, from: data)
        let shown = PairCode.normalized(reply.code).map(PairCode.formatted) ?? reply.code
        return PairCode(code: shown, expiresAt: Self.date(fromUnix: reply.expiresAt))
    }

    /// `POST /v1/sync/claim`. Joins this device to the group of the code and returns the group's channels.
    /// Malformed input never reaches the server. A 404 always means wrong, expired or used, so it is `invalidCode`.
    public func claimPairCode(_ code: String) async throws -> [RemoteChannel] {
        guard let canonical = PairCode.normalized(code) else { throw NotiAPIError.invalidCode }
        let body = try Self.encode(ClaimBody(code: canonical))
        do {
            let data = try await perform("POST", url: url("v1/sync/claim"), body: body)
            return try Self.decode(ChannelListReply.self, from: data).channels
        } catch NotiAPIError.notFound {
            throw NotiAPIError.invalidCode
        }
    }

    /// `GET /v1/sync/devices`. Lists the whole group, or only this device when it is not grouped.
    public func listDevices() async throws -> [LinkedDevice] {
        let data = try await perform("GET", url: url("v1/sync/devices"), body: nil)
        return try Self.decode(DeviceListReply.self, from: data).devices.map(\.linkedDevice)
    }

    /// `DELETE /v1/sync/devices/:id`. Any device of the group can unlink any other.
    public func unlinkDevice(id: String) async throws {
        let escaped = id.addingPercentEncoding(withAllowedCharacters: Self.pathComponentCharacters) ?? id
        _ = try await perform("DELETE", url: url("v1/sync/devices/\(escaped)"), body: nil)
    }

    /// `POST` the test payload to a channel's public webhook URL. No device secret is sent.
    public func sendTest(to webhookURL: URL) async throws {
        _ = try await perform("POST", url: webhookURL, body: Self.testBody, authenticated: false)
    }

    // MARK: - Transport

    private func url(_ path: String) -> URL {
        baseURL.appending(path: path)
    }

    private func perform(_ method: String, url: URL, body: Data?, authenticated: Bool = true) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if authenticated {
            request.setValue(deviceSecret, forHTTPHeaderField: "X-Device-Secret")
        }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw NotiAPIError.offline
        }

        guard let http = response as? HTTPURLResponse else {
            throw NotiAPIError.invalidResponse
        }
        if let error = Self.error(for: http, body: data) {
            throw error
        }
        return data
    }

    /// Path characters for ids from the server. Anything else is percent-encoded, so an id cannot change the path.
    private static let pathComponentCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))

    /// Status mapping plus the sync codes in the JSON `error` field (SPEC 4.3 error bodies).
    static func error(for response: HTTPURLResponse, body: Data) -> NotiAPIError? {
        let code = (try? JSONDecoder().decode(ErrorReply.self, from: body))?.error
        if response.statusCode == 409, code == "device_not_registered" { return .deviceNotRegistered }
        if response.statusCode == 409, code == "group_full" { return .groupFull }
        if response.statusCode == 400, code == "own_code" { return .ownCode }
        if response.statusCode == 404, code == "invalid_or_expired_code" { return .invalidCode }
        return error(for: response)
    }

    static func error(for response: HTTPURLResponse) -> NotiAPIError? {
        switch response.statusCode {
        case 200..<300:
            return nil
        case 401:
            return .unauthorized
        case 404:
            return .notFound
        case 410:
            return .gone
        case 429:
            let retryAfter = response.value(forHTTPHeaderField: "Retry-After")
                .flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            return .rateLimited(retryAfter: retryAfter)
        default:
            return .http(response.statusCode)
        }
    }

    // MARK: - Coding

    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            return try encoder.encode(value)
        } catch {
            throw NotiAPIError.invalidResponse
        }
    }

    private static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw NotiAPIError.invalidResponse
        }
    }

    private static func requireOK(_ ok: Bool) throws {
        guard ok else { throw NotiAPIError.invalidResponse }
    }

    private static func unix(_ date: Date) -> Int {
        Int(date.timeIntervalSince1970.rounded())
    }

    private static func date(fromUnix seconds: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(seconds))
    }

    // MARK: - Wire types

    private struct RegisterBody: Encodable {
        let platform: String
        let apnsToken: String
        let apnsEnv: String
        let bundleID: String

        enum CodingKeys: String, CodingKey {
            case platform
            case apnsToken = "apns_token"
            case apnsEnv = "apns_env"
            case bundleID = "bundle_id"
        }
    }

    private struct CreateChannelBody: Encodable {
        let name: String
    }

    /// `until_unix` must be present as `null` to clear a snooze, so it is encoded explicitly.
    private struct SnoozeBody: Encodable {
        let untilUnix: Int?

        enum CodingKeys: String, CodingKey { case untilUnix = "until_unix" }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            if let untilUnix {
                try container.encode(untilUnix, forKey: .untilUnix)
            } else {
                try container.encodeNil(forKey: .untilUnix)
            }
        }
    }

    private struct DeviceReply: Decodable {
        let ok: Bool
        let globalSnoozeUntil: Int?

        enum CodingKeys: String, CodingKey {
            case ok
            case globalSnoozeUntil = "global_snooze_until"
        }
    }

    private struct ChannelSnoozeReply: Decodable {
        let ok: Bool
        let snoozedUntil: Int?

        enum CodingKeys: String, CodingKey {
            case ok
            case snoozedUntil = "snoozed_until"
        }
    }

    private struct ErrorReply: Decodable {
        let error: String?
    }

    private struct ClaimBody: Encodable {
        let code: String
    }

    private struct PairCodeReply: Decodable {
        let code: String
        let expiresAt: Int

        enum CodingKeys: String, CodingKey {
            case code
            case expiresAt = "expires_at"
        }
    }

    private struct DeviceListReply: Decodable {
        let devices: [WireDevice]
    }

    private struct WireDevice: Decodable {
        let id: String
        let platform: String
        let isCurrent: Bool
        let linkedAt: Int

        enum CodingKeys: String, CodingKey {
            case id
            case platform
            case isCurrent = "is_current"
            case linkedAt = "linked_at"
        }

        var linkedDevice: LinkedDevice {
            LinkedDevice(
                id: id,
                platform: platform,
                isCurrent: isCurrent,
                linkedAt: Date(timeIntervalSince1970: TimeInterval(linkedAt))
            )
        }
    }

    private struct ChannelListReply: Decodable {
        let channels: [RemoteChannel]
    }
}
