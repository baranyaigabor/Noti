import Foundation

/// One thing the tap handler may try, in order (docs/CONTRACT-RICH.md, section 3).
public enum TapStep: Equatable, Sendable {
    case openURL(URL)
    case openApp(bundleID: String)
    /// Opens the channel in Noti. Always the last step, so a tap always lands somewhere.
    case showChannel
}

/// The inputs of one tap. All of them come from the device or from the validated push payload.
public struct TapContext: Equatable, Sendable {
    /// `noti.url`, already limited to http(s) by `PushPayload`.
    public var messageURL: URL?
    /// `noti.open_path`, already limited to one leading slash by `PushPayload`.
    public var openPath: String?
    /// The target the user set for the channel.
    public var explicitTarget: ChannelTarget?
    /// Mac only: an installed app whose name equals the channel name. Used when `explicitTarget` is nil.
    public var automaticTarget: ChannelTarget?

    public init(
        messageURL: URL? = nil,
        openPath: String? = nil,
        explicitTarget: ChannelTarget? = nil,
        automaticTarget: ChannelTarget? = nil
    ) {
        self.messageURL = messageURL
        self.openPath = openPath
        self.explicitTarget = explicitTarget
        self.automaticTarget = automaticTarget
    }
}

/// Pure: turns a tap into an ordered list of steps. The caller runs them until one succeeds.
///
/// Order (contract section 3):
/// 1. the message's own link, when it points to something specific (path not empty or `/`, or a query)
/// 2. the channel's web address + `open_path`, when both exist
/// 3. the channel's target: an app, or a link. Without one, the automatic Mac match
/// 4. the message's link to a front page
/// 5. the channel in Noti. Also used when every step above fails.
public enum ChannelTargetResolver {
    public static func steps(for context: TapContext) -> [TapStep] {
        var steps: [TapStep] = []
        var seen = Set<URL>()

        func appendURL(_ url: URL) {
            guard seen.insert(url).inserted else { return }
            steps.append(.openURL(url))
        }

        // 1. A specific message link.
        if let messageURL = context.messageURL, isHTTP(messageURL), isSpecific(messageURL) {
            appendURL(messageURL)
        }

        // 2. Channel web address + open_path.
        if let base = context.explicitTarget?.webAddress,
           let path = context.openPath,
           let joined = join(base: base, openPath: path) {
            appendURL(joined)
        }

        // 3. The channel's target, or the automatic Mac match when none is set.
        switch context.explicitTarget ?? context.automaticTarget {
        case .app(let bundleID, _)?:
            steps.append(.openApp(bundleID: bundleID))
        case .link(let url)? where ChannelTarget.isAllowedLink(url):
            appendURL(url)
        default:
            break
        }

        // 4. The message link as a front page.
        if let messageURL = context.messageURL, isHTTP(messageURL) {
            appendURL(messageURL)
        }

        // 5. Noti itself.
        steps.append(.showChannel)
        return steps
    }

    /// A link is specific when its path is not empty or `/`, or it has a query.
    public static func isSpecific(_ url: URL) -> Bool {
        let path = url.path
        let hasPath = !path.isEmpty && path != "/"
        return hasPath || url.query?.isEmpty == false
    }

    /// Joins the channel's web address and an `open_path`. Nil when the result is not an http(s) address.
    public static func join(base: URL, openPath: String) -> URL? {
        guard openPath.hasPrefix("/"), !openPath.hasPrefix("//") else { return nil }
        var text = base.absoluteString
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text + openPath), isHTTP(url) else { return nil }
        return url
    }

    private static func isHTTP(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }
}
