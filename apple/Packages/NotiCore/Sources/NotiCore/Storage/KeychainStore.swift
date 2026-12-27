import Foundation
import Security

public enum KeychainError: Error, Equatable, Sendable {
    /// A SecItem call failed with a status other than "not found" or "duplicate".
    case unexpectedStatus(OSStatus)
    /// `SecRandomCopyBytes` failed.
    case randomGenerationFailed(OSStatus)
    /// The stored value is not 64 lowercase hex characters. It is not replaced, because a new secret
    /// would orphan the channels on the server.
    case malformedSecret
}

/// The two SecItem operations the store needs. Tests use a fake, so they never touch the real keychain.
protocol KeychainBackend: Sendable {
    func copyData(service: String, accessGroup: String?) -> (status: OSStatus, data: Data?)
    func add(data: Data, service: String, accessGroup: String?) -> OSStatus
}

struct SecItemKeychainBackend: KeychainBackend {
    private static let account = "device_secret"

    func copyData(service: String, accessGroup: String?) -> (status: OSStatus, data: Data?) {
        var query = baseQuery(service: service, accessGroup: accessGroup)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result as? Data)
    }

    func add(data: Data, service: String, accessGroup: String?) -> OSStatus {
        var attributes = baseQuery(service: service, accessGroup: accessGroup)
        attributes[kSecValueData as String] = data
        // Readable after the first unlock, so the notification extension can use it while the phone is locked.
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(attributes as CFDictionary, nil)
    }

    private func baseQuery(service: String, accessGroup: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: Self.account,
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        #if os(macOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        return query
    }
}

/// Holds the per-install `device_secret`, shared with the extension through a keychain access group.
public struct KeychainStore: Sendable {
    private static let secretByteCount = 32

    private let service: String
    private let accessGroup: String?
    private let backend: any KeychainBackend

    public init(service: String, accessGroup: String?) {
        self.init(service: service, accessGroup: accessGroup, backend: SecItemKeychainBackend())
    }

    init(service: String, accessGroup: String?, backend: any KeychainBackend) {
        self.service = service
        self.accessGroup = accessGroup
        self.backend = backend
    }

    /// Returns the secret, creating it on first use: 32 random bytes as 64 lowercase hex characters.
    ///
    /// Creation is race-safe. When another process adds the item first (`errSecDuplicateItem`), its value
    /// is read and returned. Any other read failure throws. The store never creates a new secret over
    /// an item it could not read.
    public func deviceSecret() throws -> String {
        if let existing = try readSecret() {
            return existing
        }

        let candidate = try Self.makeSecret()
        let status = backend.add(data: Data(candidate.utf8), service: service, accessGroup: accessGroup)
        switch status {
        case errSecSuccess:
            return candidate
        case errSecDuplicateItem:
            if let winner = try readSecret() {
                return winner
            }
            throw KeychainError.unexpectedStatus(errSecItemNotFound)
        default:
            throw KeychainError.unexpectedStatus(status)
        }
    }

    /// `nil` means not found. Every other failure throws.
    private func readSecret() throws -> String? {
        let result = backend.copyData(service: service, accessGroup: accessGroup)
        switch result.status {
        case errSecSuccess:
            guard let data = result.data,
                  let secret = String(data: data, encoding: .utf8),
                  Self.isValid(secret)
            else {
                throw KeychainError.malformedSecret
            }
            return secret
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError.unexpectedStatus(result.status)
        }
    }

    private static func makeSecret() throws -> String {
        var bytes = [UInt8](repeating: 0, count: secretByteCount)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else {
            throw KeychainError.randomGenerationFailed(status)
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func isValid(_ secret: String) -> Bool {
        secret.count == 64 && secret.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
    }
}
