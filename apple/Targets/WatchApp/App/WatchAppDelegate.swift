import NotiCore
import UserNotifications
import WatchKit

/// Owns the platform services, the app model and the pairing object. A silent push that launches the app
/// reaches it before any scene exists. Sets up the NOTI_ALERT category and forwards remote token callbacks.
@MainActor
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    /// The Watch's platform services. Created first: the model receives it.
    private let platform = WatchPlatformServices()

    /// Created on first use. The same model serves the app, notifications and the silent push.
    private(set) lazy var model: AppModel = Self.makeModel(platform: self.platform)

    /// The Watch's link to its device group. The views read it from the environment.
    private(set) lazy var pairing = WatchPairing(model: self.model, usesWatchConnectivity: !Self.isPreview)

    private static var isPreview: Bool {
        #if DEBUG
        AppModel.debugPreviewMode != nil
        #else
        false
        #endif
    }

    private static func makeModel(platform: any PlatformServices) -> AppModel {
        #if DEBUG
        if AppModel.debugPreviewMode != nil {
            return AppModel.preview(empty: AppModel.debugPreviewMode == "empty")
        }
        #endif
        return AppModel.live(platform: platform)
    }

    // MARK: Launch

    func applicationDidFinishLaunching() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([NotificationActions.category(openAction: false)])
        #if DEBUG
        // Test hook: a fresh Watch starts without the memory of an earlier link (`-NotiResetWatchLink YES`).
        if UserDefaults.standard.bool(forKey: "NotiResetWatchLink") {
            WatchLinkMemory.setHasLinked(false)
        }
        #endif
        let pairing = self.pairing
        // Permission, remote registration and the first refresh happen inside `start`. Then the link is checked.
        Task { await pairing.start() }
    }

    // MARK: Remote notifications

    func didRegisterForRemoteNotifications(withDeviceToken deviceToken: Data) {
        let hexToken = deviceToken.map { String(format: "%02x", $0) }.joined()
        let model = self.model
        Task { await model.apnsTokenReceived(hexToken) }
    }

    /// Silent push `noti_sync`: another device of the group changed something. The system completion is called once.
    func didReceiveRemoteNotification(
        _ userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (WKBackgroundFetchResult) -> Void
    ) {
        guard PushPayload.isSyncPush(userInfo) else {
            completionHandler(.noData)
            return
        }
        let completion = OnceCompletion(completionHandler)
        let pairing = self.pairing
        Task {
            await pairing.handleSilentPush()
            completion.finish(.newData)
        }
    }
}

/// Notification delegate. UserNotifications calls it on the main thread, but the SDK does not declare that isolation.
extension WatchAppDelegate: @preconcurrency UNUserNotificationCenterDelegate {
    /// A push arrived while the app is in front: store it and show it.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let event = PushPayload.event(from: notification.request.content.userInfo, now: Date())
        let model = self.model
        Task { await model.handleForegroundNotification(event) }
        completionHandler([.banner, .list, .sound])
    }

    /// Tap, or one of the snooze actions on the wrist. The Watch has no browser, so a tap always opens the channel.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let model = self.model

        if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            if let hookToken = NotificationActions.hookToken(in: userInfo) {
                model.openChannel(fromNotification: hookToken)
            }
            completionHandler()
            return
        }

        guard let preset = NotificationActions.preset(for: response.actionIdentifier),
              let hookToken = NotificationActions.hookToken(in: userInfo)
        else {
            completionHandler()
            return
        }
        let completion = OnceCompletion(completionHandler)
        Task {
            await model.snoozeFromNotification(hookToken: hookToken, preset: preset)
            completion.finish(())
        }
    }
}

/// Calls a system completion handler exactly once, when the work finishes.
@MainActor
private final class OnceCompletion<Value> {
    private var completion: ((Value) -> Void)?

    init(_ completion: @escaping (Value) -> Void) {
        self.completion = completion
    }

    func finish(_ value: Value) {
        guard let completion else { return }
        self.completion = nil
        completion(value)
    }
}
