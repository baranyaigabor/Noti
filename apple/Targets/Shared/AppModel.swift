import Foundation
import Observation
import UserNotifications
import NotiCore

/// App state shared by the iPhone, Mac and Watch apps: local store, server sync, device group and the notification flows.
///
/// Rules this type keeps:
/// - Local data is shown first. A failed or offline server call never removes local channels.
/// - Channel membership changes (create, delete, sync, claim, unlink) are ordered with `busyMutations` and
///   `mutationSequence`. A server list is applied only when no mutation was running while it was
///   requested, so an old list cannot undo a create or delete the server already accepted.
/// - Snoozes are optimistic in the UI and roll back on failure. The notification action path writes
///   the store only after the server accepted the change, and it never reads UI state.
/// - `store` is nil when configuration or the App Group store is unavailable. `errorMessage` says so.
/// - `isPreview` models (DEBUG only) use the real store in a temporary file, but never touch the
///   network, the notification center, the permission prompt or the platform services.
/// - Platform calls (remote notification registration, browser, Settings, group change) go through `PlatformServices`.
@MainActor
@Observable
final class AppModel {
    // MARK: Observed state

    private(set) var channels: [LocalChannel] = []
    private(set) var summary = AlertSummary(red: 0, yellow: 0, green: 0)
    private(set) var globalSnoozeUntil: Date?
    private(set) var isSyncing = false
    private(set) var notificationsDenied = false
    private(set) var revision = 0
    /// Every device of the device group, this one included. Empty until loaded.
    private(set) var linkedDevices: [LinkedDevice] = []
    var filter: SummaryFilter = .all
    var path: [String] = []
    /// Localised message for the UI to show. The UI sets it back to nil once shown.
    var errorMessage: String?

    /// Channels that pass the current summary filter, in list order.
    var visibleChannels: [LocalChannel] {
        SummaryAggregator.channels(channels, events: recentEvents, matching: filter, now: Date())
    }

    /// More than one device in the device group.
    var isLinked: Bool {
        linkedDevices.count > 1
    }

    /// The highest level of an unread event in the last 24 h (red before yellow). Nil when there is none.
    /// Green never counts. Opening a channel marks its events as read and updates this at once.
    var highestUnreadLevel: AlertLevel? {
        let windowStart = Date().addingTimeInterval(-Self.summaryWindow)
        let unread = Set(recentEvents.filter { !$0.isRead && $0.receivedAt >= windowStart }.map(\.level))
        if unread.contains(.red) { return .red }
        if unread.contains(.yellow) { return .yellow }
        return nil
    }

    /// Events of the last 24 hours whose channel still exists. The counters and the filter use these.
    private var recentEvents: [LocalEvent] = []

    // MARK: Dependencies (not observed)

    @ObservationIgnored private let store: AppGroupStore?
    @ObservationIgnored private let client: NotiAPIClient?
    @ObservationIgnored private let config: NotiConfig?
    @ObservationIgnored private let platform: any PlatformServices
    @ObservationIgnored private let isPreview: Bool

    // MARK: Coordination state (not observed)

    /// Hex APNs token, or empty until the system hands one out (simulator, or permission not granted).
    @ObservationIgnored private var apnsToken = ""
    /// The token that the last successful `PUT /v1/device` sent.
    @ObservationIgnored private var registeredToken: String?
    @ObservationIgnored private var isDeviceRegistered = false
    /// Registrations run one after another. Each one checks the current token when it runs.
    @ObservationIgnored private var registrationTask: Task<Bool, Never>?
    /// Coalesces concurrent refreshes (scene became active while a launch refresh runs).
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    /// Mutations in flight, including the store write that follows the server call.
    @ObservationIgnored private var busyMutations = 0
    /// Increases when any mutation starts.
    @ObservationIgnored private var mutationSequence = 0
    @ObservationIgnored private var hasLoaded = false
    @ObservationIgnored private var storeObservation: Task<Void, Never>?
    /// Counts snooze choices per channel (and `globalSnoozeKey`). A reply is applied only if no newer choice was made.
    @ObservationIgnored private var snoozeSequences: [String: Int] = [:]
    /// Channel to open once the store has loaded (notification tap during a cold start).
    @ObservationIgnored private var pendingNavigation: String?
    /// Automatic Mac app match per channel name (nil = no match). Cleared on refresh.
    @ObservationIgnored private var automaticTargetCache: [String: ChannelTarget?] = [:]

