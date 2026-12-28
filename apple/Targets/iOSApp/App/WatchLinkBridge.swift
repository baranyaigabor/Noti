import CryptoKit
import NotiCore
import os
import WatchConnectivity

/// The iPhone end of WatchConnectivity (SPEC 7.1, docs/CONTRACT-PHASE3.md).
///
/// - Answers the Watch's pair code request with `AppModel.requestPairCode`. The system launches the app in the
///   background for that message, so the answer does not need the app in front.
/// - Sends an application context marker when the group or the channel set changes, so the Watch refreshes. The
///   marker is a hash, so it carries no hook token and no device secret. An unchanged marker is not sent again.
/// - Everything here is best effort. "No paired Watch", "app not installed", "not reachable" and "not activated"
///   are normal states. They are never shown to the user.
@MainActor
final class WatchLinkBridge: NSObject {
    /// The app model. Set as soon as it exists. Requests that arrive before it are answered as not configured.
    weak var model: AppModel?

    private var pendingMarker: Task<Void, Never>?
    private var lastSentMarker: String?
    /// The last marker that was sent went to a Watch that belonged to the group.
    private var watchWasInGroup = false

    /// Starts WatchConnectivity. Call it after the model exists, so a request that launches the app finds it.
    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    /// The group or the channels may have changed. Bursts are coalesced, and a marker is sent only when it changed.
    func groupDidChange() {
        pendingMarker?.cancel()
        pendingMarker = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.sendMarkerIfChanged()
        }
    }

    private func sendMarkerIfChanged() {
        guard let model, WCSession.isSupported() else { return }
        // Only a Watch that is in the group needs the marker. Before it joins, it asks for its own pair code, and
        // the claim brings the channels. Once it has left, one more marker tells it to empty itself.
        let watchInGroup = model.linkedDevices.contains { $0.platform == "watchos" }
        guard watchInGroup || watchWasInGroup else { return }
        let marker = Self.marker(channels: model.channels, devices: model.linkedDevices)
        guard marker != lastSentMarker else { return }
        let session = WCSession.default
        // Not activated, no pair or no Watch app: nothing to tell, and that is not an error.
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        do {
            try session.updateApplicationContext([WatchLinkMessages.groupMarkerKey: marker])
            lastSentMarker = marker
            watchWasInGroup = watchInGroup
        } catch {
            watchBridgeLogger.debug("Marker not sent: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// A short digest of what the Watch needs to refresh for: channel tokens with their snooze, and device ids.
    /// It is hashed, so the marker never contains a hook token.
    static func marker(channels: [LocalChannel], devices: [LinkedDevice]) -> String {
        var parts = channels.map { channel in
            "\(channel.hookToken)|\(channel.snoozedUntil.map { String(Int($0.timeIntervalSince1970)) } ?? "-")"
        }.sorted()
        parts += devices.map { "device|\($0.id)" }.sorted()
        let digest = SHA256.hash(data: Data(parts.joined(separator: "\n").utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Answers a pair code request. Maps the model's errors to the wire failures. No secret is involved.
    private func pairCodeReply() async -> WatchLinkReply {
        guard let model else {
            watchBridgeLogger.notice("pair request: no model")
            return .failure(.notConfigured)
        }
        do {
            let pair = try await model.requestPairCode()
            watchBridgeLogger.notice("pair request: code issued")
            return .code(pair.code, expiresAt: pair.expiresAt.timeIntervalSince1970)
        } catch AppModelError.notConfigured {
            watchBridgeLogger.notice("pair request: not configured")
            return .failure(.notConfigured)
        } catch AppModelError.api(.offline) {
            watchBridgeLogger.notice("pair request: offline")
            return .failure(.offline)
        } catch {
            watchBridgeLogger.notice("pair request failed: \(String(describing: error), privacy: .public)")
            return .failure(.unavailable)
        }
    }
}

// WatchConnectivity calls these on a background queue. They read only Sendable values and hop to the main actor.
extension WatchLinkBridge: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        if let error {
            watchBridgeLogger.debug("Activation failed: \(error.localizedDescription, privacy: .public)")
        }
        Task { @MainActor in
            self.sendMarkerIfChanged()
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // The Watch moved to another iPhone. Activate again so this one can answer it.
        session.activate()
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        let request = message[WatchLinkMessages.requestKey] as? String
        watchBridgeLogger.notice("message received: \(request ?? "unknown", privacy: .public)")
        let reply = WatchReplyOnce(replyHandler)
        guard request == WatchLinkMessages.pairCodeRequest else {
            reply.send(.failure(.unavailable))
            return
        }
        Task { @MainActor in
            reply.send(await self.pairCodeReply())
        }
    }
}

private let watchBridgeLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "noti", category: "watch-link")

/// Calls a WatchConnectivity reply handler exactly once.
///
/// Why `@unchecked Sendable`: WatchConnectivity hands over a non-Sendable closure, and the answer is built on the
/// main actor. This wrapper only carries that one closure to the place that answers. It is called once, from
/// whichever thread finishes the work. The lock makes sure of the single call, and the value it sends is Sendable.
private final class WatchReplyOnce: @unchecked Sendable {
    private let handler: ([String: Any]) -> Void
    private let sent = OSAllocatedUnfairLock(initialState: false)

    init(_ handler: @escaping ([String: Any]) -> Void) {
        self.handler = handler
    }

    func send(_ reply: WatchLinkReply) {
        let first = sent.withLock { done -> Bool in
            guard !done else { return false }
            done = true
            return true
        }
        guard first else { return }
        handler(reply.dictionary)
    }
}
