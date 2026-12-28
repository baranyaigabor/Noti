import SwiftUI
import NotiCore

/// What the expanded notification draws: the card of the event, in the `.notification` style.
/// Without a readable payload it shows only the app name, so the content is never empty.
struct NotificationContentRoot: View {
    let event: LocalEvent?
    let image: Image?

    var body: some View {
        Group {
            if let event {
                NotiCardView(
                    card: event.displayCard,
                    level: event.level,
                    sourceFallback: event.channelName,
                    receivedAt: event.receivedAt,
                    image: image,
                    style: .notification
                )
            } else {
                Text(verbatim: "Noti")
                    .font(.notiBody)
                    .foregroundStyle(NotiColor.textSecondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NotiColor.bgPrimary)
    }
}