    private static let summaryWindow: TimeInterval = 24 * 60 * 60
    private static let eventLimit = 100
    private static let maxSyncAttempts = 3
    private static let globalSnoozeKey = "global"
    /// Lifetime of a pair code (docs/CONTRACT-PHASE3.md). Used only for previews.
    private static let pairCodeLifetime: TimeInterval = 5 * 60

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 25
        return URLSession(configuration: configuration)
    }()

    // MARK: Creation

    init(
        store: AppGroupStore?,
        client: NotiAPIClient?,
        config: NotiConfig?,
        platform: any PlatformServices = NoopPlatformServices(),
        isPreview: Bool = false,
        errorMessage: String? = nil
    ) {
        self.store = store
        self.client = client
        self.config = config
        self.platform = platform
        self.isPreview = isPreview
        self.errorMessage = errorMessage
    }

    /// The model for a real launch. A missing configuration or store gives a model with `errorMessage` set.
    static func live(platform: any PlatformServices) -> AppModel {
        do {
            let config = try resolvedConfig()
            let store = try AppGroupStore.open(appGroup: config.appGroup)
            let secret = try KeychainStore(service: config.bundleID, accessGroup: nil).deviceSecret()
            let client = NotiAPIClient(baseURL: config.apiBaseURL, deviceSecret: secret, session: session)
            return AppModel(store: store, client: client, config: config, platform: platform)
        } catch {
            return AppModel(
                store: nil,
                client: nil,
                config: nil,
                platform: platform,
                errorMessage: appError(for: error).errorDescription
            )
        }
    }

    /// Info.plist values. In DEBUG, `NOTI_API_BASE_URL` in the launch environment overrides the base URL.
    private static func resolvedConfig() throws -> NotiConfig {
        let bundleConfig = try NotiConfig(bundle: .main)
        #if DEBUG
        if let raw = ProcessInfo.processInfo.environment["NOTI_API_BASE_URL"], !raw.isEmpty {
            guard let url = URL(string: raw),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  url.host != nil
            else {
                throw NotiConfigError.invalid("NOTI_API_BASE_URL")
            }
            return NotiConfig(
                apiBaseURL: url,
                appGroup: bundleConfig.appGroup,
                apnsEnvironment: bundleConfig.apnsEnvironment,
                bundleID: bundleConfig.bundleID
            )
        }
        #endif
        return bundleConfig
    }

    // MARK: Launch

    /// Launch work for a real app: asks for permission, asks the system for a remote token, then refreshes
    /// (which registers the device). Registration happens even when permission is denied, with an empty
    /// token if none is available.
    func start() async {
        guard !isPreview, store != nil else { return }
        observeStoreChanges()
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        platform.registerForRemoteNotifications()
        await refresh()
    }

    /// The notification extension saves events in its own process. Shows them as soon as it says so.
    private func observeStoreChanges() {
        guard storeObservation == nil, let appGroup = config?.appGroup else { return }
        storeObservation = Task { [weak self] in
            for await _ in StoreChangeSignal.changes(appGroup: appGroup) {
                await self?.reload()
            }
        }
    }

    /// Called when the system returns a new remote token. Registers it with the server.
    func apnsTokenReceived(_ hexToken: String) async {
        guard !isPreview else { return }
        apnsToken = hexToken
        await ensureRegistered()
    }

    /// Silent push `noti_sync`: another device of the group changed something. Refreshes from the server.
    /// A lost push only delays the update, because the app also refreshes when it becomes active.
    func handleSilentPush() async {
        // A refresh that is already running may have read the server before this change. Let it finish, then read again.
        await refreshTask?.value
        await refresh()
    }

    // MARK: Refresh

    /// Imports delivered notifications, reloads the store, prunes, then syncs with the server.
    /// Concurrent calls share one run.
    func refresh() async {
        automaticTargetCache = [:]
        guard store != nil else { return }
        if let running = refreshTask {
            await running.value
            return
        }
        // The task clears itself, so that a caller arriving right after it ended starts a new read.
        let task = Task {
            await self.performRefresh()
            self.refreshTask = nil
        }
        refreshTask = task
        await task.value
    }

    private func performRefresh() async {
        guard let store else { return }
        if !isPreview {
            // The system may have failed to hand out a token earlier, for example while offline. Ask again.
            if apnsToken.isEmpty { platform.registerForRemoteNotifications() }
            notificationsDenied = await NotificationCenterBridge.authorizationDenied()
            await importDelivered(into: store)
        }
        do {
            try await store.prune(now: Date())
        } catch {
            report(error)
        }
        await reload()
        guard !isPreview else { return }
        await ensureRegistered()
        await syncWithServer(store)
        await purgeOrphanEvents(store)
        await reload()
        await loadLinkedDevices()
        platform.groupDidChange()
    }

    /// Adds events from notifications that the extension did not store (idempotent by event id).
    /// Notifications of channels that no longer exist are removed from Notification Center.
    private func importDelivered(into store: AppGroupStore) async {
        let delivered = await NotificationCenterBridge.delivered()
        guard !delivered.isEmpty else { return }
        do {
            let known = Set(try await store.channels().map(\.hookToken))
            var staleIdentifiers: [String] = []
            for item in delivered {
                guard let hookToken = item.hookToken else { continue }
                guard known.contains(hookToken) else {
                    staleIdentifiers.append(item.identifier)
                    continue
                }
                if let event = item.event {
                    _ = try await store.insert(event)
                }
            }
            if !staleIdentifiers.isEmpty {
                NotificationCenterBridge.remove(identifiers: staleIdentifiers)
            }
        } catch {
            report(error)
        }
    }

    /// Deletes events whose channel is gone. The summary already ignores them, this stops them piling up.
    private func purgeOrphanEvents(_ store: AppGroupStore) async {
        do {
            try await store.purgeOrphanEvents()
        } catch {
            report(error)
        }
    }

    /// Replaces the local channel set with the server list, unless a mutation overlapped the request.
    private func syncWithServer(_ store: AppGroupStore) async {
        guard let client else { return }
        isSyncing = true
        defer { isSyncing = false }
        for _ in 0..<Self.maxSyncAttempts {
            let sequenceAtStart = mutationSequence
            let busyAtStart = busyMutations
            let remote: [RemoteChannel]
            do {
                remote = try await client.listChannels()
            } catch {
                report(error, quietOffline: true)
                return
            }
            // A list requested while a create, delete, snooze, claim or unlink was running may miss or restore that change.
            // Drop it and ask again. The check and the store call below run in one main-actor step.
            guard busyAtStart == 0, busyMutations == 0, sequenceAtStart == mutationSequence else { continue }
            do {
                try await store.sync(remote: remote)
            } catch {
                report(error)
            }
            await reload()
            return
        }
    }

    /// Reads the store into the observed properties. Store failures set `errorMessage`.
    private func reload() async {
        guard let store else { return }
        do {
            let loaded = try await store.channels()
            let known = Set(loaded.map(\.hookToken))
            let windowEvents = try await store.events(since: Date().addingTimeInterval(-Self.summaryWindow))
            let events = windowEvents.filter { known.contains($0.hookToken) }
            let snooze = try await store.globalSnooze()

            channels = loaded
            recentEvents = events
            summary = SummaryAggregator.summarize(events, now: Date())
            globalSnoozeUntil = snooze
            path = path.filter { known.contains($0) }
            hasLoaded = true
            applyPendingNavigation()
            revision += 1
        } catch {
            report(error)
        }
    }

    // MARK: Device registration

    /// Runs `PUT /v1/device` unless the current token is already registered. Calls are serialised.
    @discardableResult
    private func ensureRegistered() async -> Bool {
        let previous = registrationTask
        let task = Task { () -> Bool in
            _ = await previous?.value
            if self.isDeviceRegistered && self.registeredToken == self.apnsToken {
                return true
            }
            return await self.performRegistration()
        }
        registrationTask = task
        return await task.value
    }

    private func performRegistration() async -> Bool {
        guard let client, let config, let store else { return false }
        let token = apnsToken
        let snoozeSequence = snoozeSequences[Self.globalSnoozeKey, default: 0]
        do {
            let globalSnooze = try await client.registerDevice(
                apnsToken: token,
                environment: config.apnsEnvironment,
                bundleID: config.bundleID
            )
            isDeviceRegistered = true
            registeredToken = token
            // The server is the authority for the global snooze, unless the user changed it meanwhile.
            guard isLatestSnooze(snoozeSequence, key: Self.globalSnoozeKey) else { return true }
            try await store.setGlobalSnooze(globalSnooze)
            globalSnoozeUntil = globalSnooze
            return true
        } catch {
            report(error, quietOffline: true)
            return false
        }
    }

    /// Runs a server call that needs a registered device. Waits for registration first. If the server
    /// answers 409 (`device_not_registered`), registers again and retries once. Throws `AppModelError`.
    private func registeredCall<T>(_ operation: () async throws -> T) async throws -> T {
        do {
            await ensureRegistered()
            do {
                return try await operation()
            } catch let error as NotiAPIError where error == .deviceNotRegistered || error == .http(409) {
                isDeviceRegistered = false
                await ensureRegistered()
                return try await operation()
            }
        } catch let error as AppModelError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw Self.appError(for: error)
        }
    }

    // MARK: Channels

    /// Creates a channel. Throws `AppModelError`, so the sheet can show the message inline.
    func createChannel(name: String) async throws -> LocalChannel {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 64 else { throw AppModelError.invalidName }
        guard let store else { throw AppModelError.notConfigured }

        beginMutation()
        defer { endMutation() }
        let remote: RemoteChannel
        do {
            if isPreview {
                remote = try Self.previewRemote(name: trimmed)
            } else {
                guard let client else { throw AppModelError.notConfigured }
                remote = try await registeredCall { try await client.createChannel(name: trimmed) }
            }
            try await store.upsert(remote)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw Self.appError(for: error)
        }
        await reload()
        platform.groupDidChange()
        return LocalChannel(
            hookToken: remote.hookToken,
            name: remote.name,
            webhookURL: remote.webhookURL,
            snoozedUntil: remote.snoozedUntil,
            createdAt: remote.createdAt
        )
    }

    /// Deletes a channel on the server, then locally, with its events and its delivered notifications.
    /// A channel the server no longer knows (404/410) is removed locally. Other failures keep it and set `errorMessage`.
    func deleteChannel(_ hookToken: String) async -> Bool {
        guard let store else {
            errorMessage = AppModelError.notConfigured.errorDescription
            return false
        }
        beginMutation()
        defer { endMutation() }
        if !isPreview, let client {
            do {
                try await client.deleteChannel(hookToken: hookToken)
            } catch NotiAPIError.notFound, NotiAPIError.gone {
                // Already revoked on the server. Remove the local copy.
            } catch {
                report(error)
                return false
            }
        }
        do {
            try await store.deleteChannel(hookToken)
        } catch {
            report(error)
            return false
        }
        await NotificationCenterBridge.removeDelivered(hookToken: hookToken)
        path.removeAll { $0 == hookToken }
        await reload()
        platform.groupDidChange()
        return true
    }

    /// Sets or clears a channel snooze. The change shows at once and rolls back if the server refuses it.
    func setSnooze(_ preset: SnoozePreset, for hookToken: String) async {
        guard let store else {
            errorMessage = AppModelError.notConfigured.errorDescription
            return
        }
        guard let before = channels.first(where: { $0.hookToken == hookToken }) else { return }
        let until = SnoozeCalculator.until(preset, from: Date(), calendar: .current)

        beginMutation()
        defer { endMutation() }
        let sequence = nextSnoozeSequence(key: hookToken)
        do {
            try await store.setSnooze(until, for: hookToken)
        } catch {
            report(error)
            return
        }
        await reload()
        guard !isPreview, let client else { return }
        do {
            let confirmed = try await client.setSnooze(until: until, hookToken: hookToken)
            guard isLatestSnooze(sequence, key: hookToken) else { return }
            try await store.setSnooze(confirmed, for: hookToken)
            platform.groupDidChange()
        } catch {
            guard isLatestSnooze(sequence, key: hookToken) else { return }
            try? await store.setSnooze(before.snoozedUntil, for: hookToken)
            report(error)
        }
        await reload()
    }

    /// Snoozes a channel from a notification action (SPEC 5.3). Does not depend on UI state: it sends the
    /// request, then updates the store only on success. The caller owns the background task and the completion.
    func snoozeFromNotification(hookToken: String, preset: SnoozePreset) async {
        guard !isPreview, let store, let client else { return }
        let until = SnoozeCalculator.until(preset, from: Date(), calendar: .current)
        beginMutation()
        defer { endMutation() }
        do {
            let confirmed = try await client.setSnooze(until: until, hookToken: hookToken)
            try await store.setSnooze(confirmed, for: hookToken)
            platform.groupDidChange()
        } catch {
            report(error)
        }
        await reload()
    }

    // MARK: Global snooze

    /// Sets or clears the global snooze. Optimistic, rolls back on failure. It stays per device.
    func setGlobalSnooze(_ preset: SnoozePreset) async {
        guard let store else {
            errorMessage = AppModelError.notConfigured.errorDescription
            return
        }
        let previous = globalSnoozeUntil
        let sequence = nextSnoozeSequence(key: Self.globalSnoozeKey)
        let until = SnoozeCalculator.until(preset, from: Date(), calendar: .current)
        do {
            try await store.setGlobalSnooze(until)
        } catch {
            report(error)
            return
        }
        globalSnoozeUntil = until
        guard !isPreview, let client else { return }
        do {
            let confirmed = try await client.setGlobalSnooze(until: until)
            guard isLatestSnooze(sequence, key: Self.globalSnoozeKey) else { return }
            try await store.setGlobalSnooze(confirmed)
            globalSnoozeUntil = confirmed
        } catch {
            guard isLatestSnooze(sequence, key: Self.globalSnoozeKey) else { return }
            globalSnoozeUntil = previous
            try? await store.setGlobalSnooze(previous)
            report(error)
        }
    }

    // MARK: Device group

    /// Reads the devices of the group from the server. Keeps the last list when the server cannot be reached.
    func loadLinkedDevices() async {
        guard !isPreview, let client else { return }
        do {
            linkedDevices = try await client.listDevices()
        } catch {
            report(error, quietOffline: true)
        }
    }

    /// Asks the server for a code another device can claim. Registers this device first if needed.
    func requestPairCode() async throws -> PairCode {
        if isPreview {
            return PairCode(code: "K7PX-4M2Q", expiresAt: Date().addingTimeInterval(Self.pairCodeLifetime))
        }
        guard let client else { throw AppModelError.notConfigured }
        return try await registeredCall { try await client.requestPairCode() }
    }

    /// Joins this device to the group of a code shown on another device, then refreshes. Throws `AppModelError`.
    /// Input that cannot be a code is rejected without a server call.
    func claimPairCode(_ code: String) async throws {
        guard PairCode.normalized(code) != nil else { throw AppModelError.api(.invalidCode) }
        if isPreview { return }
        guard let client else { throw AppModelError.notConfigured }

        beginMutation()
        do {
            _ = try await registeredCall { try await client.claimPairCode(code) }
        } catch {
            endMutation()
            throw error
        }
        endMutation()
        // The mutation has ended, so the refresh may apply the new list. Wait for a run that started before the claim.
        await refreshTask?.value
        await refresh()
        platform.groupDidChange()
    }

    /// Unlinks a device of the group. Any device may unlink any other, and the device stops receiving alerts at once.
    /// Unlinking this device clears its local channels and events. Global snooze stays on this device.
    /// Returns false and sets `errorMessage` when the server refuses.
    func unlinkDevice(_ id: String) async -> Bool {
        let isCurrent = linkedDevices.first { $0.id == id }?.isCurrent ?? false
        if isPreview {
            linkedDevices.removeAll { $0.id == id }
            if isCurrent, let store {
                await clearLocalGroupData(store)
            }
            return true
        }
        guard let client, let store else {
            errorMessage = AppModelError.notConfigured.errorDescription
            return false
        }

        beginMutation()
        do {
            try await client.unlinkDevice(id: id)
        } catch {
            endMutation()
            report(error)
            return false
        }
        if isCurrent {
            await clearLocalGroupData(store)
        }
        endMutation()

        await loadLinkedDevices()
        if !isCurrent {
            // Another device's channels may have been removed with the link. Ask the server again.
            await refreshTask?.value
            await refresh()
        }
        platform.groupDidChange()
        return true
    }

    /// Drops every local channel and event, and their delivered notifications. Used when this device leaves the group.
    private func clearLocalGroupData(_ store: AppGroupStore) async {
        for channel in channels {
            await NotificationCenterBridge.removeDelivered(hookToken: channel.hookToken)
        }
        do {
            try await store.sync(remote: [])
            try await store.purgeOrphanEvents()
        } catch {
            report(error)
        }
        path = []
        await reload()
    }

    // MARK: Events and tests

    func toggleFilter(_ selected: SummaryFilter) {
        filter = filter == selected ? .all : selected
    }

    /// Newest first. Opening a channel marks its events as read, so this is called when the detail opens.
    /// The events are read before they are marked, so the caller sees what was unread.
    func events(for hookToken: String) async -> [LocalEvent] {
        guard let store else { return [] }
        do {
            let events = try await store.events(for: hookToken, limit: Self.eventLimit)
            try await store.markRead(hookToken: hookToken)
            // Update the unread state in memory. A reload would bump `revision`, which the detail view reloads on.
            recentEvents = recentEvents.map { event in
                guard event.hookToken == hookToken else { return event }
                var read = event
                read.isRead = true
                return read
            }
            return events
        } catch {
            report(error)
            return []
        }
    }

    /// Sends the test payload to the channel's public webhook. Throws, so the sheet can show the result.
    func sendTest(to channel: LocalChannel) async throws {
        if isPreview { return }
        guard let client else { throw AppModelError.notConfigured }
        do {
            try await client.sendTest(to: channel.webhookURL)
        } catch {
            throw Self.appError(for: error)
        }
    }

    // MARK: Notification handling

    /// Tap on a notification, or its Open action (docs/CONTRACT-RICH.md, section 3). Runs the resolver's steps
    /// in order and stops at the first one that succeeds. The channel in Noti is always the last step.
    func handleNotificationTap(_ event: LocalEvent?) {
        guard let event else { return }
        // A tapped notification leaves Notification Center, so the import would miss it if the extension did not store it.
        Task { await handleForegroundNotification(event) }
        Task { await runTapSteps(for: event) }
    }

    private func runTapSteps(for event: LocalEvent) async {
        let explicit = try? await store?.channel(event.hookToken)?.target
        let context = TapContext(
            messageURL: event.url,
            openPath: event.openPath,
            explicitTarget: explicit,
            automaticTarget: explicit == nil ? automaticTarget(forChannelNamed: event.channelName) : nil
        )
        for step in ChannelTargetResolver.steps(for: context) {
            switch step {
            case .openURL(let url):
                if await platform.open(url) { return }
            case .openApp(let bundleID):
                if await platform.openApp(bundleID: bundleID) { return }
            case .showChannel:
                openChannel(fromNotification: event.hookToken)
                platform.showNotiChannel()
                return
            }
        }
    }

    // MARK: Tap target

    /// What "TAP OPENS" shows for a channel. `automatic` marks the Mac's name match, which the UI shows as AUTO.
    enum TapOpens: Equatable, Sendable {
        case target(ChannelTarget, automatic: Bool)
        case notiChannel
    }

    func tapOpens(for channel: LocalChannel) -> TapOpens {
        if let target = channel.target { return .target(target, automatic: false) }
        if let automatic = automaticTarget(forChannelNamed: channel.name) { return .target(automatic, automatic: true) }
        return .notiChannel
    }

    /// Sets where taps on the channel open. Stored on this device only (docs/CONTRACT-RICH.md, section 3).
    func setTarget(_ target: ChannelTarget, for hookToken: String) async throws {
        guard let store else { throw AppModelError.notConfigured }
        try await store.setTarget(target, for: hookToken)
        await reload()
    }

    /// Back to the default: the automatic Mac match, or the channel in Noti.
    func clearTarget(for hookToken: String) async {
        guard let store else { return }
        do {
            try await store.setTarget(nil, for: hookToken)
            await reload()
        } catch {
            report(error)
        }
    }

    /// Tries a target now, the way a tap would (the sheet's Test button). True when the system opened it.
    func openTarget(_ target: ChannelTarget) async -> Bool {
        switch target {
        case .link(let url): return await platform.open(url)
        case .app(let bundleID, _): return await platform.openApp(bundleID: bundleID)
        }
    }

    /// Installed app lookup by channel name. Cached until the next refresh, because it reads the disk.
    private func automaticTarget(forChannelNamed name: String) -> ChannelTarget? {
        if let cached = automaticTargetCache[name] { return cached }
        let found = platform.installedAppTarget(named: name)
        automaticTargetCache[name] = found
        return found
    }

    /// Opens a channel from a notification. If the store has not loaded yet, the channel opens after the
    /// first load. If the channel no longer exists, the list stays visible.
    func openChannel(fromNotification hookToken: String) {
        pendingNavigation = hookToken
        applyPendingNavigation()
    }

    private func applyPendingNavigation() {
        guard hasLoaded, let hookToken = pendingNavigation else { return }
        pendingNavigation = nil
        if channels.contains(where: { $0.hookToken == hookToken }) {
            path = [hookToken]
        }
    }

    /// A push arrived while the app was in the foreground. Stores it if its channel exists, then reloads.
    func handleForegroundNotification(_ event: LocalEvent?) async {
        guard let store else { return }
        if let event {
            do {
                let known = try await store.channels().contains { $0.hookToken == event.hookToken }
                if known {
                    _ = try await store.insert(event)
                }
            } catch {
                report(error)
            }
        }
        await reload()
    }

    func openNotificationSettings() {
        platform.openNotificationSettings()
    }

    // MARK: Helpers

    /// A channel that exists only locally, used by create in preview mode (no network).
    private static func previewRemote(name: String) throws -> RemoteChannel {
        let hookToken = "wh_preview_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        guard let url = URL(string: "https://preview.invalid/h/\(hookToken)") else {
            throw AppModelError.notConfigured
        }
        return RemoteChannel(hookToken: hookToken, webhookURL: url, name: name, snoozedUntil: nil, createdAt: Date())
    }

    private func nextSnoozeSequence(key: String) -> Int {
        let next = snoozeSequences[key, default: 0] + 1
        snoozeSequences[key] = next
        return next
    }

    private func isLatestSnooze(_ sequence: Int, key: String) -> Bool {
        snoozeSequences[key, default: 0] == sequence
    }

    private func beginMutation() {
        busyMutations += 1
        mutationSequence += 1
    }

    private func endMutation() {
        busyMutations -= 1
    }

    /// Sets `errorMessage` from any error, except cancellations and (when `quietOffline`) offline failures.
    private func report(_ error: Error, quietOffline: Bool = false) {
        if error is CancellationError { return }
        let mapped = Self.appError(for: error)
        if quietOffline, mapped == .api(.offline) { return }
        errorMessage = mapped.errorDescription
    }

    private static func appError(for error: Error) -> AppModelError {
        switch error {
        case let modelError as AppModelError: return modelError
        case let apiError as NotiAPIError: return .api(apiError)
        case is NotiConfigError: return .notConfigured
        case is AppGroupStoreError, is KeychainError: return .storage
        default: return .api(.invalidResponse)
        }
    }
}

