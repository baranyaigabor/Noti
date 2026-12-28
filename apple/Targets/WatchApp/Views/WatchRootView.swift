import NotiCore
import SwiftUI

/// STUB, owned by the Watch slice: the channel list, snooze and the pair flow (SPEC 7.3).
/// Only proves that the shared model reaches a Watch view.
struct WatchRootView: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        ZStack {
            NotiColor.bgPrimary.ignoresSafeArea()
            Text(L10n.string("app.name"))
                .font(.notiBrand)
                .foregroundStyle(NotiColor.textPrimary)
        }
    }
}
