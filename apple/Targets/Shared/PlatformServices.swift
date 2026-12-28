import Foundation

/// What differs per platform. Each app implements it in its own App/ folder and injects it into `AppModel`,
/// so the shared code never imports UIKit or AppKit (docs/CONTRACT-PHASE3.md).
@MainActor
protocol PlatformServices: AnyObject {
    /// Asks the system for a remote notification token. The token comes back through `AppModel.apnsTokenReceived`.
    func registerForRemoteNotifications()
    /// Opens a web link in the default browser. watchOS: no-op or the system handoff.
    func open(_ url: URL)
    /// Opens this app's page in the system Settings (notification permission).
    func openNotificationSettings()
    /// The device group or this device's channels changed. iOS tells the Watch to refresh. Other platforms: no-op.
    func groupDidChange()
}

/// Does nothing. Used by previews and tests, where no system service may be touched.
@MainActor
final class NoopPlatformServices: PlatformServices {
    func registerForRemoteNotifications() {}
    func open(_ url: URL) {}
    func openNotificationSettings() {}
    func groupDidChange() {}
}

/// Writes text to the system pasteboard. `CopyFeedbackState` calls it, so copy buttons stay platform neutral.
/// Each app sets `write` once at launch: iOS with `UIPasteboard`, macOS with `NSPasteboard`. watchOS keeps the no-op.
@MainActor
enum PasteboardWriter {
    static var write: (String) -> Void = { _ in }
}
