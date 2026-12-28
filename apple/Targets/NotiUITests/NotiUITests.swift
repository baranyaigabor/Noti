import XCTest

/// UI tests for the iPhone app. They run on a simulator or a physical iPhone.
///
/// - `testChannelLifecycle` needs a live dev backend. Its URL comes from the test runner environment
///   `NOTI_API_BASE_URL` (forwarded to the app). Without it the test is skipped.
/// - `testScreenshotsWithPreviewData` uses `-NotiPreviewData filled` (DEBUG build). It needs no backend
///   and no permission prompt, and it keeps screenshots of the main screens as attachments.
///
/// Elements are found by the accessibility identifiers in docs/CONTRACT.md only, never by visible text,
/// so the tests do not depend on the UI language. System alerts are handled through SpringBoard in
/// English and Hungarian.
/// Shared by a test body and its teardown block: the channel name to remove if the test did not delete it.
@MainActor
private final class ChannelCleanup {
    var pending: String?
}

@MainActor
final class NotiUITests: XCTestCase {
    private let app = XCUIApplication()

    private static let backendURL: String? = {
        let environment = ProcessInfo.processInfo.environment
        guard let value = environment["NOTI_API_BASE_URL"], !value.isEmpty else { return nil }
        return value
    }()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: Tests

    /// Create, copy, send test, open detail, channel snooze on and off, global snooze on and off,
    /// summary filter toggle, delete with confirmation.
    func testChannelLifecycle() throws {
        try XCTSkipIf(Self.backendURL == nil, "Set NOTI_API_BASE_URL in the test runner environment.")
        launchLive()
        acceptSystemPromptsIfShown()

        let name = "UIT \(UUID().uuidString.prefix(8))"
        // Runs even if the test fails half way, so no channel is left on the dev backend.
        // The test clears `pending` once it has deleted the channel itself.
        let application = app
        let cleanup = ChannelCleanup()
        cleanup.pending = name
        addTeardownBlock {
            MainActor.assumeIsolated {
                if let pending = cleanup.pending {
                    Self.cleanUpChannel(in: application, name: pending)
                }
            }
        }

        // Create a channel from the sheet, then copy the link and send a test notification.
        openCreateSheet()
        let nameField = element("create.name")
        XCTAssertTrue(nameField.waitForExistence(timeout: 10), "create sheet did not open")
        nameField.tap()
        nameField.typeText(name)
        tap("create.submit")
        XCTAssertTrue(element("create.url", timeout: 20).exists, "webhook URL was not shown after create")
        tap("create.copy")
        tap("create.test")
        tap("create.done")
        XCTAssertTrue(element("channel.row.\(name)").waitForExistence(timeout: 10), "new channel is not in the list")

        // Detail: copy the URL and the curl command.
        tap("channel.row.\(name)")
        XCTAssertTrue(element("detail.copyUrl").waitForExistence(timeout: 10), "detail did not open")
        tap("detail.copyUrl")
        tap("detail.copyCurl")

        // Channel snooze on, then off.
        tap("detail.snooze.h1")
        XCTAssertTrue(waitUntil { self.existing("detail.snooze.h1").isSelected }, "1 h snooze not selected")
        tap("detail.snooze.off")
        XCTAssertTrue(waitUntil { self.existing("detail.snooze.off").isSelected }, "snooze was not cleared")
        XCTAssertFalse(existing("detail.snooze.h1").isSelected)

        tap("detail.back")

        // Global snooze on, then off. The picker closes after each choice, so reopen it to check.
        tap("list.globalSnooze")
        tap("globalSnooze.h1")
        tap("list.globalSnooze")
        XCTAssertTrue(
            waitUntil { !self.existing("globalSnooze.off").isSelected },
            "global snooze is not active"
        )
        tap("globalSnooze.off")
        tap("list.globalSnooze")
        XCTAssertTrue(
            waitUntil { self.existing("globalSnooze.off").isSelected },
            "global snooze was not cleared"
        )
        tap("globalSnooze.off")

        // Summary filter: a channel without red events is hidden under the red filter, and shown again after toggling back.
        tap("summary.red")
        XCTAssertTrue(waitUntil { self.existing("summary.red").isSelected }, "red filter not selected")
        XCTAssertTrue(
            waitUntil { !self.existing("channel.row.\(name)").exists },
            "red filter still shows a channel without red events"
        )
        tap("summary.red")
        XCTAssertTrue(waitUntil { !self.existing("summary.red").isSelected }, "filter did not return to all")
        XCTAssertTrue(element("channel.row.\(name)").waitForExistence(timeout: 10), "channel missing after clearing filter")

        // Delete with confirmation.
        tap("channel.row.\(name)")
        tap("detail.delete")
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "delete confirmation did not appear")
        XCTAssertEqual(alert.buttons.count, 2, "expected cancel and delete buttons")
        alert.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(
            waitUntil { !self.existing("channel.row.\(name)").exists },
            "channel was not deleted"
        )
        cleanup.pending = nil
    }

    /// Main screens with sample data (no backend, no permission prompt). Screenshots are kept.
    func testScreenshotsWithPreviewData() throws {
        app.launchArguments = ["-NotiPreviewData", "filled"]
        app.launch()

        XCTAssertTrue(element("summary.red", timeout: 20).exists, "preview data did not load")
        attachScreenshot("01-channel-list")

        tap("summary.red")
        XCTAssertTrue(waitUntil { self.existing("summary.red").isSelected })
        attachScreenshot("02-summary-filter-red")
        tap("summary.red")

        tap("channel.row.Prod Szerver")
        XCTAssertTrue(element("detail.copyUrl").waitForExistence(timeout: 10), "detail did not open")
        attachScreenshot("03-channel-detail")
        tap("detail.back")

        tap("list.globalSnooze")
        XCTAssertTrue(element("globalSnooze.off").waitForExistence(timeout: 10), "global snooze picker did not open")
        attachScreenshot("04-global-snooze")
        tap("globalSnooze.off")

        openCreateSheet()
        let nameField = element("create.name")
        XCTAssertTrue(nameField.waitForExistence(timeout: 10))
        nameField.tap()
        nameField.typeText("Preview Test")
        attachScreenshot("05-create-sheet")
        tap("create.submit")
        XCTAssertTrue(element("create.done").waitForExistence(timeout: 10), "preview create did not finish")
        attachScreenshot("06-create-result")
        tap("create.done")
    }

    /// Dragging a row left reveals its actions and must not count as a tap. A tap then closes it, the next one opens the channel.
    func testRowSwipeDoesNotNavigate() throws {
        app.launchArguments = ["-NotiPreviewData", "filled"]
        app.launch()
        let row = element("channel.row.GitHub", timeout: 20)
        XCTAssertTrue(row.exists, "preview data did not load")
        let closedX = row.frame.minX

        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -170, dy: 0)))
        XCTAssertTrue(waitUntil(timeout: 3) { row.frame.minX < closedX - 100 }, "row did not stay open after the swipe")
        XCTAssertFalse(existing("detail.copyUrl").exists, "swipe opened the channel")
        attachScreenshot("07-row-swiped")

        tap("channel.row.Backup")
        XCTAssertTrue(waitUntil(timeout: 3) { abs(row.frame.minX - closedX) < 1 }, "row did not close on an outside tap")
        XCTAssertFalse(existing("detail.copyUrl").exists, "the closing tap opened a channel")

        // A diagonal drag that turns into a scroll must not leave the row shifted.
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -40, dy: -160)))
        XCTAssertTrue(waitUntil(timeout: 3) { abs(row.frame.minX - closedX) < 1 }, "row stayed shifted after a diagonal drag")

        tap("channel.row.GitHub")
        XCTAssertTrue(element("detail.copyUrl").waitForExistence(timeout: 5), "tap no longer opens the channel")
    }

    // MARK: Launch and system alerts

    private func launchLive() {
        if let backendURL = Self.backendURL {
            app.launchEnvironment["NOTI_API_BASE_URL"] = backendURL
        }
        app.launch()
    }

    /// Accepts the first-launch prompts that SpringBoard shows: notifications, and on a phone also local network access.
    /// Works with English and Hungarian button titles. Otherwise it taps the last button, which is the affirmative one.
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
        Self.existing(identifier, in: app)
    }

    private static func existing(_ identifier: String, in application: XCUIApplication) -> XCUIElement {
        application.descendants(matching: .any).matching(identifier: identifier).firstMatch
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

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Best-effort removal of a channel left behind by a failed test. It closes an open sheet, opens the row and deletes it.
    /// When the test already deleted the channel, the row is missing and this returns at once.
    private static func cleanUpChannel(in application: XCUIApplication, name: String) {
        let createDone = existing("create.done", in: application)
        if createDone.exists { createDone.tap() }
        let back = existing("detail.back", in: application)
        if back.exists { back.tap() }

        let row = existing("channel.row.\(name)", in: application)
        guard row.waitForExistence(timeout: 3) else { return }
        row.tap()
        let delete = existing("detail.delete", in: application)
        guard delete.waitForExistence(timeout: 5) else { return }
        delete.tap()
        let alert = application.alerts.firstMatch
        if alert.waitForExistence(timeout: 5), alert.buttons.count == 2 {
            alert.buttons.element(boundBy: 1).tap()
        }
    }
}
