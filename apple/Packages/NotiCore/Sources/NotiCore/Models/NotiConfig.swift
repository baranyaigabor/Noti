import Foundation

/// Build-time configuration, read from Info.plist keys filled by `apple/Config.xcconfig`.
public struct NotiConfig: Sendable {
    public let apiBaseURL: URL
    public let appGroup: String
    public let apnsEnvironment: String
    public let bundleID: String

    public init(apiBaseURL: URL, appGroup: String, apnsEnvironment: String, bundleID: String) {
        self.apiBaseURL = apiBaseURL
        self.appGroup = appGroup
        self.apnsEnvironment = apnsEnvironment
        self.bundleID = bundleID
    }

    public init(bundle: Bundle) throws {
        try self.init(info: bundle.infoDictionary ?? [:], bundleID: bundle.bundleIdentifier)
    }

    /// An empty value counts as missing, because an unset xcconfig variable arrives as an empty string.
    init(info: [String: Any], bundleID: String?) throws {
        func requiredString(_ key: String) throws -> String {
            guard let value = info[key] as? String, !value.isEmpty else {
                throw NotiConfigError.missing(key)
            }
            return value
        }

        let baseURLString = try requiredString("NotiAPIBaseURL")
        guard let baseURL = URL(string: baseURLString),
              let scheme = baseURL.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              baseURL.host != nil
        else {
            throw NotiConfigError.invalid("NotiAPIBaseURL")
        }

        let appGroup = try requiredString("NotiAppGroup")
        let environment = try requiredString("NotiAPNsEnvironment")
        guard environment == "sandbox" || environment == "production" else {
            throw NotiConfigError.invalid("NotiAPNsEnvironment")
        }

        guard let bundleID, !bundleID.isEmpty else {
            throw NotiConfigError.missing("CFBundleIdentifier")
        }

        self.init(apiBaseURL: baseURL, appGroup: appGroup, apnsEnvironment: environment, bundleID: bundleID)
    }
}

public enum NotiConfigError: Error, Equatable, Sendable {
    case missing(String)
    case invalid(String)
}
