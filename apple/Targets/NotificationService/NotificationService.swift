import os
import UserNotifications
import NotiCore

/// Stores the push event in the App Group, then delivers the notification unchanged.
///
/// Content is delivered exactly once, from whichever comes first: the store write finishing, a 3 s cap,
/// or `serviceExtensionTimeWillExpire`. A slow or unavailable store never delays a notification. The app
/// imports any event the extension missed the next time it becomes active.
final class NotificationService: UNNotificationServiceExtension {
    private static let storeTimeout: Duration = .seconds(3)

    /// The delivery still waiting for an answer. Used by `serviceExtensionTimeWillExpire`.
    private let current = OSAllocatedUnfairLock<ContentDelivery?>(initialState: nil)

    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        let delivery = ContentDelivery(content: request.content, handler: contentHandler)
        current.withLock { $0 = delivery }

        let event = PushPayload.event(from: request.content.userInfo, now: Date())
        Task {
            if let event {
                await Self.store(event)
            }
            delivery.finish()
        }
        Task {
            try? await Task.sleep(for: Self.storeTimeout)
            delivery.finish()
        }
    }

    override func serviceExtensionTimeWillExpire() {
        current.withLock { $0 }?.finish()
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

/// Calls the system content handler at most once. The system can call the handler from any thread, so the
/// flag is guarded by a lock. The class is `@unchecked Sendable` only so the Tasks above can capture it.
/// Its stored values are never mutated after init, and the handler is called only through `finish()`.
private final class ContentDelivery: @unchecked Sendable {
    private let content: UNNotificationContent
    private let handler: (UNNotificationContent) -> Void
    private let finished = OSAllocatedUnfairLock(initialState: false)

    init(content: UNNotificationContent, handler: @escaping (UNNotificationContent) -> Void) {
        self.content = content
        self.handler = handler
    }

    func finish() {
        let shouldDeliver = finished.withLock { done -> Bool in
            guard !done else { return false }
            done = true
            return true
        }
        guard shouldDeliver else { return }
        handler(content)
    }
}
