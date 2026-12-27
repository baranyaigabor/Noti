import Foundation

/// Failures from `NotiAPIClient`, mapped from HTTP status and transport errors.
public enum NotiAPIError: Error, Equatable, Sendable {
    case unauthorized
    case notFound
    case gone
    case rateLimited(retryAfter: Int?)
    case http(Int)
    case offline
    case invalidResponse
}

extension NotiAPIError {
    /// Short, localised, user-facing text for the UI to show.
    public var localizedMessage: String {
        switch self {
        case .unauthorized: return L10n.string("error.unauthorized")
        case .notFound: return L10n.string("error.notFound")
        case .gone: return L10n.string("error.gone")
        case .rateLimited(let retryAfter):
            if let retryAfter {
                return L10n.format("error.rateLimited", retryAfter)
            }
            return L10n.string("error.rateLimitedNoRetry")
        case .http(let code): return L10n.format("error.http", code)
        case .offline: return L10n.string("error.offline")
        case .invalidResponse: return L10n.string("error.invalidResponse")
        }
    }
}
