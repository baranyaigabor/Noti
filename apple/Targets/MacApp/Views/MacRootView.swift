import NotiCore
import SwiftUI

/// STUB, owned by the Mac slice: the 360 x 480 pt menu bar panel (SPEC 7.2). Only proves that the shared model
/// reaches a Mac view. The popover that hosts it is added with the status item.
struct MacRootView: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        ZStack {
            NotiColor.bgPrimary
            Text(L10n.string("app.name"))
                .font(.notiBrand)
                .foregroundStyle(NotiColor.textPrimary)
        }
        .frame(width: 360, height: 480)
    }
}
