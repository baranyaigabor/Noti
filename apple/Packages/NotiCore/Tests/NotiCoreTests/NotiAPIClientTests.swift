import Foundation
import Testing
import os
@testable import NotiCore

typealias StubHandler = @Sendable (URLRequest) throws -> (URLResponse, Data)

/// Intercepts every request made by a session configured with this protocol.
/// The handler lives in a lock-guarded global, so suites using it must be `.serialized`.
final class StubURLProtocol: URLProtocol {
    static let handler = OSAllocatedUnfairLock<StubHandler?>(initialState: nil)

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler.withLock({ $0 }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        var request = self.request
        request.httpBody = request.httpBody ?? Self.readBodyStream(request.httpBodyStream)
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    private static func readBodyStream(_ stream: InputStream?) -> Data? {
        guard let stream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1_024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

@Suite("NotiAPIClient", .serialized)
struct NotiAPIClientTests {
    private static let secret = String(repeating: "a", count: 64)
    private static let token = "wh_abc123"

    private struct Sent: Sendable {
        let method: String?
        let path: String
        let secret: String?
        let accept: String?
        let contentType: String?
        let body: String?
        let url: String
    }

    private func http(_ status: Int, _ json: String, headers: [String: String], url: URL) throws -> (URLResponse, Data) {
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers) else {
            throw URLError(.badServerResponse)
        }
        return (response, Data(json.utf8))
    }

    private func client(_ handler: @escaping StubHandler) -> NotiAPIClient {
        StubURLProtocol.handler.withLock { $0 = handler }
        return NotiAPIClient(baseURL: Fixture.exampleBaseURL, deviceSecret: Self.secret, session: StubURLProtocol.makeSession())
    }

    /// Replies with a fixed status and body, and records what was sent.
    private func recordingClient(status: Int = 200, json: String, headers: [String: String] = [:]) -> (NotiAPIClient, OSAllocatedUnfairLock<Sent?>) {
        let sent = OSAllocatedUnfairLock<Sent?>(initialState: nil)
        let api = client { request in
            sent.withLock {
                $0 = Sent(
                    method: request.httpMethod,
                    path: request.url?.path ?? "",
                    secret: request.value(forHTTPHeaderField: "X-Device-Secret"),
                    accept: request.value(forHTTPHeaderField: "Accept"),
                    contentType: request.value(forHTTPHeaderField: "Content-Type"),
                    body: request.httpBody.map { String(decoding: $0, as: UTF8.self) },
                    url: request.url?.absoluteString ?? ""
                )
            }
            return try self.http(status, json, headers: headers, url: request.url ?? Fixture.exampleBaseURL)
        }
        return (api, sent)
    }

    private func sentRequest(_ recorder: OSAllocatedUnfairLock<Sent?>) throws -> Sent {
        try #require(recorder.withLock { $0 })
    }

    private var devicePlatform: String { NotiAPIClient.devicePlatform }

    // MARK: Endpoints: method, path, headers, exact JSON

    @Test func registerDeviceSendsExactRequestAndReadsNullSnooze() async throws {
        let (api, recorder) = recordingClient(json: #"{"ok":true,"global_snooze_until":null}"#)
        let snooze = try await api.registerDevice(apnsToken: "abc123", environment: "sandbox", bundleID: Fixture.exampleBundleID)

        let sent = try sentRequest(recorder)
        #expect(snooze == nil)
        #expect(sent.method == "PUT")
        #expect(sent.path == "/v1/device")
        #expect(sent.secret == Self.secret)
        #expect(sent.accept == "application/json")
        #expect(sent.contentType == "application/json")
        #expect(sent.body == #"{"apns_env":"sandbox","apns_token":"abc123","bundle_id":"com.example.noti","platform":"\#(devicePlatform)"}"#)
    }

    @Test func registerDeviceReturnsServerGlobalSnooze() async throws {
        let (api, _) = recordingClient(json: #"{"ok":true,"global_snooze_until":1766950000}"#)
        let snooze = try await api.registerDevice(apnsToken: "abc123", environment: "sandbox", bundleID: Fixture.exampleBundleID)
        #expect(snooze == Date(timeIntervalSince1970: 1_766_950_000))
    }

    @Test func setGlobalSnoozeToNilSendsExplicitNull() async throws {
        let (api, recorder) = recordingClient(json: #"{"ok":true,"global_snooze_until":null}"#)
        let snooze = try await api.setGlobalSnooze(until: nil)

        let sent = try sentRequest(recorder)
        #expect(snooze == nil)
        #expect(sent.method == "PATCH")
        #expect(sent.path == "/v1/device/snooze")
        #expect(sent.secret == Self.secret)
        #expect(sent.body == #"{"until_unix":null}"#)
    }

    @Test func setGlobalSnoozeSendsUnixSeconds() async throws {
        let (api, recorder) = recordingClient(json: #"{"ok":true,"global_snooze_until":1766950000}"#)
        let snooze = try await api.setGlobalSnooze(until: Date(timeIntervalSince1970: 1_766_950_000.4))

        let sent = try sentRequest(recorder)
        #expect(sent.body == #"{"until_unix":1766950000}"#)
        #expect(snooze == Date(timeIntervalSince1970: 1_766_950_000))
    }

    @Test func listChannelsIsBodilessGetAndDecodesWireChannels() async throws {
        let json = #"{"channels":[{"hook_token":"wh_abc123","webhook_url":"https://api.example.test/h/wh_abc123","name":"Prod","snoozed_until":null,"created_at":1766900000}]}"#
        let (api, recorder) = recordingClient(json: json)
        let channels = try await api.listChannels()

        let sent = try sentRequest(recorder)
        #expect(sent.method == "GET")
        #expect(sent.path == "/v1/channels")
        #expect(sent.secret == Self.secret)
        #expect(sent.body == nil)
        #expect(channels.count == 1)
        #expect(channels.first?.hookToken == Self.token)
        #expect(channels.first?.name == "Prod")
        #expect(channels.first?.createdAt == Date(timeIntervalSince1970: 1_766_900_000))
    }

    @Test func createChannelPostsNameAndDecodesCreatedChannel() async throws {
        let json = #"{"hook_token":"wh_abc123","webhook_url":"https://api.example.test/h/wh_abc123","name":"Prod Server","snoozed_until":null,"created_at":1766900000}"#
        let (api, recorder) = recordingClient(status: 201, json: json)
        let channel = try await api.createChannel(name: "Prod Server")

        let sent = try sentRequest(recorder)
        #expect(sent.method == "POST")
        #expect(sent.path == "/v1/channels")
        #expect(sent.secret == Self.secret)
        #expect(sent.body == #"{"name":"Prod Server"}"#)
        #expect(channel.hookToken == Self.token)
        #expect(channel.webhookURL.absoluteString == "https://api.example.test/h/wh_abc123")
    }

    @Test func setSnoozeHitsChannelPathWithUnixSeconds() async throws {
        let (api, recorder) = recordingClient(json: #"{"ok":true,"hook_token":"wh_abc123","snoozed_until":1766950000}"#)
        let snooze = try await api.setSnooze(until: Date(timeIntervalSince1970: 1_766_950_000), hookToken: Self.token)

        let sent = try sentRequest(recorder)
        #expect(sent.method == "PATCH")
        #expect(sent.path == "/v1/channels/wh_abc123/snooze")
        #expect(sent.secret == Self.secret)
        #expect(sent.body == #"{"until_unix":1766950000}"#)
        #expect(snooze == Date(timeIntervalSince1970: 1_766_950_000))
    }

    @Test func setSnoozeNilClearsWithExplicitNull() async throws {
        let (api, recorder) = recordingClient(json: #"{"ok":true,"hook_token":"wh_abc123","snoozed_until":null}"#)
        let snooze = try await api.setSnooze(until: nil, hookToken: Self.token)
        #expect(try sentRequest(recorder).body == #"{"until_unix":null}"#)
        #expect(snooze == nil)
    }

    @Test func deleteChannelSendsDeleteToChannelPath() async throws {
        let (api, recorder) = recordingClient(json: #"{"deleted":true}"#)
        try await api.deleteChannel(hookToken: Self.token)

        let sent = try sentRequest(recorder)
        #expect(sent.method == "DELETE")
        #expect(sent.path == "/v1/channels/wh_abc123")
        #expect(sent.secret == Self.secret)
        #expect(sent.body == nil)
    }

    @Test func sendTestPostsExactBodyToWebhookWithoutDeviceSecret() async throws {
        let (api, recorder) = recordingClient(json: #"{"ok":true}"#)
        try await api.sendTest(to: try #require(URL(string: "https://api.example.test/h/wh_abc123")))

        let sent = try sentRequest(recorder)
        #expect(sent.method == "POST")
        #expect(sent.url == "https://api.example.test/h/wh_abc123")
        #expect(sent.secret == nil)
        #expect(sent.contentType == "application/json")
        #expect(sent.body == #"{"level":"green","title":"Noti","body":"Test notification received."}"#)
    }

    // MARK: Error mapping

    @Test func httpStatusesMapToTypedErrors() async throws {
        let cases: [(status: Int, headers: [String: String], expected: NotiAPIError)] = [
            (401, [:], .unauthorized),
            (404, [:], .notFound),
            (410, [:], .gone),
            (429, [:], .rateLimited(retryAfter: nil)),
            (429, ["Retry-After": "30"], .rateLimited(retryAfter: 30)),
            (400, [:], .http(400)),
            (500, [:], .http(500)),
            (503, [:], .http(503)),
        ]
        for testCase in cases {
            let (api, _) = recordingClient(status: testCase.status, json: "{}", headers: testCase.headers)
            await #expect(throws: testCase.expected) {
                try await api.listChannels()
            }
        }
    }

    @Test func errorsAreMappedOnEveryEndpointNotJustOne() async throws {
        let (api, _) = recordingClient(status: 401, json: "{}")
        await #expect(throws: NotiAPIError.unauthorized) {
            try await api.registerDevice(apnsToken: "t", environment: "sandbox", bundleID: Fixture.exampleBundleID)
        }
        await #expect(throws: NotiAPIError.unauthorized) {
            try await api.setGlobalSnooze(until: nil)
        }
        await #expect(throws: NotiAPIError.unauthorized) {
            try await api.createChannel(name: "x")
        }
        await #expect(throws: NotiAPIError.unauthorized) {
            try await api.setSnooze(until: nil, hookToken: Self.token)
        }
        await #expect(throws: NotiAPIError.unauthorized) {
            try await api.deleteChannel(hookToken: Self.token)
        }
    }

    @Test func sendTestMapsGoneWhenChannelWasDeleted() async throws {
        let (api, _) = recordingClient(status: 410, json: #"{"error":"channel_deleted_or_invalid"}"#)
        await #expect(throws: NotiAPIError.gone) {
            try await api.sendTest(to: try #require(URL(string: "https://api.example.test/h/wh_abc123")))
        }
    }

    @Test func transportFailureMapsToOffline() async throws {
        let api = client { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: NotiAPIError.offline) {
            try await api.listChannels()
        }
    }

    @Test func cancellationIsNotReportedAsOffline() async throws {
        let api = client { _ in throw URLError(.cancelled) }
        await #expect(throws: CancellationError.self) {
            try await api.listChannels()
        }
    }

    @Test func nonHTTPResponseIsInvalidResponse() async throws {
        let api = client { request in
            let url = request.url ?? Fixture.exampleBaseURL
            let response = URLResponse(url: url, mimeType: "text/plain", expectedContentLength: 2, textEncodingName: nil)
            return (response, Data("ok".utf8))
        }
        await #expect(throws: NotiAPIError.invalidResponse) {
            try await api.listChannels()
        }
    }

    @Test func malformedSuccessBodyIsInvalidResponse() async throws {
        let (api, _) = recordingClient(json: "this is not json")
        await #expect(throws: NotiAPIError.invalidResponse) {
            try await api.listChannels()
        }
    }

    @Test func successBodyMissingRequiredFieldIsInvalidResponse() async throws {
        let (api, _) = recordingClient(json: #"{"channels":[{"hook_token":"wh_abc123"}]}"#)
        await #expect(throws: NotiAPIError.invalidResponse) {
            try await api.listChannels()
        }
    }

    // MARK: Device group (docs/CONTRACT-PHASE3.md)

    @Test func requestPairCodePostsWithoutBodyAndReadsCode() async throws {
        let (api, recorder) = recordingClient(json: #"{"code":"K7PX-4M2Q","expires_at":1766950300}"#)
        let pair = try await api.requestPairCode()

        let sent = try sentRequest(recorder)
        #expect(sent.method == "POST")
        #expect(sent.path == "/v1/sync/pair-code")
        #expect(sent.secret == Self.secret)
        #expect(sent.body == nil)
        #expect(pair == PairCode(code: "K7PX-4M2Q", expiresAt: Date(timeIntervalSince1970: 1_766_950_300)))
    }

    @Test func claimPairCodeSendsNormalizedCodeAndReadsChannels() async throws {
        let json = #"{"channels":[{"hook_token":"wh_abc123","webhook_url":"https://api.example.test/h/wh_abc123","name":"Prod","snoozed_until":null,"created_at":1766900000}]}"#
        let (api, recorder) = recordingClient(json: json)
        let channels = try await api.claimPairCode("k7px-4m2q")

        let sent = try sentRequest(recorder)
        #expect(sent.method == "POST")
        #expect(sent.path == "/v1/sync/claim")
        #expect(sent.secret == Self.secret)
        #expect(sent.body == #"{"code":"K7PX4M2Q"}"#)
        #expect(channels.map(\.hookToken) == [Self.token])
    }

    @Test func claimPairCodeRejectsMalformedCodeWithoutCallingServer() async throws {
        let (api, recorder) = recordingClient(json: "{}")
        await #expect(throws: NotiAPIError.invalidCode) {
            try await api.claimPairCode("K7")
        }
        #expect(recorder.withLock { $0 } == nil)
    }

    @Test func claimWithoutCodeInTheBodyIsInvalidCode() async throws {
        let (api, _) = recordingClient(status: 404, json: "{}")
        await #expect(throws: NotiAPIError.invalidCode) {
            try await api.claimPairCode("K7PX-4M2Q")
        }
    }

    @Test func listDevicesReadsLinkedDevices() async throws {
        let json = #"{"devices":[{"id":"dev_1","platform":"ios","is_current":true,"linked_at":1766900000},{"id":"dev_2","platform":"macos","is_current":false,"linked_at":1766900500}]}"#
        let (api, recorder) = recordingClient(json: json)
        let devices = try await api.listDevices()

        let sent = try sentRequest(recorder)
        #expect(sent.method == "GET")
        #expect(sent.path == "/v1/sync/devices")
        #expect(sent.secret == Self.secret)
        #expect(devices == [
            LinkedDevice(id: "dev_1", platform: "ios", isCurrent: true, linkedAt: Date(timeIntervalSince1970: 1_766_900_000)),
            LinkedDevice(id: "dev_2", platform: "macos", isCurrent: false, linkedAt: Date(timeIntervalSince1970: 1_766_900_500)),
        ])
    }

