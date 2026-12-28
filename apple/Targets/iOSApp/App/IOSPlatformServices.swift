import UIKit

/// The iPhone's `PlatformServices`. Owned by `AppDelegate` and injected into `AppModel`.
/// Creating it also sets the pasteboard writer, so copy buttons write to `UIPasteboard` with the light haptic.
@MainActor
final class IOSPlatformServices: PlatformServices {
    /// WatchConnectivity for the Watch: pair code answers and the group change marker.
    let watchLink = WatchLinkBridge()

    init() {
        PasteboardWriter.write = { text in
            UIPasteboard.general.string = text
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.impactOccurred()
        }
    }

    func registerForRemoteNotifications() {
        UIApplication.shared.registerForRemoteNotifications()
    }

    /// Reports whether iOS opened the link, so the tap can fall through to the next step.
    func open(_ url: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            UIApplication.shared.open(url, options: [:]) { success in
                continuation.resume(returning: success)
            }
        }
    }

    func openNotificationSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    /// Tells the Watch to refresh. The bridge sends a marker only when the group or the channels changed.
    func groupDidChange() {
        watchLink.groupDidChange()
    }
}
