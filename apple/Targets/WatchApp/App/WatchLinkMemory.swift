import Foundation
import Security

/// Remembers in the keychain that this Watch has been in a device group.
///
/// The keychain item outlives an app reinstall, as the device secret does. So a Watch that another device
/// unlinked does not link itself again after a reinstall or a restart. Only a user request on the Watch does that.
enum WatchLinkMemory {
    private static let service = (Bundle.main.bundleIdentifier ?? "noti") + ".watch-link"
    private static let account = "has-linked"

    static var hasLinked: Bool {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess
    }

    static func setHasLinked(_ value: Bool) {
        SecItemDelete(baseQuery as CFDictionary)
        guard value else { return }
        var item = baseQuery
        item[kSecValueData as String] = Data("1".utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
