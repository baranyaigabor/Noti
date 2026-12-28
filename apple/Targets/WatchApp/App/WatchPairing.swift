import Foundation
import NotiCore
import Observation
import os

private let pairingLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "noti", category: "watch-pairing")

/// The Watch's link to its device group, for the view layer. Injected into the SwiftUI environment.
///
/// - The first time, the Watch links itself: it asks the iPhone for a pair code over WatchConnectivity, claims it
///   with its own device secret, and then works on its own over the network.
/// - `linked` means the server lists more than one device of the group.
/// - A Watch that was linked and is found alone again was unlinked by a device of the group. It stays unlinked:
///   `state` is `failed` with a retry, and only `retry()` (a user request on the Watch) links it again.
/// - Automatic attempts run at start, when the iPhone becomes reachable, when the iPhone changes the group, and
///   when the app becomes active. `retry()` is the way on for the user.
@MainActor
@Observable
final class WatchPairing {
    enum State: Equatable {
        /// Reading the group from the server.
        case checking
        /// The iPhone cannot be reached. Retried when it becomes reachable, or on `retry()`.
        case waitingForPhone
        /// A pair code is being requested and claimed.
        case linking
        /// Linked: the group has more than one device.
        case linked
        /// Not linked, and no automatic attempt will run. `retry()` tries again.
        case failed(message: String)
    }

    private(set) var state: State = .checking {
        didSet { pairingLogger.notice("state \(String(describing: self.state), privacy: .public)") }
    }

    @ObservationIgnored private let model: AppModel
    /// Nil in previews, where WatchConnectivity and the network are not used for linking.
    @ObservationIgnored private let session: WatchSessionLink?
    @ObservationIgnored private var linkTask: Task<Void, Never>?
    /// Waits for the iPhone while `state` is `waitingForPhone`.
    @ObservationIgnored private var reachabilityTask: Task<Void, Never>?
    /// A user asked to link while the phone was out of reach. The wait then ends in a link, even after an unlink.
    @ObservationIgnored private var waitingUserRequested = false

    /// How long the iPhone may take to answer a pair code request.
    private static let phoneTimeout: Duration = .seconds(20)
    /// How often the Watch checks whether the iPhone is reachable while it waits.
    private static let reachabilityPoll: Duration = .seconds(3)

    init(model: AppModel, usesWatchConnectivity: Bool = true) {
        self.model = model
        guard usesWatchConnectivity else {
            session = nil
            return
        }
        let link = WatchSessionLink()
        session = link
        link.onActivated = { [weak self] in self?.runSync() }
        link.onReachabilityChanged = { [weak self] in
            guard self?.session?.isPhoneReachable == true else { return }
            self?.runSync()
        }
        link.onGroupChanged = { [weak self] in self?.runSync() }
    }

    // MARK: Entry points

    /// Launch. Connects to the iPhone, asks for permission and refreshes, then links if needed.
    func start() async {
        session?.activate()
        await model.start()
        evaluate()
    }

    /// The app became active, the iPhone changed the group, or the iPhone became reachable.
    func sync() async {
        await model.refresh()
        evaluate()
    }

    /// A silent push (`noti_sync`) arrived: another device changed the group or its channels.
    func handleSilentPush() async {
        await model.handleSilentPush()
        evaluate()
    }

    /// The user asked to link (the retry button). This is the only way to link after an unlink.
    func retry() {
        if model.isLinked {
            state = .linked
            return
        }
        startLinking(userRequested: true)
    }

    // MARK: State

    private func runSync() {
        Task { await sync() }
    }

    /// Derives `state` from the server's device list and the local memory of a link.
    private func evaluate() {
        if model.isLinked {
            if !WatchLinkMemory.hasLinked { WatchLinkMemory.setHasLinked(true) }
            state = .linked
            return
        }
        // A link attempt is running. It reports its own result when it ends.
        guard linkTask == nil else { return }
        if model.linkedDevices.isEmpty, WatchLinkMemory.hasLinked {
            // The group could not be read, for example offline. That says nothing about the link, so show the local data.
            state = .linked
            return
        }
        if WatchLinkMemory.hasLinked {
            // Linked before, alone now: a device of the group unlinked this Watch. Do not link again by itself.
            state = .failed(message: L10n.string("watch.pair.unlinked"))
            return
        }
        startLinking(userRequested: false)
    }

    private func startLinking(userRequested: Bool) {
        guard linkTask == nil else { return }
        if !userRequested, WatchLinkMemory.hasLinked { return }
        guard let session, session.isPhoneReachable else {
            waitingUserRequested = waitingUserRequested || userRequested
            state = .waitingForPhone
            watchForPhone()
            return
        }
        waitingUserRequested = false
        state = .linking
        linkTask = Task { [weak self] in
            await self?.linkWithPhone()
            self?.linkTask = nil
        }
    }

    /// Checks the phone again every few seconds while it is out of reach. WatchConnectivity reports a change once,
    /// and a flip that is over before the Watch looks is never reported. Each check only reads a flag. A request is
    /// sent only when the phone is reachable, so this does not create traffic.
    private func watchForPhone() {
        guard session != nil, reachabilityTask == nil else { return }
        reachabilityTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.reachabilityPoll)
                guard let self else { return }
                guard self.state == .waitingForPhone else { break }
                if self.session?.isPhoneReachable == true {
                    self.reachabilityTask = nil
                    self.startLinking(userRequested: self.waitingUserRequested)
                    return
                }
            }
            self?.reachabilityTask = nil
        }
    }

    // MARK: Linking

    /// One link attempt. A pair code that was just rejected (wrong, expired or used) gets one fresh request.
    private func linkWithPhone() async {
        guard let session else { return }
        for attempt in 1...2 {
            let reply = await session.requestPairCode(timeout: Self.phoneTimeout)
            let code: String
            switch reply {
            case let .code(value, _):
                pairingLogger.notice("pair code received, attempt \(attempt, privacy: .public)")
                code = value
            case let .failure(failure):
                pairingLogger.notice("phone failure \(failure.rawValue, privacy: .public)")
                guard failure == .unreachable else {
                    state = .failed(message: L10n.string("watch.pair.failed"))
                    return
                }
                state = .waitingForPhone
                watchForPhone()
                return
            }
            do {
                // Claims with this Watch's own secret. The model refreshes the group afterwards.
                try await model.claimPairCode(code)
                // The server accepted the claim, so this Watch is in the group even if the refresh after it failed.
                WatchLinkMemory.setHasLinked(true)
                state = .linked
                return
            } catch AppModelError.api(.invalidCode) where attempt == 1 {
                pairingLogger.notice("claim rejected, requesting a fresh code")
                continue
            } catch {
                pairingLogger.notice("claim failed: \(String(describing: error), privacy: .public)")
                state = .failed(message: error.localizedDescription)
                return
            }
        }
    }
}
