import XCTest

/// UI tests for the Watch app. They run on a watchOS simulator and use a local dev backend.
///
/// Every test skips unless `NOTI_API_BASE_URL` is set in the test runner environment, so the production server
/// is never called from a test. The URL is passed to the app through the launch environment.
///
/// `testWatchSideOfProof` is the Watch half of the phone-and-Watch proof (docs/CONTRACT-PHASE3.md). It needs the
/// phone half `WatchProofPhoneUITests` to be running on the paired iPhone simulator, and it is gated by
/// `NOTI_WATCH_PROOF=1`. Elements are found by the accessibility identifiers in the contract, never by text.
@MainActor
final class NotiWatchUITests: XCTestCase {
    private let app = XCUIApplication()

    private static let environment = ProcessInfo.processInfo.environment

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// The Watch half of the proof. Nothing is tapped until the Watch has linked itself.
    ///
    /// 1. The Watch links itself. The channels created on the phone appear.
    /// 2. From the wrist: snooze "Proof Alpha" for one hour, delete "Proof Beta".
    /// 3. The phone unlinks the Watch. The Watch empties on its own, with no input.
    /// 4. After a restart the Watch is still unlinked: no channels, and it offers retry instead of linking again.
    func testWatchSideOfProof() throws {
        try XCTSkipUnless(Self.environment["NOTI_WATCH_PROOF"] == "1", "Proof run only (NOTI_WATCH_PROOF=1).")
        let backendURL = try requireBackendURL()
        app.launchEnvironment["NOTI_API_BASE_URL"] = backendURL
        // A fresh Watch: forget an earlier link, so it links itself the way a first-time Watch does.
        app.launchArguments = ["-NotiResetWatchLink", "YES"]
        app.launch()

        // 1. Linked without input: the phone's channels arrive on the Watch.
        XCTAssertTrue(
            element("channel.row.Proof Alpha", timeout: 300).exists,
            "the Watch did not link itself or did not receive the phone's channels"
        )
        XCTAssertTrue(element("channel.row.Proof Beta", timeout: 30).exists, "second phone channel missing on the Watch")

        // 2. Snooze Alpha for one hour from the wrist.
        tap("channel.row.Proof Alpha")
        tap("detail.snooze.h1")
        XCTAssertTrue(
            waitUntil(timeout: 20) { self.existing("detail.snooze.h1").isSelected },
            "1 h snooze was not applied on the Watch"
        )
        tap("detail.back")

        // Delete Beta from the wrist.
        tap("channel.row.Proof Beta")
        tap("detail.delete")
        confirmDeletion()
        XCTAssertTrue(
            waitUntil(timeout: 20) { !self.existing("channel.row.Proof Beta").exists },
            "Proof Beta was not deleted on the Watch"
        )

        // 3. The phone unlinks the Watch. The Watch empties without any input from the user.
        XCTAssertTrue(
            waitUntil(timeout: 300) { !self.existing("channel.row.Proof Alpha").exists },
            "the Watch did not empty after it was unlinked"
        )
        XCTAssertTrue(
            element("watch.pair.retry", timeout: 60).exists,
            "an unlinked Watch must offer retry, not keep linking itself"
        )

        // 4. Restart. It stays unlinked and does not link again by itself.
        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(element("watch.pair.retry", timeout: 60).exists, "after restart the unlinked Watch offers retry")
        XCTAssertFalse(
            waitUntil(timeout: 45) { self.existing("channel.row.Proof Alpha").exists },
            "an unlinked Watch linked itself again after a restart"
        )
        XCTAssertFalse(existing("channel.row.Proof Beta").exists, "a deleted channel came back after restart")
    }

    // MARK: Helpers

    private func requireBackendURL() throws -> String {
        let value = try XCTUnwrap(
            Self.environment["NOTI_API_BASE_URL"].flatMap { $0.isEmpty ? nil : $0 },
            "Set NOTI_API_BASE_URL in the test runner environment."
        )
        return value
    }

    /// Confirms the delete. watchOS draws the SwiftUI alert as a plain container, not as an alert element, so the
    /// confirmation button is found by its label. The detail screen's own button reads DELETE CHANNEL, so DELETE is unique.
    private func confirmDeletion() {
        let delete = app.buttons.matching(NSPredicate(format: "label == %@", "DELETE")).firstMatch
        XCTAssertTrue(waitUntil(timeout: 10) { delete.exists }, "delete button missing from the confirmation")
        delete.tap()
    }

    /// The first element with the identifier, whatever its type. It does not wait.
    private func existing(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// The element with the identifier, after waiting for it to exist.
    @discardableResult
    private func element(_ identifier: String, timeout: TimeInterval = 10) -> XCUIElement {
        let target = existing(identifier)
        _ = waitUntil(timeout: timeout) { target.exists }
        return target
    }

    /// Taps the top edge of the screen. Nothing is there to open on any screen the test uses. It keeps the watch
    /// awake and the app in front. WatchConnectivity reports the iPhone as reachable only while the Watch app is in front.
    private func keepAwake() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).tap()
    }

    private func tap(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(identifier)
        XCTAssertTrue(target.exists, "missing element \(identifier)", file: file, line: line)
        target.tap()
    }

    /// Polls a condition for up to `timeout` seconds. Returns true as soon as it holds.
    private func waitUntil(timeout: TimeInterval = 10, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var lastWake = Date.distantPast
        while Date() < deadline {
            if condition() { return true }
            if Date().timeIntervalSince(lastWake) > 3 {
                keepAwake()
                lastWake = Date()
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        return condition()
    }
}
