import Foundation

/// A one-time code that links another device of the same device group (docs/CONTRACT-PHASE3.md).
public struct PairCode: Sendable, Equatable {
    /// As the server formats it, for example `K7PX-4M2Q`.
    public let code: String
    public let expiresAt: Date

    public init(code: String, expiresAt: Date) {
        self.code = code
        self.expiresAt = expiresAt
    }

    /// Crockford base32: digits and letters without I, L, O and U.
    static let alphabet: Set<Character> = Set("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    static let length = 8

    /// Turns what a person typed into the 8 canonical symbols, or nil when the input cannot be a code.
    /// Case is ignored, spaces and dashes are skipped, `O` reads as `0`, and `I` or `L` read as `1`.
    public static func normalized(_ input: String) -> String? {
        var output = ""
        for character in input.uppercased() {
            switch character {
            case " ", "-":
                continue
            case "O":
                output.append("0")
            case "I", "L":
                output.append("1")
            default:
                guard alphabet.contains(character) else { return nil }
                output.append(character)
            }
        }
        return output.count == length ? output : nil
    }

    /// Shows 8 canonical symbols as `XXXX-XXXX`. Other input is returned unchanged.
    public static func formatted(_ canonical: String) -> String {
        guard canonical.count == length else { return canonical }
        let middle = canonical.index(canonical.startIndex, offsetBy: length / 2)
        return "\(canonical[..<middle])-\(canonical[middle...])"
    }
}

/// A device of the group, as `GET /v1/sync/devices` lists it. `id` is a random public id.
public struct LinkedDevice: Identifiable, Sendable, Hashable {
    public let id: String
    /// Wire value: `ios`, `macos` or `watchos`.
    public let platform: String
    public let isCurrent: Bool
    public let linkedAt: Date

    public init(id: String, platform: String, isCurrent: Bool, linkedAt: Date) {
        self.id = id
        self.platform = platform
        self.isCurrent = isCurrent
        self.linkedAt = linkedAt
    }

    /// Localised product name for the platform (English only).
    public var displayName: String {
        switch platform {
        case "ios": return L10n.string("platform.ios")
        case "macos": return L10n.string("platform.macos")
        case "watchos": return L10n.string("platform.watchos")
        default: return L10n.string("platform.other")
        }
    }
}
