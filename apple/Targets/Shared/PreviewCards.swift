#if DEBUG
import Foundation
import NotiCore

/// Sample channels and events with a card for every template (docs/CONTRACT-RICH.md, section 1).
/// The texts follow the approved mockups (docs/design/rich-*.html). Used only by `AppModel.preview`.
enum PreviewCards {
    struct Channel {
        let name: String
        let hookToken: String
    }

    static let channels: [Channel] = [
        Channel(name: "NodeStats", hookToken: "wh_preview_nodestats"),
        Channel(name: "Uptime", hookToken: "wh_preview_uptime"),
        Channel(name: "GitHub", hookToken: "wh_preview_github"),
        Channel(name: "Stripe", hookToken: "wh_preview_stripe"),
        Channel(name: "Contact form", hookToken: "wh_preview_contact"),
        Channel(name: "Sentry", hookToken: "wh_preview_sentry"),
        Channel(name: "Home Assistant", hookToken: "wh_preview_ha"),
        Channel(name: "Seerr", hookToken: "wh_preview_seerr"),
        Channel(name: "Home server", hookToken: "wh_preview_home"),
    ]

    /// One event per template, plus a resolved state and a repeat, newest first.
    static func events(now: Date) -> [LocalEvent] {
        func event(
            _ channel: String,
            _ level: AlertLevel,
            minutesAgo: Double,
            title: String,
            body: String,
            subtitle: String,
            card: NotiCard,
            openPath: String? = nil
        ) -> LocalEvent {
            let token = channels.first { $0.name == channel }?.hookToken ?? "wh_preview_unknown"
            return LocalEvent(
                hookToken: token,
                channelName: channel,
                level: level,
                title: title,
                body: body,
                receivedAt: now.addingTimeInterval(-minutesAgo * 60),
                subtitle: subtitle,
                card: card,
                openPath: openPath
            )
        }

        return [
            // metric
            event("NodeStats", .red, minutesAgo: 5, title: "CPU 96% on home-server", body: "Above 90% for 5 min",
                  subtitle: "NodeStats · Critical",
                  card: NotiCard(
                      template: .metric, source: "NodeStats", badge: "CRITICAL", title: "CPU 96% on home-server",
                      value: "96.4%", label: "CPU USAGE",
                      bar: .init(value: 96.4, min: 0, max: 100, limit: 90, unit: "%"),
                      fields: [.init(k: "HOST", v: "home-server")], open: "Open node")),
            event("NodeStats", .green, minutesAgo: 60, title: "CPU back to normal on home-server", body: "Below 70% again",
                  subtitle: "NodeStats · Resolved",
                  card: NotiCard(
                      template: .metric, source: "NodeStats", badge: "RESOLVED", title: "CPU back to normal on home-server",
                      value: "41.2%", label: "CPU USAGE",
                      bar: .init(value: 41.2, min: 0, max: 100, limit: 90, unit: "%"))),
            // status
            event("Uptime", .red, minutesAgo: 12, title: "api.example.com is down", body: "No response for 3 checks",
                  subtitle: "Uptime · Critical",
                  card: NotiCard(template: .status, source: "Uptime", badge: "DOWN", title: "api.example.com is down",
                                 value: "DOWN", label: "HTTP CHECK", detail: "3 failed checks in a row")),
            // progress
            event("GitHub", .red, minutesAgo: 25, title: "Build failed on main", body: "Step 4 of 6: tests failed",
                  subtitle: "GitHub · Failed",
                  card: NotiCard(template: .progress, source: "GitHub", badge: "FAILED", title: "Build failed on main",
                                 steps: .init(total: 6, current: 4, state: .failed, label: "Tests"),
                                 open: "Open run")),
            // amount
            event("Stripe", .green, minutesAgo: 40, title: "€49.00 payment received", body: "Pro plan, monthly",
                  subtitle: "Stripe · Paid",
                  card: NotiCard(template: .amount, source: "Stripe", badge: "PAID", title: "€49.00 payment received",
                                 value: "€49.00", label: "PAYMENT", detail: "Pro plan · monthly")),
            // message
            event("Contact form", .yellow, minutesAgo: 70, title: "Anna K.", body: "Hi, is the Pro plan available for students?",
                  subtitle: "Contact form · New message",
                  card: NotiCard(template: .message, source: "Contact form", title: "New message", text: "Hi, is the Pro plan available for students?",
                                 from: "Anna K.")),
            // error
            event("Sentry", .red, minutesAgo: 95, title: "TypeError in checkout.ts:42", body: "Cannot read properties of undefined",
                  subtitle: "Sentry · Error",
                  card: NotiCard(template: .error, source: "Sentry", badge: "ERROR", title: "TypeError in checkout.ts:42",
                                 text: "Cannot read properties of undefined",
                                 code: .init(lines: [
                                     .init(n: 41, t: "const total = items.length"),
                                     .init(n: 42, t: "items is undefined"),
                                 ], mark: 42))),
            // image
            event("Home Assistant", .green, minutesAgo: 130, title: "Motion at front door", body: "Camera saw movement",
                  subtitle: "Home Assistant · Info",
                  card: NotiCard(template: .image, source: "Home Assistant", title: "Motion at front door",
                                 label: "CAMERA", image: URL(string: "https://images.example.test/front-door.jpg"))),
            // media
            event("Seerr", .yellow, minutesAgo: 200, title: "Dune: Part Two", body: "Anna requested Dune: Part Two",
                  subtitle: "Seerr · Waiting for approval",
                  card: NotiCard(template: .media, source: "Seerr", badge: "PENDING", title: "Dune: Part Two",
                                 detail: "Movie · 2024", text: "Anna requested Dune: Part Two",
                                 image: URL(string: "https://images.example.test/dune-part-two.jpg"), open: "Open request"),
                  openPath: "/requests/12"),
            // data (also what an unknown template becomes)
            event("Home server", .green, minutesAgo: 300, title: "backup ok", body: "1.2 GB, 4 items",
                  subtitle: "Home server · OK",
                  card: NotiCard(template: .data, source: "Home server", badge: "OK", title: "backup ok",
                                 fields: [.init(k: "SIZE", v: "1.2 GB"), .init(k: "ITEMS", v: "4")])),
            // text
            event("Home server", .green, minutesAgo: 420, title: "Deploy done", body: "v2.4.1 is live",
                  subtitle: "Home server",
                  card: NotiCard(template: .text, source: "Home server", title: "Deploy done", text: "v2.4.1 is live on production.")),
        ]
    }
}
#endif
