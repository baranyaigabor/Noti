import XCTest

/// UI tests for the menu bar app. They launch with DEBUG preview data, so no network or permission prompt is involved.
/// The orchestrator runs them. None of them needs the real pointer, only keyboard input.
@MainActor
final class NotiMacUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// The app is a menu bar app. It starts and keeps running with no main window.
    func testAppLaunchesAsMenuBarApp() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-NotiPreviewData", "filled"]
        app.launch()
        XCTAssertNotEqual(app.state, .notRunning)
    }

    /// `-NotiOpenPanel` opens the panel at launch. The footer actions must be there.
    func testPanelShowsFooterActions() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-NotiPreviewData", "filled", "-NotiOpenPanel"]
        app.launch()
        XCTAssertTrue(app.buttons["mac.footer.quit"].waitForExistence(timeout: 10))
    }

    /// Esc closes the panel. Keyboard only.
    func testEscapeClosesPanel() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-NotiPreviewData", "filled", "-NotiOpenPanel"]
        app.launch()
        let quit = app.buttons["mac.footer.quit"]
        XCTAssertTrue(quit.waitForExistence(timeout: 10))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(quit.waitForNonExistence(timeout: 5))
    }

    /// Main flows by keyboard and accessibility, with preview data. Screenshots show the panel only.
    func testPanelFlowsWithPreviewData() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-NotiPreviewData", "filled", "-NotiOpenPanel"]
        app.launch()
        let row = app.descendants(matching: .any)["channel.row.Prod Server"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "panel or preview data missing")
        attach(row, app, "mac-01-list")

        row.click()
        XCTAssertTrue(app.buttons["detail.copyUrl"].waitForExistence(timeout: 5), "detail did not open")
        attach(row, app, "mac-02-detail")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Esc did not step back to the list")

        app.buttons["mac.footer.devices"].click()
        XCTAssertTrue(app.descendants(matching: .any)["devices.row.macos"].firstMatch.waitForExistence(timeout: 5))
        attach(row, app, "mac-03-devices")
        app.typeKey(.escape, modifierFlags: [])

        app.buttons["list.add"].click()
        let name = app.textFields["create.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        app.typeText("Mac typed")
        XCTAssertEqual(name.value as? String, "Mac typed", "the panel does not take keyboard input")
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.buttons["mac.footer.quit"].waitForNonExistence(timeout: 5), "Esc on the list did not close the panel")
    }

    private func attach(_ element: XCUIElement, _ app: XCUIApplication, _ name: String) {
        let panel = app.windows.firstMatch.exists ? app.windows.firstMatch : app.dialogs.firstMatch
        guard panel.exists else { return }
        let attachment = XCTAttachment(screenshot: panel.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
