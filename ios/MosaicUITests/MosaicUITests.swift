import XCTest

@MainActor
final class MosaicUITests: XCTestCase {
    /// The three Not Started cards, in added-ascending order.
    private let notStartedIDs = ["uitest-game-1", "uitest-book-1", "uitest-game-2"]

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

    // MARK: Collection (IOS5)

    /// Seeded shelf: the default added-ascending order leads with the oldest card,
    /// and choosing another order re-scopes the observation.
    func testSeededShelfOrdersCardsByTheChosenSort() {
        let app = seededApp()
        app.launch()

        XCTAssertTrue(
            card("uitest-game-1", in: app).waitForExistence(timeout: 20),
            "The seeded shelf did not appear"
        )
        XCTAssertEqual(topLeftCard(in: app, ids: notStartedIDs), "uitest-game-1")

        app.buttons["collection.sort"].tap()
        let addedDescending = app.buttons["Sort by date added descending"]
        XCTAssertTrue(addedDescending.waitForExistence(timeout: 5))
        addedDescending.tap()

        XCTAssertTrue(
            waitForTopLeft("uitest-game-2", in: app),
            "Added-descending should lead with the newest card"
        )

        app.buttons["collection.sort"].tap()
        let modifiedDescending = app.buttons["Sort by date modified descending"]
        XCTAssertTrue(modifiedDescending.waitForExistence(timeout: 5))
        modifiedDescending.tap()

        XCTAssertTrue(
            waitForTopLeft("uitest-book-1", in: app),
            "Modified-descending should lead with the refreshed card"
        )
    }

