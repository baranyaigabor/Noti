import Foundation
import Testing
@testable import NotiCore

@Suite("StoreChangeSignal")
struct StoreChangeSignalTests {
    @Test(.timeLimit(.minutes(1))) func postReachesAListenerOfTheSameGroupOnly() async {
        let group = "test.\(UUID().uuidString)"
        let changes = StoreChangeSignal.changes(appGroup: group)
        // The Darwin centre delivers on the main run loop of the process.
        StoreChangeSignal.post(appGroup: "\(group).other")
        StoreChangeSignal.post(appGroup: group)
        var received = 0
        for await _ in changes {
            received += 1
            break
        }
        #expect(received == 1)
    }
}
