import Foundation

// The WatchConnectivity vocabulary of the iPhone and the Watch. This file is compiled into both apps.
// Only pair codes and a change marker cross this bridge. Device secrets and hook tokens never do
// (docs/CONTRACT-PHASE3.md).

enum WatchLinkMessages {
    /// Message key that names the request.
    static let requestKey = "request"
    /// The Watch asks the iPhone for a pair code.
    static let pairCodeRequest = "pairCode"
    /// Application context key. Its value changes when the iPhone's group or channel set changes.
    static let groupMarkerKey = "groupMarker"
    static let codeKey = "code"
    static let expiresAtKey = "expiresAt"
    static let failureKey = "failure"
}

/// Why the iPhone could not give a pair code. The raw values are the wire values.
enum WatchLinkFailure: String, Sendable, Equatable {
    case notConfigured
    case offline
    case unavailable
    /// Used by the Watch when WatchConnectivity did not deliver the request or no answer came in time.
    case unreachable
}

/// The iPhone's answer to a pair code request.
enum WatchLinkReply: Sendable, Equatable {
    /// `expiresAt` is Unix seconds.
    case code(String, expiresAt: Double)
    case failure(WatchLinkFailure)

    init(dictionary: [String: Any]) {
        if let code = dictionary[WatchLinkMessages.codeKey] as? String,
           let expiresAt = dictionary[WatchLinkMessages.expiresAtKey] as? Double {
            self = .code(code, expiresAt: expiresAt)
        } else {
            let raw = dictionary[WatchLinkMessages.failureKey] as? String
            self = .failure(raw.flatMap(WatchLinkFailure.init(rawValue:)) ?? .unavailable)
        }
    }

    var dictionary: [String: Any] {
        switch self {
        case let .code(code, expiresAt):
            return [WatchLinkMessages.codeKey: code, WatchLinkMessages.expiresAtKey: expiresAt]
        case let .failure(failure):
            return [WatchLinkMessages.failureKey: failure.rawValue]
        }
    }
}
