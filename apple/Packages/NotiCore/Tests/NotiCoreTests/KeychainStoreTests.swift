import Foundation
import Security
import Testing
import os
@testable import NotiCore

/// In-memory stand-in for the SecItem calls. Lock-guarded, so it is Sendable without @unchecked.
struct FakeKeychainBackend: KeychainBackend {
    struct State: Sendable {
        var items: [String: Data] = [:]
        var forcedCopyStatus: OSStatus?
        var forcedAddStatus: OSStatus?
        /// Simulates another process (app or extension) writing the same item between our read and add.
        var raceWinner: Data?
        var addCalls = 0
        var lastAccessGroup: String?
        var lastService: String?
    }

    let lock: OSAllocatedUnfairLock<State>

    init(_ state: State = State()) {
        lock = OSAllocatedUnfairLock(initialState: state)
    }

    func copyData(service: String, accessGroup: String?) -> (status: OSStatus, data: Data?) {
        lock.withLock { state in
            state.lastService = service
            state.lastAccessGroup = accessGroup
            if let status = state.forcedCopyStatus { return (status, nil) }
            guard let data = state.items[Self.key(service, accessGroup)] else { return (errSecItemNotFound, nil) }
            return (errSecSuccess, data)
        }
    }

    func add(data: Data, service: String, accessGroup: String?) -> OSStatus {
        lock.withLock { state in
            state.addCalls += 1
            if let status = state.forcedAddStatus { return status }
            let key = Self.key(service, accessGroup)
            if let winner = state.raceWinner {
                state.raceWinner = nil
                state.items[key] = winner
                return errSecDuplicateItem
            }
            if state.items[key] != nil { return errSecDuplicateItem }
            state.items[key] = data
            return errSecSuccess
        }
    }

    private static func key(_ service: String, _ accessGroup: String?) -> String {
        "\(service)|\(accessGroup ?? "-")"
    }
}

@Suite("KeychainStore")
struct KeychainStoreTests {
    private let service = "test.service"
    private let group = "test.group"

    /// Mirrors the fake backend's key format, so tests can seed an item directly.
    private func seededKey(group: String? = "test.group") -> String {
        "\(service)|\(group ?? "-")"
    }

    private func isLowercaseHex64(_ value: String) -> Bool {
        value.count == 64 && value.allSatisfy { ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f") }
    }

    @Test func createsSecretOnceAs64LowercaseHex() throws {
        let backend = FakeKeychainBackend()
        let store = KeychainStore(service: service, accessGroup: group, backend: backend)

        let first = try store.deviceSecret()
        let second = try store.deviceSecret()

        #expect(isLowercaseHex64(first))
        #expect(second == first)
        #expect(backend.lock.withLock { $0.addCalls } == 1)
    }

    @Test func separateStoresGenerateDifferentSecrets() throws {
        let first = try KeychainStore(service: service, accessGroup: group, backend: FakeKeychainBackend()).deviceSecret()
        let second = try KeychainStore(service: service, accessGroup: group, backend: FakeKeychainBackend()).deviceSecret()
        #expect(first != second)
    }

    @Test func existingSecretIsReturnedWithoutAddingAnother() throws {
        let existing = String(repeating: "ab", count: 32)
        var state = FakeKeychainBackend.State()
        state.items[seededKey()] = Data(existing.utf8)
        let backend = FakeKeychainBackend(state)

        let secret = try KeychainStore(service: service, accessGroup: group, backend: backend).deviceSecret()

        #expect(secret == existing)
        #expect(backend.lock.withLock { $0.addCalls } == 0)
    }

    @Test func readErrorOtherThanNotFoundThrowsAndNeverCreatesASecret() {
        var state = FakeKeychainBackend.State()
        state.forcedCopyStatus = errSecInteractionNotAllowed
        let backend = FakeKeychainBackend(state)
        let store = KeychainStore(service: service, accessGroup: group, backend: backend)

        #expect(throws: KeychainError.unexpectedStatus(errSecInteractionNotAllowed)) {
            try store.deviceSecret()
        }
        #expect(backend.lock.withLock { $0.addCalls } == 0)
        #expect(backend.lock.withLock { $0.items.isEmpty })
    }

    @Test func duplicateOnAddReturnsTheWinnersSecret() throws {
        let winner = String(repeating: "cd", count: 32)
        var state = FakeKeychainBackend.State()
        state.raceWinner = Data(winner.utf8)
        let backend = FakeKeychainBackend(state)

        let secret = try KeychainStore(service: service, accessGroup: group, backend: backend).deviceSecret()

        #expect(secret == winner)
        #expect(backend.lock.withLock { $0.addCalls } == 1)
    }

    @Test func malformedStoredSecretThrowsAndIsNotReplaced() {
        var state = FakeKeychainBackend.State()
        state.items[seededKey()] = Data("not-a-valid-secret".utf8)
        let backend = FakeKeychainBackend(state)

        #expect(throws: KeychainError.malformedSecret) {
            try KeychainStore(service: service, accessGroup: group, backend: backend).deviceSecret()
        }
        #expect(backend.lock.withLock { $0.addCalls } == 0)
        #expect(backend.lock.withLock { $0.items[seededKey()] } == Data("not-a-valid-secret".utf8))
    }

    @Test func addFailureThrows() {
        var state = FakeKeychainBackend.State()
        state.forcedAddStatus = errSecNotAvailable
        let store = KeychainStore(service: service, accessGroup: group, backend: FakeKeychainBackend(state))

        #expect(throws: KeychainError.unexpectedStatus(errSecNotAvailable)) {
            try store.deviceSecret()
        }
    }

    @Test func serviceAndAccessGroupAreForwardedToTheBackend() throws {
        let backend = FakeKeychainBackend()
        _ = try KeychainStore(service: service, accessGroup: group, backend: backend).deviceSecret()
        #expect(backend.lock.withLock { $0.lastService } == service)
        #expect(backend.lock.withLock { $0.lastAccessGroup } == group)
    }
}
