import Foundation
import Testing
@testable import NotiCore

@Suite("PairCode")
struct PairCodeTests {
    @Test func normalizesCaseSpacesAndDashes() {
        #expect(PairCode.normalized("k7px-4m2q") == "K7PX4M2Q")
        #expect(PairCode.normalized(" k7px 4m2q ") == "K7PX4M2Q")
        #expect(PairCode.normalized("K7PX4M2Q") == "K7PX4M2Q")
    }

    @Test func mapsLookalikeSymbolsAsTheServerDoes() {
        // O -> 0, I and L -> 1
        #expect(PairCode.normalized("o0il-1111") == "00111111")
    }

    @Test func rejectsWrongLengthAndForeignSymbols() {
        #expect(PairCode.normalized("") == nil)
        #expect(PairCode.normalized("K7PX-4M2") == nil)
        #expect(PairCode.normalized("K7PX-4M2QQ") == nil)
        // U is not part of the Crockford alphabet
        #expect(PairCode.normalized("K7PX-4M2U") == nil)
        #expect(PairCode.normalized("K7PX-4M2!") == nil)
    }

    @Test func formatsAsTwoGroupsOfFour() {
        #expect(PairCode.formatted("K7PX4M2Q") == "K7PX-4M2Q")
    }

    @Test func everyAlphabetSymbolIsAccepted() {
        for symbol in "0123456789ABCDEFGHJKMNPQRSTVWXYZ" {
            #expect(PairCode.normalized(String(repeating: symbol, count: 8)) != nil, "\(symbol) rejected")
        }
    }
}

@Suite("Sync pushes")
struct SyncPushTests {
    @Test func detectsSilentSyncPush() {
        let userInfo: [AnyHashable: Any] = ["aps": ["content-available": 1], "noti_sync": 1]
        #expect(PushPayload.isSyncPush(userInfo))
    }

    @Test func alertPushIsNotSyncPush() {
        let userInfo: [AnyHashable: Any] = [
            "aps": ["alert": ["title": "Prod"], "mutable-content": 1],
            "noti": ["event_id": UUID().uuidString, "hook_token": "wh_abc", "channel_name": "Prod"],
        ]
        #expect(!PushPayload.isSyncPush(userInfo))
    }

    @Test func otherValuesOfNotiSyncAreNotSyncPushes() {
        #expect(!PushPayload.isSyncPush(["noti_sync": 0]))
        #expect(!PushPayload.isSyncPush(["noti_sync": "yes"]))
        #expect(!PushPayload.isSyncPush([:]))
    }
}

@Suite("LinkedDevice")
struct LinkedDeviceTests {
    @Test func platformNamesAreEnglish() {
        func device(_ platform: String) -> LinkedDevice {
            LinkedDevice(id: "dev", platform: platform, isCurrent: false, linkedAt: Date(timeIntervalSince1970: 0))
        }
        #expect(device("ios").displayName == "iPhone")
        #expect(device("macos").displayName == "Mac")
        #expect(device("watchos").displayName == "Apple Watch")
        #expect(device("toaster").displayName == "Device")
    }
}
