import Foundation
import WatchKit

/// The Watch's `PlatformServices`. Owned by `WatchAppDelegate` and injected into `AppModel`.
@MainActor
final class WatchPlatformServices: PlatformServices {
    func registerForRemoteNotifications() {
        WKApplication.shared().registerForRemoteNotifications()
    }

    /// The Watch has no browser. Channel taps open the channel in the app instead.
    func open(_ url: URL) async -> Bool { false }

    /// There is no notification Settings page on the Watch. The denied state is shown in the app.
    func openNotificationSettings() {}

    /// Only the iPhone sends the group change marker. The Watch refreshes on its own schedule.
    func groupDidChange() {}
}
