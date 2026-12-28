import XCTest

/// Phone half of the phone-and-Watch proof (docs/CONTRACT-PHASE3.md). It runs only with `NOTI_WATCH_PROOF=1` and
/// a local dev backend (`NOTI_API_BASE_URL`). The proof script starts it before the Watch half
/// (`NotiWatchUITests/testWatchSideOfProof`) on the paired Watch simulator.
///
/// 1. Creates "Proof Alpha" and "Proof Beta" on the phone.
/// 2. Waits until the Watch appears in the device list. Nothing is tapped on the Watch: it links itself.
/// 3. Waits until the Watch has snoozed Alpha for an hour and deleted Beta. The phone checks by becoming active
///    again, the documented way to pick up a change while a silent push is not delivered (for example in a simulator).
/// 4. Unlinks the Watch from the device list. The Watch half checks that it empties and stays unlinked.
///
/// Elements are found by the accessibility identifiers in the contract, never by visible text.
@MainActor
final class WatchProofPhoneUITests: XCTestCase {
    private let app = XCUIApplication()

    private static let environment = ProcessInfo.processInfo.environment

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testPhoneSideOfWatchProof() throws {
        try XCTSkipUnless(Self.environment["NOTI_WATCH_PROOF"] == "1", "Proof run only (NOTI_WATCH_PROOF=1).")
        let backendURL = try XCTUnwrap(
            Self.environment["NOTI_API_BASE_URL"].flatMap { $0.isEmpty ? nil : $0 },
            "Set NOTI_API_BASE_URL in the test runner environment."
        )
        app.launchEnvironment["NOTI_API_BASE_URL"] = backendURL
        app.launch()
        acceptSystemPromptsIfShown()

        // 1. Two channels on the phone, before the Watch is in the group.
        createChannel("Proof Alpha")
        createChannel("Proof Beta")

        // 2. The Watch links itself, so the device list gets a watchos row. The phone stays idle meanwhile: in the
        // simulator, taps and sheet changes on the phone make WatchConnectivity drop the Watch's requests.
        RunLoop.current.run(until: Date().addingTimeInterval(60))
        XCTAssertTrue(waitForDevice("watchos", timeout: 300), "the Watch never appeared in the device group")

        // 3. The Watch snoozes Alpha and deletes Beta. Both must show here once the phone is active again.
        XCTAssertTrue(
            waitForPhone(timeout: 300) { self.alphaIsSnoozedAndBetaIsGone() },
            "the Watch's snooze and delete did not reach the phone"
        )

        // 4. Unlink the Watch from the phone.
        unlinkDevice("watchos")
        XCTAssertTrue(
            waitForPhone(timeout: 90) { !self.deviceListContains("watchos") },
            "the Watch is still in the device list after the unlink"
        )
    }

    // MARK: Scenario steps

    private func createChannel(_ name: String) {
        openCreateSheet()
        let nameField = element("create.name")
        XCTAssertTrue(nameField.waitForExistence(timeout: 10), "create sheet did not open")
        nameField.tap()
        nameField.typeText(name)
        tap("create.submit")
        XCTAssertTrue(element("create.url", timeout: 20).exists, "webhook URL was not shown after create")
        tap("create.done")
        XCTAssertTrue(element("channel.row.\(name)").waitForExistence(timeout: 15), "\(name) is not in the list")
    }

    /// True when Alpha is snoozed for one hour and Beta is gone. Reads the list after an activation refresh.
    private func alphaIsSnoozedAndBetaIsGone() -> Bool {
        goToList()
        if existing("channel.row.Proof Beta").exists { return false }
        guard existing("channel.row.Proof Alpha").waitForExistence(timeout: 5) else { return false }
        tap("channel.row.Proof Alpha")
        // A channel is snoozed when the OFF choice is not the selected one. The 1 h chip is not used here: its
        // selection depends on the remaining time, which drifts by minutes between the Watch's choice and this check.
        let off = element("detail.snooze.off", timeout: 10)
        let snoozed = off.exists && !off.isSelected
        goToList()
        return snoozed
    }

    /// Polls the device list, closing and reopening the sheet so it loads again.
    private func waitForDevice(_ platform: String, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if deviceListContains(platform) { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(20))
        }
        return deviceListContains(platform)
    }

    /// Opens the device list, looks for a platform row, and closes the list again.
    private func deviceListContains(_ platform: String) -> Bool {
        goToList()
        tap("list.devices")
        let found = element("devices.row.\(platform)", timeout: 4).exists
        if existing("devices.done").exists { tap("devices.done") }
        return found
    }

    private func unlinkDevice(_ platform: String) {
        goToList()
        tap("list.devices")
        tap("devices.unlink.\(platform)")
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "unlink confirmation did not appear")
        XCTAssertEqual(alert.buttons.count, 2, "expected cancel and unlink buttons")
        alert.buttons.element(boundBy: 1).tap()
    }

    // MARK: Background and foreground

    /// Polls a condition. Each round sends the app to the background and makes it active again, so it refreshes
    /// from the server, the same as a user returning to the app.
    private func waitForPhone(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            refreshByActivation()
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(5))
        }
        refreshByActivation()
        return condition()
    }

    private func refreshByActivation() {
        goToList()
        XCUIDevice.shared.press(.home)
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        app.activate()
        _ = element("list.globalSnooze", timeout: 15)
        // Becoming active starts a server refresh. Give it time to finish before the list is read.
        RunLoop.current.run(until: Date().addingTimeInterval(8))
    }

    /// Closes any sheet or detail screen that is open, so the channel list is on screen.
    private func goToList() {
        for _ in 0..<4 {
            var closed = false
            for identifier in ["devices.done", "create.done", "detail.back"] {
                let target = existing(identifier)
                if target.exists, target.isHittable {
                    target.tap()
                    closed = true
                }
            }
            if !closed { return }
        }
    }

    // MARK: Launch and system alerts

    /// Accepts the first-launch prompts that SpringBoard shows: notifications, and on a phone also local network access.
    private func acceptSystemPromptsIfShown() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            let alert = springboard.alerts.firstMatch
            guard alert.waitForExistence(timeout: 4) else { return }
            let known = ["Allow", "Engedélyezés", "OK"].map { alert.buttons[$0] }.first { $0.exists }
            (known ?? alert.buttons.allElementsBoundByIndex.last)?.tap()
            _ = waitUntil(timeout: 2) { !alert.exists }
        }
    }

    // MARK: Element helpers

    /// The first element with the identifier, whatever its type. It does not wait.
    private func existing(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// The element with the identifier, after waiting for it to exist.
    @discardableResult
    private func element(_ identifier: String, timeout: TimeInterval = 10) -> XCUIElement {
        let target = existing(identifier)
        _ = target.waitForExistence(timeout: timeout)
        return target
    }

    private func tap(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(identifier)
        XCTAssertTrue(target.exists, "missing element \(identifier)", file: file, line: line)
        var attempts = 0
        while !target.isHittable && attempts < 4 {
            app.swipeUp()
            attempts += 1
        }
        target.tap()
    }

    private func openCreateSheet() {
        if existing("empty.add").waitForExistence(timeout: 3) {
            existing("empty.add").tap()
        } else {
            tap("list.add")
        }
    }

    /// Polls a condition for up to `timeout` seconds. Returns true as soon as it holds.
    private func waitUntil(timeout: TimeInterval = 10, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return condition()
    }
}
