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
    /// `409 device_not_registered`: the device has no record on the server yet. Register, then retry.
    case deviceNotRegistered
    /// `404 invalid_or_expired_code`. Wrong, expired and used codes look the same on purpose.
    case invalidCode
    /// `400 own_code`: the device tried to claim its own pair code.
    case ownCode
    /// `409 group_full`: the device group already has the maximum number of devices.
    case groupFull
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
        case .deviceNotRegistered: return L10n.string("error.deviceNotRegistered")
        case .invalidCode: return L10n.string("error.invalidCode")
        case .ownCode: return L10n.string("error.ownCode")
        case .groupFull: return L10n.string("error.groupFull")
        }
    }
}
