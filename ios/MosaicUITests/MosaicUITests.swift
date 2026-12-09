import XCTest

final class MosaicUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// IOS0b smoke test: the shell launches and exposes the four tabs. IOS4 owns
    /// the real navigation tests.
    func testShellLaunchesWithFourTabs() {
        let app = XCUIApplication()
        app.launch()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10))
        XCTAssertTrue(tabBar.buttons["Not Started"].exists)
        XCTAssertTrue(tabBar.buttons["In Progress"].exists)
        XCTAssertTrue(tabBar.buttons["Finished"].exists)
        XCTAssertTrue(tabBar.buttons["Settings"].exists)
    }
}
