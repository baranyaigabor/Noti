import Foundation
import os
import WatchConnectivity

/// The Watch end of WatchConnectivity. Owned by `WatchPairing`.
///
/// WatchConnectivity calls its delegate on a background queue. The delegate methods are `nonisolated`, read
/// only Sendable values out of the framework's dictionaries, and hop to the main actor to report.
@MainActor
final class WatchSessionLink: NSObject {
    /// The session is active. Reported once per activation.
    var onActivated: (@MainActor () -> Void)?
    /// The iPhone became reachable or unreachable.
    var onReachabilityChanged: (@MainActor () -> Void)?
    /// The iPhone changed the group or its channels. Its application context carries the change marker.
    var onGroupChanged: (@MainActor () -> Void)?

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    /// True when the iPhone app can answer right now.
    var isPhoneReachable: Bool {
        WCSession.isSupported() && WCSession.default.isReachable
    }

    /// Asks the iPhone for a pair code. Never throws: a missing, failed or late answer is `.failure`.
    /// The request goes through `sendMessage`, which launches the iPhone app in the background when needed.
    func requestPairCode(timeout: Duration) async -> WatchLinkReply {
        guard WCSession.isSupported() else { return .failure(.unreachable) }
        return await withCheckedContinuation { (continuation: CheckedContinuation<WatchLinkReply, Never>) in
            let gate = ReplyGate(continuation)
            Self.sendPairRequest(gate: gate)
            Task {
                try? await Task.sleep(for: timeout)
                gate.finish(.failure(.unreachable))
            }
        }
    }

    /// Sends the request. The callbacks are built here, outside the main actor, on purpose: WatchConnectivity calls
    /// them on its own queue. A callback that inherited the main actor from this class traps when it runs there.
    private nonisolated static func sendPairRequest(gate: ReplyGate) {
        WCSession.default.sendMessage(
            [WatchLinkMessages.requestKey: WatchLinkMessages.pairCodeRequest],
            replyHandler: { reply in
                gate.finish(WatchLinkReply(dictionary: reply))
            },
            errorHandler: { _ in
                gate.finish(.failure(.unreachable))
            }
        )
    }
}

extension WatchSessionLink: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        if let error {
            watchLinkLogger.debug("Activation failed: \(error.localizedDescription, privacy: .public)")
        }
        let activated = activationState == .activated
        Task { @MainActor in
            if activated { self.onActivated?() }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.onReachabilityChanged?()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard applicationContext[WatchLinkMessages.groupMarkerKey] != nil else { return }
        Task { @MainActor in
            self.onGroupChanged?()
        }
    }
}

private let watchLinkLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "noti", category: "watch-link")

/// Resumes a continuation once, whichever comes first: the reply, the error, or the timeout.
private final class ReplyGate: Sendable {
    private let continuation: CheckedContinuation<WatchLinkReply, Never>
    private let finished = OSAllocatedUnfairLock(initialState: false)

    init(_ continuation: CheckedContinuation<WatchLinkReply, Never>) {
        self.continuation = continuation
    }

    func finish(_ reply: WatchLinkReply) {
        let first = finished.withLock { done -> Bool in
            guard !done else { return false }
            done = true
            return true
        }
        if first { continuation.resume(returning: reply) }
    }
}
