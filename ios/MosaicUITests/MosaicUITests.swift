import XCTest

final class MosaicUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// IOS4 smoke test: the shell launches, exposes the four tabs and each tab
    /// owns its navigation stack.
    func testShellLaunchesWithFourWorkingTabs() {
        let app = XCUIApplication()
        app.launch()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 10))
        XCTAssertTrue(tabBar.buttons["Not Started"].exists)
        XCTAssertTrue(tabBar.buttons["In Progress"].exists)
        XCTAssertTrue(tabBar.buttons["Finished"].exists)
        XCTAssertTrue(tabBar.buttons["Settings"].exists)

        tabBar.buttons["In Progress"].tap()
        XCTAssertTrue(app.navigationBars["In Progress"].waitForExistence(timeout: 5))

        tabBar.buttons["Finished"].tap()
        XCTAssertTrue(app.navigationBars["Finished"].waitForExistence(timeout: 5))

        tabBar.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))

        tabBar.buttons["Not Started"].tap()
        XCTAssertTrue(app.navigationBars["Not Started"].waitForExistence(timeout: 5))
    }

    /// A store that cannot be opened must render the failure screen, not crash.
    func testUnopenableDatabaseShowsTheFailureScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["-mosaicDatabasePath", "/dev/null/mosaic.sqlite"]
        app.launch()

        XCTAssertTrue(
            app.staticTexts["Mosaic couldn't start"].waitForExistence(timeout: 10)
        )
        XCTAssertTrue(app.buttons["Try Again"].exists)
    }
}
