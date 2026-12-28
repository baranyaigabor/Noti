import NotiCore
import SwiftUI

/// Watch entry point.
///
/// STUB, owned by the Watch slice: pairing on first launch, notification handling and WatchConnectivity are
/// added there. This file only has to compile and show that the shared model is injected.
@main
struct NotiWatchApp: App {
    @State private var appModel = AppModel.live(platform: WatchPlatformServices())

    init() {
        NotiFonts.register()
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(appModel)
        }
    }
}
