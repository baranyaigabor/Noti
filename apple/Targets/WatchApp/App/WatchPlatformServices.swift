import Foundation

/// The Watch's `PlatformServices`.
///
/// STUB, owned by the Watch slice. Remote notification registration and the system handoff for links are
/// implemented there. Until then every call is a no-op.
@MainActor
final class WatchPlatformServices: PlatformServices {
    func registerForRemoteNotifications() {}

    func open(_ url: URL) {}

    func openNotificationSettings() {}

    /// Tells the iPhone nothing: the Watch slice adds the WatchConnectivity request here.
    func groupDidChange() {}
}
