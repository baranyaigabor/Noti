import Foundation

/// Reads the `noti` dictionary that the backend adds to every APNs push (SPEC 4.5).
public enum PushPayload {
    /// Returns nil when `noti` is absent or its required fields are invalid.
    /// Only http/https `url` values are kept. `receivedAt` is `sent_at`, or `now` when it is missing.
    public static func event(from userInfo: [AnyHashable: Any], now: Date) -> LocalEvent? {
        guard let noti = userInfo["noti"] as? [String: Any],
              let idString = noti["event_id"] as? String,
              let id = UUID(uuidString: idString),
              let hookToken = nonEmptyString(noti["hook_token"]),
              let channelName = nonEmptyString(noti["channel_name"])
        else { return nil }

        let (title, body) = alertText(userInfo["aps"], fallbackTitle: channelName)
        return LocalEvent(
            id: id,
            hookToken: hookToken,
            channelName: channelName,
            level: AlertLevel(lenient: noti["level"] as? String),
            title: title,
            body: body,
            url: httpURL(noti["url"] as? String),
            receivedAt: unixDate(noti["sent_at"]) ?? now,
            isRead: false,
            subtitle: alertSubtitle(userInfo["aps"]),
            card: decodeCard(noti["card"]),
            openPath: openPath(noti["open_path"] as? String)
        )
    }

    /// `noti.card` through JSON. A card that does not decode is dropped, and the event is kept.
    static func decodeCard(_ value: Any?) -> NotiCard? {
        guard let value, JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value)
        else { return nil }
        return try? JSONDecoder().decode(NotiCard.self, from: data)
    }

    /// `noti.open_path` must start with exactly one `/`. Anything else is dropped.
    static func openPath(_ raw: String?) -> String? {
        guard let raw, raw.hasPrefix("/"), !raw.hasPrefix("//"), raw.count <= 2048 else { return nil }
        return raw
    }

    /// True for the silent push that asks the app to refresh from the server (`"noti_sync": 1`, docs/CONTRACT-PHASE3.md).
    public static func isSyncPush(_ userInfo: [AnyHashable: Any]) -> Bool {
        switch userInfo["noti_sync"] {
        case let number as NSNumber: return number.intValue == 1 && CFGetTypeID(number) != CFBooleanGetTypeID()
        case let number as Int: return number == 1
        default: return false
        }
    }

    private static func nonEmptyString(_ value: Any?) -> String? {
        guard let string = value as? String, !string.isEmpty else { return nil }
        return string
    }

    /// `aps.alert` is either a dictionary with title/body or a plain string (the body).
    private static func alertText(_ aps: Any?, fallbackTitle: String) -> (title: String, body: String) {
        guard let aps = aps as? [String: Any] else { return (fallbackTitle, "") }
        switch aps["alert"] {
        case let alert as [String: Any]:
            return (alert["title"] as? String ?? fallbackTitle, alert["body"] as? String ?? "")
        case let text as String:
            return (fallbackTitle, text)
        default:
            return (fallbackTitle, "")
        }
    }

    /// `aps.alert.subtitle`, when the alert is a dictionary and has a non-empty subtitle.
    private static func alertSubtitle(_ aps: Any?) -> String? {
        guard let aps = aps as? [String: Any], let alert = aps["alert"] as? [String: Any],
              let subtitle = alert["subtitle"] as? String, !subtitle.isEmpty
        else { return nil }
        return subtitle
    }

    private static func httpURL(_ raw: String?) -> URL? {
        guard let raw, let url = URL(string: raw), let scheme = url.scheme?.lowercased() else { return nil }
        return scheme == "http" || scheme == "https" ? url : nil
    }

    private static func unixDate(_ value: Any?) -> Date? {
        let seconds: Double?
        switch value {
        case let number as NSNumber: seconds = number.doubleValue
        case let text as String: seconds = Double(text)
        default: seconds = nil
        }
        return seconds.map { Date(timeIntervalSince1970: $0) }
    }
}
