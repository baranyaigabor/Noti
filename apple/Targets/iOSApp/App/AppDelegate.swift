import UIKit
import UserNotifications
import NotiCore

/// Owns the app model, so a background launch from a notification action works without a scene.
/// Sets up fonts, the notification delegate and category before launch finishes, and forwards APNs
/// token callbacks.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Created on first use. Background launches reach it before any window exists.
    private(set) lazy var model: AppModel = Self.makeModel()

    private static func makeModel() -> AppModel {
        #if DEBUG
        if AppModel.debugPreviewMode != nil {
            return AppModel.preview(empty: AppModel.debugPreviewMode == "empty")
        }
        #endif
        return AppModel.live()
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        NotiFonts.register()
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([NotificationActions.category()])
        Task { await model.start() }
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        let hexToken = deviceToken.map { String(format: "%02x", $0) }.joined()
        Task { await model.apnsTokenReceived(hexToken) }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        // No token. The device still registers with an empty token, so channels can be created.
    }

}

/// UserNotifications calls these on the main thread, but the SDK does not declare that isolation yet.
/// `@preconcurrency` keeps the MainActor type conforming without an unchecked wrapper.
extension AppDelegate: @preconcurrency UNUserNotificationCenterDelegate {
    /// A push arrived in the foreground: show it and update the list.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let event = PushPayload.event(from: notification.request.content.userInfo, now: Date())
        Task { await model.handleForegroundNotification(event) }
        completionHandler([.banner, .list, .sound])
    }

    /// Tap, or one of the snooze actions (which can run in the background).
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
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
}

/// Runs one notification snooze inside a background task. It calls the system completion exactly once,
/// whether the request succeeds, fails, or iOS ends the background time first.
@MainActor
private final class SnoozeJob {
    private let model: AppModel
    private let application = UIApplication.shared
    private var taskID = UIBackgroundTaskIdentifier.invalid
    private var completion: (() -> Void)?

    init(model: AppModel, completion: @escaping () -> Void) {
        self.model = model
        self.completion = completion
    }

    func run(hookToken: String, preset: SnoozePreset) {
        taskID = application.beginBackgroundTask(withName: "noti.snooze") { [weak self] in
            self?.finish()
        }
        Task {
            await model.snoozeFromNotification(hookToken: hookToken, preset: preset)
            self.finish()
        }
    }

    private func finish() {
        guard let completion else { return }
        self.completion = nil
        completion()
        if taskID != .invalid {
            application.endBackgroundTask(taskID)
            taskID = .invalid
        }
    }
}
