import XCTest

/// Placeholder UI test for the Watch app. The Watch slice replaces it with the Watch tests.
@MainActor
final class NotiWatchUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testAppLaunches() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertNotEqual(app.state, .notRunning)
    }
}
