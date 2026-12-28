import Observation
import SwiftUI
import UserNotifications
import WatchKit
import NotiCore

/// The Watch's notification scene for `NOTI_ALERT` (docs/CONTRACT-RICH.md, section 9). The card is drawn in the
/// watch style. The Watch has no Open action: a tap on the banner opens the app, like the channel list does.
final class NotiNotificationController: WKUserNotificationHostingController<NotiNotificationContent> {
    private let state = NotiNotificationState()

    override var body: NotiNotificationContent {
        NotiNotificationContent(state: state)
    }

    override func didReceive(_ notification: UNNotification) {
        state.event = PushPayload.event(from: notification.request.content.userInfo, now: Date())
    }
}

/// The event the scene shows. Observed, so the view refreshes when the system delivers the notification.
@Observable
final class NotiNotificationState {
    var event: LocalEvent?
}

/// The scene's content: the card in the `.watch` style, or the app name when the payload has no event.
struct NotiNotificationContent: View {
    let state: NotiNotificationState

    var body: some View {
        Group {
            if let event = state.event {
                NotiCardView(
                    card: event.displayCard,
                    level: event.level,
                    sourceFallback: event.channelName,
                    receivedAt: event.receivedAt,
                    image: nil,
                    style: .watch
                )
            } else {
                Text(verbatim: "Noti")
                    .font(.notiBody)
                    .foregroundStyle(NotiColor.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
