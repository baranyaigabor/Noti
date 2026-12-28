import AppKit
import NotiCore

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

    /// Shows the menu bar panel on the channel. Set by the app delegate, which owns the status item.
    var showChannelPanel: () -> Void = {}

    /// False when no app handles the link, so the next step runs.
    func open(_ url: URL) async -> Bool {
        NSWorkspace.shared.open(url)
    }

    /// Opens an app by bundle id. Works inside the sandbox: NSWorkspace only needs the app to be registered.
    func openApp(bundleID: String) async -> Bool {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return false }
        do {
            try await NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
            return true
        } catch {
            return false
        }
    }

    func installedAppTarget(named name: String) -> ChannelTarget? {
        InstalledApps.target(named: name)
    }

    /// The panel opens only when Noti itself is the target (docs/CONTRACT-RICH.md, section 3).
    func showNotiChannel() {
        showChannelPanel()
    }

    /// The Notifications pane of System Settings (macOS 13 and later use the extension identifier).
    func openNotificationSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }

    /// Empty on the Mac: only the iPhone talks to the Watch.
    func groupDidChange() {}
}
