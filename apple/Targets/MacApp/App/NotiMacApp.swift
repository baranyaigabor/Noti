import AppKit
import NotiCore
import SwiftUI

/// Mac entry point: a menu bar app (LSUIElement) with no main window.
///
/// STUB, owned by the Mac slice: the status item with the logo, the popover and the notification handling are
/// replaced there. This file only has to compile and show that the shared model is injected.
@main
struct NotiMacApp: App {
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

/// The NSApplication delegate. Owns the Mac platform services and the shared app model.
@MainActor
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    private let platform = MacPlatformServices()
    private(set) lazy var model: AppModel = AppModel.live(platform: platform)
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotiFonts.register()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = L10n.string("app.name")
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item

        Task { await model.start() }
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