/// Errors with a localised description, for the UI.
enum AppModelError: LocalizedError, Equatable, Sendable {
    case notConfigured
    case invalidName
    case storage
    case api(NotiAPIError)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return L10n.string("error.config")
        case .invalidName: return L10n.string("error.invalidName")
        case .storage: return L10n.string("error.storage")
        case .api(let error): return error.localizedMessage
        }
    }
}

#if DEBUG
extension AppModel {
    /// Value of the `-NotiPreviewData` launch argument (`filled` or `empty`), or nil for a normal launch.
    static var debugPreviewMode: String? {
        UserDefaults.standard.string(forKey: "NotiPreviewData")
    }

    /// A model with sample data and no network, permission prompt, notification center or platform access.
    /// The sample data is written to a temporary store. It appears once the first load finishes,
    /// so the first frame can be empty.
    static func preview(empty: Bool = false) -> AppModel {
        let databaseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("noti-preview-\(UUID().uuidString).sqlite")
        do {
            let store = try AppGroupStore(databaseURL: databaseURL)
            let model = AppModel(store: store, client: nil, config: nil, platform: NoopPlatformServices(), isPreview: true)
            Task { await model.seedPreview(empty: empty) }
            return model
        } catch {
            return AppModel(
                store: nil,
                client: nil,
                config: nil,
                platform: NoopPlatformServices(),
                isPreview: true,
                errorMessage: AppModelError.storage.errorDescription
            )
        }
    }

