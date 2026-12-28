import os
import UserNotifications
import NotiCore

/// Stores the push event in the App Group, then delivers the notification.
///
/// Delivery happens exactly once, when all of its parts are ready or when the system ends the extension:
/// - the store write finishing, or a 3 s cap, whichever comes first. A slow store never delays a notification;
///   the app imports any event the extension missed the next time it becomes active.
/// - only when the card has an image: its download (`CardImageLoader`, 8 s in total). The attachment gives the
///   collapsed banner its thumbnail. A notification without an image never waits for the network.
/// - `serviceExtensionTimeWillExpire`, which delivers whatever is ready.
final class NotificationService: UNNotificationServiceExtension {
    private static let storeTimeout: Duration = .seconds(3)

    /// The delivery still waiting for an answer. Used by `serviceExtensionTimeWillExpire`.
    private let current = OSAllocatedUnfairLock<ContentDelivery?>(initialState: nil)

    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        let event = PushPayload.event(from: request.content.userInfo, now: Date())
        let imageURL = event?.card?.image
        let delivery = ContentDelivery(content: request.content, handler: contentHandler, waitsForImage: imageURL != nil)
        current.withLock { $0 = delivery }

        Task {
            if let event {
                await Self.store(event)
            }
            delivery.storeFinished()
        }
        Task {
            try? await Task.sleep(for: Self.storeTimeout)
            delivery.storeFinished()
        }
        if let imageURL {
            Task {
                delivery.imageFinished(await CardImageLoader.file(for: imageURL))
            }
        }
    }

    override func serviceExtensionTimeWillExpire() {
        current.withLock { $0 }?.finishNow()
    }

    /// Best effort. Any failure (no configuration, no container, busy database) is ignored here,
    /// because the app imports delivered notifications later.
    private static func store(_ event: LocalEvent) async {
        guard let config = try? NotiConfig(bundle: .main),
              let store = try? AppGroupStore.open(appGroup: config.appGroup)
        else {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "noti", category: "extension").error("store unavailable, event not saved")
            return
        }
        if (try? await store.insert(event)) == true {
            StoreChangeSignal.post(appGroup: config.appGroup)
        }
    }
}

/// Calls the system content handler exactly once. The system can call the handler from any thread, so all state
/// sits behind a lock. The content is the one the system gave us, plus the image attachment when it arrived.
private final class ContentDelivery: @unchecked Sendable {
    private struct State {
        var storeDone = false
        var imageDone: Bool
        var imageFile: URL?
        var delivered = false
    }

    private let content: UNNotificationContent
    private let handler: (UNNotificationContent) -> Void
    private let state: OSAllocatedUnfairLock<State>

    init(content: UNNotificationContent, handler: @escaping (UNNotificationContent) -> Void, waitsForImage: Bool) {
        self.content = content
        self.handler = handler
        self.state = OSAllocatedUnfairLock(initialState: State(imageDone: !waitsForImage))
    }

    func storeFinished() {
        state.withLock { $0.storeDone = true }
        deliverIfReady()
    }

    func imageFinished(_ file: URL?) {
        state.withLock { state in
            state.imageDone = true
            state.imageFile = file
        }
        deliverIfReady()
    }

    /// The system is about to end the extension: deliver what we have, with or without the image.
    func finishNow() {
        deliver()
    }

    private func deliverIfReady() {
        let ready = state.withLock { $0.storeDone && $0.imageDone }
        if ready { deliver() }
    }

    /// Claims the delivery under the lock, so the handler runs once even when several paths race.
    private func deliver() {
        let claimed: URL?? = state.withLock { state -> URL?? in
            guard !state.delivered else { return nil }
            state.delivered = true
            return .some(state.imageFile)
        }
        guard let claimed else { return }
        handler(contentWithImage(claimed))
    }

    private func contentWithImage(_ file: URL?) -> UNNotificationContent {
        guard let mutable = content.mutableCopy() as? UNMutableNotificationContent else { return content }
        if let file, let attachment = try? UNNotificationAttachment(identifier: "noti-card-image", url: file) {
            mutable.attachments = [attachment]
        }
        return mutable
    }
}
