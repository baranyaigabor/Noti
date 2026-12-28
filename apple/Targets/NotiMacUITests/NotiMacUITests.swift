import XCTest

/// Placeholder UI test for the Mac app. The Mac slice replaces it with the menu bar tests.
@MainActor
final class NotiMacUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testAppLaunches() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertNotEqual(app.state, .notRunning)
    }
}
