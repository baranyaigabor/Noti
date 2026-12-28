import Foundation
import UserNotifications
import NotiCore

/// The `NOTI_ALERT` category and its snooze actions (SPEC 5.3).
///
/// The actions have no options. `.authenticationRequired` would make iOS demand an unlocked device, which
/// would block the lock-screen snooze that the spec asks for. The keychain item and the App Group file are
/// readable after the first unlock, so the action works while the phone is locked.
enum NotificationActions {
    static let categoryIdentifier = "NOTI_ALERT"
    /// Opens the event like a tap (docs/CONTRACT-RICH.md, section 3). Foreground. iPhone and Mac only.
    static let open = "OPEN_EVENT"
    static let snooze15m = "SNOOZE_15M"
    static let snooze1h = "SNOOZE_1H"
    static let snooze8h = "SNOOZE_8H"

    /// `openAction` is false on watchOS, which has no Open action (docs/CONTRACT-RICH.md, section 8).
    static func category(openAction: Bool = true) -> UNNotificationCategory {
        var actions: [UNNotificationAction] = []
        if openAction {
            actions.append(UNNotificationAction(identifier: open, title: L10n.string("push.action.open"), options: [.foreground]))
        }
        actions += [
            UNNotificationAction(identifier: snooze15m, title: L10n.string("push.action.snooze15m"), options: []),
            UNNotificationAction(identifier: snooze1h, title: L10n.string("push.action.snooze1h"), options: []),
            UNNotificationAction(identifier: snooze8h, title: L10n.string("push.action.snooze8h"), options: []),
        ]
        return UNNotificationCategory(
            identifier: categoryIdentifier,
            actions: actions,
            intentIdentifiers: [],
            options: []
        )
    }

    static func preset(for actionIdentifier: String) -> SnoozePreset? {
        switch actionIdentifier {
        case snooze15m: return .m15
        case snooze1h: return .h1
        case snooze8h: return .h8
        default: return nil
        }
    }

    /// `noti.hook_token` from an APNs payload. Used when the full event does not parse.
    static func hookToken(in userInfo: [AnyHashable: Any]) -> String? {
        guard let noti = userInfo["noti"] as? [String: Any],
              let hookToken = noti["hook_token"] as? String,
              !hookToken.isEmpty
        else { return nil }
        return hookToken
    }
}

/// Wraps the notification center calls the app needs. Each function returns only Sendable values, so the
/// non-Sendable `UNNotification` objects never cross an actor boundary.
enum NotificationCenterBridge {
    struct Delivered: Sendable {
        let identifier: String
        let hookToken: String?
        let event: LocalEvent?
    }

    /// True when the user has turned notifications off in Settings.
    static func authorizationDenied() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus == .denied
    }

    static func delivered() async -> [Delivered] {
        let notifications = await UNUserNotificationCenter.current().deliveredNotifications()
        return notifications.map { notification in
            let userInfo = notification.request.content.userInfo
            return Delivered(
                identifier: notification.request.identifier,
                hookToken: NotificationActions.hookToken(in: userInfo),
                event: PushPayload.event(from: userInfo, now: Date())
            )
        }
    }

    static func remove(identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    /// Removes every delivered notification of one channel (used when the channel is deleted).
    static func removeDelivered(hookToken: String) async {
        let identifiers = await delivered()
            .filter { $0.hookToken == hookToken }
            .map(\.identifier)
        remove(identifiers: identifiers)
    }
}
