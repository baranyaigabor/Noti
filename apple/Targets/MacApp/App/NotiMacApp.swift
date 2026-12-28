import AppKit
import NotiCore
import SwiftUI
import UserNotifications

/// Mac entry point: a menu bar app (LSUIElement) with no main window and no Dock icon.
/// The status item and panel live in `MenuBarController`, the notification flows in `MacNotifications.swift`.
@main
struct NotiMacApp: App {
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate

    var body: some Scene {
        // The panel is the whole UI. A Settings scene has to exist, but its "Settings…" menu item is removed.
        Settings { EmptyView() }
            .commands { CommandGroup(replacing: .appSettings) {} }
    }
}

/// Owns the platform services, the app model and the shell. Sets up fonts, the notification delegate and
/// category, the status item, and remote token callbacks.
@MainActor
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    /// The Mac's platform services. Created first: the model receives it.
    private let platform = MacPlatformServices()

    /// Created on first use, once the delegate exists.
    private(set) lazy var model: AppModel = makeModel()

    /// What the panel's views call (close, launch at login, quit).
    private(set) lazy var shell = MacShell(model: model)

    /// Nil in snapshot mode and when another copy of Noti is already running.
    private(set) var menuBar: MenuBarController?

    private func makeModel() -> AppModel {
        #if DEBUG
        if let mode = AppModel.debugPreviewMode {
            return AppModel.preview(empty: mode == "empty")
        }
        #endif
        return AppModel.live(platform: platform)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotiFonts.register()

        #if DEBUG
        if let directory = MacDebugLaunch.snapshotDirectory {
            MacDebugLaunch.renderSnapshots(model: model, shell: shell, to: directory)
            return
        }
        #endif

        // Only one instance runs. A second launch exits; the first one keeps its status item.
        if Self.anotherInstanceIsRunning() {
            NSApp.terminate(nil)
            return
        }

        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([NotificationActions.category()])

        menuBar = MenuBarController(model: model, shell: shell)
        // The panel opens only when the model reports that Noti itself is the tap target.
        platform.showChannelPanel = { [weak self] in self?.menuBar?.showPanel() }
        Task { await model.start() }

        #if DEBUG
        if MacDebugLaunch.opensPanelAtLaunch {
            menuBar?.showPanel()
            MacDebugLaunch.reportStateAfterLaunch(model: model)
        }
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) {
        menuBar?.tearDown()
    }

    /// The panel is the app. Closing it (or its window) never quits the app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private static func anotherInstanceIsRunning() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        let own = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .contains { $0.processIdentifier != own && !$0.isTerminated }
    }

    func application(
        _ application: NSApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        let hexToken = deviceToken.map { String(format: "%02x", $0) }.joined()
        Task { await model.apnsTokenReceived(hexToken) }
    }

    func application(
        _ application: NSApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        // No token. The app still registers with an empty token, as on iPhone.
    }
}