    /// Filters are shared by the three shelves; turning both categories off is a
    /// filtered-empty state, not an empty collection, and "Clear Filters" restores.
    func testFilterSheetHidesCategoriesAndCanBeCleared() {
        let app = seededApp()
        app.launch()

        XCTAssertTrue(card("uitest-game-1", in: app).waitForExistence(timeout: 20))

        app.buttons["collection.filter"].tap()
        let books = app.buttons["filter.book"]
        XCTAssertTrue(books.waitForExistence(timeout: 5))
        books.tap()
        app.buttons["filter.done"].tap()

        XCTAssertTrue(waitUntilGone(card("uitest-book-1", in: app)))
        XCTAssertTrue(card("uitest-game-1", in: app).isHittable)

        app.buttons["collection.filter"].tap()
        let games = app.buttons["filter.game"]
        XCTAssertTrue(games.waitForExistence(timeout: 5))
        games.tap()
        app.buttons["filter.done"].tap()

        XCTAssertTrue(
            app.staticTexts["Nothing matches your filters"].waitForExistence(timeout: 5)
        )
        let clear = app.buttons["collection.clearFilters"]
        XCTAssertTrue(clear.exists)
        clear.tap()

        XCTAssertTrue(card("uitest-game-1", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(card("uitest-book-1", in: app).exists)
    }

    /// Each tab observes only its own status bucket (parity.md row 8).
    func testEachStatusTabObservesOnlyItsOwnBucket() {
        let app = seededApp()
        app.launch()

        XCTAssertTrue(card("uitest-game-1", in: app).waitForExistence(timeout: 20))

        app.tabBars.buttons["In Progress"].tap()
        let inProgress = card("uitest-book-2", in: app)
        XCTAssertTrue(inProgress.waitForExistence(timeout: 5))
        XCTAssertTrue(inProgress.isHittable)
        XCTAssertFalse(card("uitest-game-1", in: app).isHittable)

        app.tabBars.buttons["Finished"].tap()
        XCTAssertTrue(card("uitest-game-3", in: app).waitForExistence(timeout: 5))
    }

    /// An empty collection shows the real empty state, and `+` routes to search.
    func testAnEmptyShelfOffersSearchAndThePlusButtonRoutes() {
        let app = XCUIApplication()
        app.launchArguments = [AppArgument.uiTestDatabase]
        app.launch()

        XCTAssertTrue(
            app.staticTexts["Nothing here yet"].waitForExistence(timeout: 20)
        )
        XCTAssertTrue(app.buttons["collection.addFromEmpty"].exists)

        app.buttons["collection.add"].tap()
        XCTAssertTrue(app.navigationBars["Search"].waitForExistence(timeout: 5))
    }

    /// Cards carry one VoiceOver element with the name and category, and the name
    /// overlay still renders at the largest accessibility text size.
    func testSeededCardsStayLegibleAtAccessibilityXXXL() {
        let app = seededApp()
        app.launchArguments += [
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()

        let card = card("uitest-game-1", in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        XCTAssertTrue(card.label.contains("Hollow Knight"))
        XCTAssertTrue(card.label.contains("Game"))
        XCTAssertGreaterThan(card.frame.height, card.frame.width)
    }

    /// IOS6: a fake service supplies one game and one book; adding and removing
    /// a result updates the row and the target shelf (parity.md rows 19, 23).
    func testSearchAddsAndRemovesAFakeResult() {
        let app = XCUIApplication()
        app.launchArguments = [AppArgument.uiTestDatabase, AppArgument.uiTestSearch]
        app.launch()

        XCTAssertTrue(
            app.staticTexts["Nothing here yet"].waitForExistence(timeout: 20)
        )
        app.buttons["collection.addFromEmpty"].tap()

        typeSearchText("dune", in: app)

        let bookToggle = app.buttons["search.toggle./works/uitest-search-book"]
        XCTAssertTrue(bookToggle.waitForExistence(timeout: 15))
        XCTAssertEqual(bookToggle.label, "Add to collection")
        XCTAssertTrue(app.buttons["search.toggle.uitest-search-game"].exists)

        bookToggle.tap()
        XCTAssertTrue(waitForLabel(bookToggle, "Remove from collection"))

        // The added book now lives on the Not Started shelf. While the search
        // field is active the nav bar shows Close instead of Back, so leave
        // search mode first and then pop.
        let close = app.buttons["Close"]
        if close.waitForExistence(timeout: 3) { close.tap() }
        let backButton = app.buttons["BackButton"]
        if backButton.waitForExistence(timeout: 3) { backButton.tap() }
        XCTAssertTrue(
            app.descendants(matching: .any)["collection.item./works/uitest-search-book"]
                .waitForExistence(timeout: 10)
        )

        // Searching again offers the remove control, behind a confirmation.
        app.buttons["collection.add"].tap()
        typeSearchText("dune", in: app)
        XCTAssertTrue(bookToggle.waitForExistence(timeout: 15))
        XCTAssertEqual(bookToggle.label, "Remove from collection")

        bookToggle.tap()
        XCTAssertTrue(app.buttons["Remove"].waitForExistence(timeout: 5))
        app.buttons["Remove"].tap()
        XCTAssertTrue(waitForLabel(bookToggle, "Add to collection"))
    }

    /// IOS7: a seeded card opens the detail screen; the status picker moves it to
    /// another shelf, and deleting from detail pops back and removes the row.
    func testDetailChangesStatusAndDeletesTheItem() {
        let app = seededApp()
        app.launch()

        let open = openDetail("uitest-game-2", in: app)
        XCTAssertTrue(open.waitForExistence(timeout: 20), "The seeded shelf did not appear")
        open.tap()

        XCTAssertTrue(app.navigationBars["Celeste"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["detail.share"].exists)
        XCTAssertTrue(app.buttons["detail.delete"].exists)
        XCTAssertTrue(
            app.tabBars.firstMatch.exists,
            "The tab bar stays visible on a detail (QA round 3, option c)"
        )

        let status = app.segmentedControls["detail.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        status.buttons["Finished"].tap()

        // The status change pops the detail: the item has left this shelf, so
        // the bar must never highlight a status the shelf no longer holds.
        XCTAssertTrue(
            waitUntilGone(app.navigationBars["Celeste"]),
            "Changing status must pop the detail"
        )
        XCTAssertTrue(
            app.tabBars.firstMatch.waitForExistence(timeout: 5),
            "The shelf must be back with its tab bar"
        )
        XCTAssertTrue(
            waitUntilGone(card("uitest-game-2", in: app)),
            "A finished item stayed on the Not Started shelf"
        )

        app.tabBars.buttons["Finished"].tap()
        let finished = openDetail("uitest-game-2", in: app)
        XCTAssertTrue(finished.waitForExistence(timeout: 5))
        finished.tap()

        XCTAssertTrue(app.navigationBars["Celeste"].waitForExistence(timeout: 5))
        app.buttons["detail.delete"].tap()
        let alert = app.alerts["Delete this item?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "Delete must ask for confirmation")
        XCTAssertTrue(
            alert.buttons["Cancel"].exists,
            "A destructive confirmation must always offer Cancel"
        )
        let confirm = alert.buttons["Delete"]
        XCTAssertTrue(confirm.exists)
        confirm.tap()

        XCTAssertTrue(
            waitUntilGone(card("uitest-game-2", in: app)),
            "A deleted item stayed in the collection"
        )
    }

    // MARK: Settings (IOS8a)

    /// Settings carries the theme, the About screen with the required attribution
    /// and the Data actions; the acknowledgement texts come from the app bundle.
    func testSettingsShowsAboutAttributionAndDataActions() {
        let app = XCUIApplication()
        app.launchArguments = [AppArgument.uiTestDatabase]
        app.launch()

        let settingsTab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 20))
        settingsTab.tap()

        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settings.export"].exists)
        XCTAssertTrue(app.buttons["settings.import"].exists)

        app.buttons["settings.about"].tap()
        XCTAssertTrue(app.navigationBars["About Mosaic"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Made by Oriol Vilaró"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["about.source"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["about.igdb"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["about.openLibrary"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["about.privacy"].exists)

        app.buttons["about.privacy"].tap()
        XCTAssertTrue(app.navigationBars["Privacy Policy"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.descendants(matching: .any)["privacy.online"].exists,
            "The privacy screen must link to the hosted policy"
        )
        app.buttons["BackButton"].tap()
        XCTAssertTrue(app.navigationBars["About Mosaic"].waitForExistence(timeout: 5))

        app.buttons["about.acknowledgements"].tap()
        XCTAssertTrue(app.navigationBars["Acknowledgements"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["GRDB.swift"].exists)
        XCTAssertTrue(app.staticTexts["Inter"].exists)
    }

    // MARK: Helpers

    private enum AppArgument {
        static let uiTestDatabase = "-uiTestDatabase"
        static let uiTestSeed = "-uiTestSeed"
        static let uiTestSearch = "-uiTestSearch"
    }

    private func typeSearchText(_ text: String, in app: XCUIApplication) {
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(text)
        // Submit so the suggestions overlay and keyboard get out of the way;
        // otherwise the tap below lands on the recent-search suggestion.
        field.typeText("\n")
    }

    private func waitForLabel(
        _ element: XCUIElement,
        _ label: String,
        timeout: TimeInterval = 5
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if element.exists, element.label == label { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        } while Date() < deadline
        return element.exists && element.label == label
    }

    /// A throwaway store plus the deterministic seed (`UITestSupport.swift`). Both
    /// arguments exist only in debug builds.
    private func seededApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [AppArgument.uiTestDatabase, AppArgument.uiTestSeed]
        return app
    }

    private func card(_ apiID: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["collection.item.\(apiID)"]
    }

    /// The tappable link that opens a card's detail screen. The link and the card
    /// are one accessibility element, so both helpers share the identifier.
    private func openDetail(_ apiID: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons["collection.item.\(apiID)"]
    }

    /// The card nearest the top-left corner: the masonry places items in row order,
    /// so this is the first element of the current sort.
    private func topLeftCard(in app: XCUIApplication, ids: [String]) -> String? {
        let frames = ids.compactMap { id -> (String, CGRect)? in
            let element = card(id, in: app)
            guard element.exists, !element.frame.isEmpty else { return nil }
            return (id, element.frame)
        }

        return frames.min { lhs, rhs in
            if abs(lhs.1.minY - rhs.1.minY) > 8 {
                return lhs.1.minY < rhs.1.minY
            }
            return lhs.1.minX < rhs.1.minX
        }?.0
    }

    private func waitForTopLeft(
        _ id: String,
        in app: XCUIApplication,
        timeout: TimeInterval = 5
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if topLeftCard(in: app, ids: notStartedIDs) == id { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        } while Date() < deadline
        return false
    }

    private func waitUntilGone(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if !element.exists { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        } while Date() < deadline
        return false
    }
}
