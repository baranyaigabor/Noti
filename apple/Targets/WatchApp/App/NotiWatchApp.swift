import NotiCore
import SwiftUI
import WatchKit

/// Watch entry point. The delegate owns the model and the pairing object. The views read both from the environment.
@main
struct NotiWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase

    init() {
        NotiFonts.register()
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(delegate.model)
                .environment(delegate.pairing)
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
                    let pairing = delegate.pairing
                    Task { await pairing.sync() }
                }
        }

        // The notification scene for NOTI_ALERT: the card in the watch style (docs/CONTRACT-RICH.md, section 9).
        WKNotificationScene(controller: NotiNotificationController.self, category: NotificationActions.categoryIdentifier)
    }
}
