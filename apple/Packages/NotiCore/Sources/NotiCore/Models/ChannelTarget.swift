import Foundation

/// Where a tap on a channel's notification goes when the message has no better link (docs/CONTRACT-RICH.md, section 3).
///
/// The user sets it on the device. A webhook never does, so a leaked hook URL cannot start an app.
/// Stored per device in `channels.open_target` as JSON, and kept by `sync(remote:)`.
public enum ChannelTarget: Codable, Hashable, Sendable {
    /// A Mac app, by bundle id. Only the Mac can open apps this way.
    case app(bundleID: String, name: String)
    /// A web address (`https`, `http`) or an app link such as `nodestats://`.
    case link(URL)

    public enum ValidationError: Error, Equatable, Sendable {
        case empty
        case malformed
        case schemeNotAllowed(String)
        case missingHost
        case invalidBundleID
    }

    /// Schemes that can run code, read local files or reopen Noti. They are refused for any target.
    public static let refusedSchemes: Set<String> = [
        "javascript", "data", "file", "vbscript", "about", "blob", "filesystem", "intent", "content", "view-source",
        "noti", "notiapp",
    ]

    /// Validates a link typed by the user. `https`, `http` (with a host) or an app link with a plain scheme.
    /// Spaces and control characters are refused.
    public static func validatedLink(_ text: String) throws -> URL {
        let trimmed = withScheme(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !trimmed.isEmpty else { throw ValidationError.empty }
        guard trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              trimmed.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7F }),
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              isWellFormedScheme(scheme)
        else { throw ValidationError.malformed }
        guard !refusedSchemes.contains(scheme) else { throw ValidationError.schemeNotAllowed(scheme) }
        if scheme == "http" || scheme == "https" {
            guard let host = url.host, !host.isEmpty else { throw ValidationError.missingHost }
        }
        return url
    }

    /// People type `seerr.example.com` or `192.168.1.5:5055`. A bare host gets `https`, an IPv4 address or `localhost`
    /// gets `http`, because home servers there rarely have a certificate. Anything else is left as it is.
    private static func withScheme(_ text: String) -> String {
        guard !text.contains("://"), let first = text.split(separator: "/", maxSplits: 1).first else { return text }
        let parts = first.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count <= 2, let host = parts.first, parts.count == 1 || UInt16(parts[1]) != nil else { return text }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        if host.lowercased() == "localhost" || (labels.count == 4 && labels.allSatisfy { UInt8($0) != nil }) {
            return "http://" + text
        }
        let isHost = labels.count >= 2 && labels.allSatisfy { label in
            !label.isEmpty && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
        }
        return isHost ? "https://" + text : text
    }

    /// Validates a Mac app bundle id (letters, digits, dots and hyphens).
    public static func validatedBundleID(_ text: String) throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-")
        guard !trimmed.isEmpty, trimmed.count <= 155, trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              !trimmed.hasPrefix("."), !trimmed.hasPrefix("-")
        else { throw ValidationError.invalidBundleID }
        return trimmed
    }

    /// True for a link the resolver may open as a target: the same rules as `validatedLink`, applied again on read.
    public static func isAllowedLink(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), isWellFormedScheme(scheme), !refusedSchemes.contains(scheme) else {
            return false
        }
        if scheme == "http" || scheme == "https" {
            return url.host?.isEmpty == false
        }
        return true
    }

    /// The `http` or `https` address of a link target, if this is one. It is the channel's web address for `open_path`.
    public var webAddress: URL? {
        guard case .link(let url) = self, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https"
        else { return nil }
        return url
    }

    /// The text shown in "TAP OPENS": the app name, or the link's host.
    public var displayName: String {
        switch self {
        case .app(_, let name): return name
        case .link(let url): return url.host ?? url.absoluteString
        }
    }

    private static func isWellFormedScheme(_ scheme: String) -> Bool {
        guard let first = scheme.unicodeScalars.first, first.isASCII, first.properties.isAlphabetic else { return false }
        return scheme.count <= 32 && scheme.unicodeScalars.allSatisfy { scalar in
            scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || "+-.".unicodeScalars.contains(scalar))
        }
    }
}