    private struct PreviewChannel {
        let name: String
        let snoozeMinutes: Double?
    }

    private struct PreviewEvent {
        let channel: Int
        let level: AlertLevel
        let minutesAgo: Double
        let title: String
        let body: String
    }

    private func seedPreview(empty: Bool) async {
        let now = Date()
        linkedDevices = [
            LinkedDevice(id: "preview-ios", platform: "ios", isCurrent: true, linkedAt: now.addingTimeInterval(-86_400)),
        ]
        if !empty {
            linkedDevices.append(
                LinkedDevice(id: "preview-macos", platform: "macos", isCurrent: false, linkedAt: now.addingTimeInterval(-3_600))
            )
        }
        guard let store, !empty else {
            await reload()
            return
        }
        let seedChannels: [PreviewChannel] = [
            PreviewChannel(name: "Prod Server", snoozeMinutes: 45),
            PreviewChannel(name: "GitHub", snoozeMinutes: nil),
            PreviewChannel(name: "Backup", snoozeMinutes: nil),
            PreviewChannel(name: "Monitor", snoozeMinutes: nil),
        ]
        let seedEvents: [PreviewEvent] = [
            PreviewEvent(channel: 0, level: .red, minutesAgo: 5, title: "Connection lost", body: "Timeout on port 443."),
            PreviewEvent(channel: 0, level: .yellow, minutesAgo: 40, title: "Slow response", body: "p95 > 800 ms"),
            PreviewEvent(channel: 0, level: .green, minutesAgo: 1500, title: "Health ok", body: "HTTP 200"),
            PreviewEvent(channel: 1, level: .green, minutesAgo: 12, title: "Push merge", body: "main ← feature/login"),
            PreviewEvent(channel: 1, level: .green, minutesAgo: 90, title: "CI passed", body: "Build #812"),
            PreviewEvent(channel: 2, level: .red, minutesAgo: 300, title: "Backup failed", body: "Exit code 1"),
            PreviewEvent(channel: 2, level: .green, minutesAgo: 700, title: "Backup done", body: "1.2 GB"),
            PreviewEvent(channel: 2, level: .yellow, minutesAgo: 1800, title: "Old event", body: "Outside 24 h"),
        ]

        for (index, sample) in seedChannels.enumerated() {
            let hookToken = "wh_preview_\(index)"
            guard let url = URL(string: "https://preview.invalid/h/\(hookToken)") else { continue }
            let remote = RemoteChannel(
                hookToken: hookToken,
                webhookURL: url,
                name: sample.name,
                snoozedUntil: sample.snoozeMinutes.map { now.addingTimeInterval($0 * 60) },
                createdAt: now.addingTimeInterval(-Double(index) * 3600)
            )
            try? await store.upsert(remote)
        }
        for sample in seedEvents {
            let channel = seedChannels[sample.channel]
            let event = LocalEvent(
                hookToken: "wh_preview_\(sample.channel)",
                channelName: channel.name,
                level: sample.level,
                title: sample.title,
                body: sample.body,
                receivedAt: now.addingTimeInterval(-sample.minutesAgo * 60)
            )
            _ = try? await store.insert(event)
        }

        // Rich samples: one card per template (PreviewCards), and a link target on NodeStats for the "TAP OPENS" row.
        for channel in PreviewCards.channels {
            guard let url = URL(string: "https://preview.invalid/h/\(channel.hookToken)") else { continue }
            let remote = RemoteChannel(
                hookToken: channel.hookToken,
                webhookURL: url,
                name: channel.name,
                snoozedUntil: nil,
                createdAt: now.addingTimeInterval(-7_200)
            )
            try? await store.upsert(remote)
        }
        for event in PreviewCards.events(now: now) {
            _ = try? await store.insert(event)
        }
        if let nodeStats = URL(string: "nodestats://") {
            try? await store.setTarget(.link(nodeStats), for: "wh_preview_nodestats")
        }
        await reload()
    }
}
#endif
