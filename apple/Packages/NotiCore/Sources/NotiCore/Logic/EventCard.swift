import Foundation

/// The card for events that have none (old senders, or a card that did not decode).
public enum EventCard {
    /// The card to show for an event. The expanded notification hides the system's title and text, so a card whose
    /// focal part does not say what happened gets the event's title.
    public static func card(for event: LocalEvent) -> NotiCard {
        guard var card = event.card else { return fallback(for: event) }
        guard card.title == nil else { return card }
        switch card.template {
        case .data, .text, .image, .error, .status, .media: card.title = event.title
        case .metric, .progress, .amount, .message: break
        }
        return card
    }

    /// A plain text card: source is the channel, the title is the headline, the body is the text.
    public static func fallback(for event: LocalEvent) -> NotiCard {
        NotiCard(
            template: .text,
            source: event.channelName,
            title: event.title,
            text: event.body.isEmpty || event.body == event.title ? nil : event.body
        )
    }
}
