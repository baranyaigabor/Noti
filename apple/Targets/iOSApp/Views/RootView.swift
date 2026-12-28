import NotiCore
import SwiftUI

/// Top-level iOS root view reading `AppModel` from the environment.
struct RootView: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        @Bindable var model = appModel

        NavigationStack(path: $model.path) {
            ChannelListView()
                .navigationDestination(for: String.self) { hookToken in
                    ChannelDetailView(hookToken: hookToken)
                }
        }
        .preferredColorScheme(.dark)
        .tint(NotiColor.textPrimary)
    }
}

#if DEBUG
#Preview("Root — Filled") {
    RootView()
        .environment(AppModel.preview(empty: false))
}

#Preview("Root — Empty") {
    RootView()
        .environment(AppModel.preview(empty: true))
}
#endif
