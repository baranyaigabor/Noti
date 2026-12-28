import SwiftUI

@main
struct NotiApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appDelegate.model)
                .preferredColorScheme(.dark)
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
                    Task { await appDelegate.model.refresh() }
                }
        }
    }
}
