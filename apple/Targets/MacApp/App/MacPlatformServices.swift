import AppKit

/// The Mac's `PlatformServices`. Owned by `MacAppDelegate`. Creating it sets the pasteboard writer.
@MainActor
final class MacPlatformServices: PlatformServices {
    init() {
        PasteboardWriter.write = { text in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }

    func registerForRemoteNotifications() {
        NSApplication.shared.registerForRemoteNotifications()
    }

    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    /// The Notifications pane of System Settings (macOS 13 and later use the extension identifier).
    func openNotificationSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }

    /// Empty on the Mac: only the iPhone talks to the Watch.
    func groupDidChange() {}
}
