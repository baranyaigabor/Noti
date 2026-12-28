import AppKit
import NotiCore
import UserNotifications

/// Notification flows for the Mac (SPEC 5.3, docs/CONTRACT-PHASE3.md): foreground banner, tap, snooze actions,
/// silent sync push. The Mac has no background task limit like iOS, so each handler just calls its completion once.
extension MacAppDelegate: @preconcurrency UNUserNotificationCenterDelegate {
    /// A push arrived while the app is active: store it, show the banner, update the list.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let event = PushPayload.event(from: notification.request.content.userInfo, now: Date())
        Task { await model.handleForegroundNotification(event) }
        completionHandler([.banner, .list, .sound])
    }

    /// Tap, or a snooze action. A tap with a web link opens it in the default browser. Otherwise the panel opens on the channel.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        // The Open action behaves like a tap (docs/CONTRACT-RICH.md, section 8). The model decides where it goes.
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier || response.actionIdentifier == NotificationActions.open {
            model.handleNotificationTap(PushPayload.event(from: userInfo, now: Date()))
            completionHandler()
            return
        }
        guard let preset = NotificationActions.preset(for: response.actionIdentifier),
              let hookToken = NotificationActions.hookToken(in: userInfo)
        else {
            completionHandler()
            return
        }
        SnoozeJob(model: model, completion: completionHandler).run(hookToken: hookToken, preset: preset)
    }

    /// Silent push `noti_sync` (APNs `background`): another device of the group changed something.
    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        guard PushPayload.isSyncPush(userInfo) else { return }
        Task { await model.handleSilentPush() }
    }
}

/// Runs one notification snooze and calls the system completion exactly once, after the request finishes.
@MainActor
private final class SnoozeJob {
    private let model: AppModel
    private var completion: (() -> Void)?

    init(model: AppModel, completion: @escaping () -> Void) {
        self.model = model
        self.completion = completion
    }

    func run(hookToken: String, preset: SnoozePreset) {
        Task {
            await model.snoozeFromNotification(hookToken: hookToken, preset: preset)
            self.finish()
        }
    }

    private func finish() {
        guard let completion else { return }
        self.completion = nil
        completion()
    }
}