    @Test func unlinkDeviceDeletesItsPath() async throws {
        let (api, recorder) = recordingClient(json: #"{"removed":true}"#)
        try await api.unlinkDevice(id: "dev_2")

        let sent = try sentRequest(recorder)
        #expect(sent.method == "DELETE")
        #expect(sent.path == "/v1/sync/devices/dev_2")
        #expect(sent.secret == Self.secret)
        #expect(sent.body == nil)
    }

    @Test func syncErrorCodesMapToTypedErrors() async throws {
        let cases: [(status: Int, body: String, expected: NotiAPIError)] = [
            (409, #"{"error":"device_not_registered"}"#, .deviceNotRegistered),
            (409, #"{"error":"group_full"}"#, .groupFull),
            (400, #"{"error":"own_code"}"#, .ownCode),
            (404, #"{"error":"invalid_or_expired_code"}"#, .invalidCode),
            (409, #"{"error":"conflict"}"#, .http(409)),
            (404, #"{"error":"not_found"}"#, .notFound),
        ]
        for testCase in cases {
            let (api, _) = recordingClient(status: testCase.status, json: testCase.body)
            await #expect(throws: testCase.expected) {
                try await api.requestPairCode()
            }
        }
    }

    @Test func deviceNotRegisteredIsMappedOnEveryEndpoint() async throws {
        let (api, _) = recordingClient(status: 409, json: #"{"error":"device_not_registered"}"#)
        await #expect(throws: NotiAPIError.deviceNotRegistered) {
            try await api.createChannel(name: "x")
        }
        await #expect(throws: NotiAPIError.deviceNotRegistered) {
            try await api.claimPairCode("K7PX4M2Q")
        }
    }
}
