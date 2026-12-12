import MosaicCore
import SwiftUI
import XCTest

@testable import Mosaic

/// The UIKit shell (docs/ios-plan.md §9.3): four tabs, one navigation stack per
/// status, and a detail pushed with `hidesBottomBarWhenPushed` so the bar follows
/// the interactive transition.
@MainActor
final class RootShellTests: XCTestCase {
    func testTheShellHasThreeNavigationTabsAndSettings() throws {
        let environment = try makeEnvironment()
        let shell = ShellTabBarController(app: environment, colorScheme: .light)

        XCTAssertEqual(shell.viewControllers?.count, 4)
        let navigations = try XCTUnwrap(shell.viewControllers?.prefix(3))
        for controller in navigations {
            XCTAssertTrue(controller is UINavigationController)
        }
        XCTAssertEqual(shell.collections.count, 3)
        XCTAssertEqual(shell.viewControllers?.last?.tabBarItem.title, Strings.settings)
        XCTAssertEqual(shell.tabBarMinimizeBehavior, .onScrollDown)
    }

    func testTheThemeOverrideIsAppliedToTheContainer() throws {
        let environment = try makeEnvironment()
        let shell = ShellTabBarController(app: environment, colorScheme: nil)
        XCTAssertEqual(shell.overrideUserInterfaceStyle, .unspecified)

        shell.applyTheme(.dark)
        XCTAssertEqual(shell.overrideUserInterfaceStyle, .dark)

        shell.applyTheme(.light)
        XCTAssertEqual(shell.overrideUserInterfaceStyle, .light)

        shell.applyTheme(nil)
        XCTAssertEqual(shell.overrideUserInterfaceStyle, .unspecified)
    }

    func testATabStartsWithItsShelfAndPushesAHostedDetail() throws {
        let environment = try makeEnvironment()
        let coordinator = CollectionCoordinator(status: .notStarted, app: environment)

        XCTAssertEqual(coordinator.navigation.viewControllers.count, 1)
        XCTAssertTrue(
            coordinator.navigation.topViewController is UIHostingController<AnyView>
        )

        coordinator.open(try DetailTestItems.game())

        XCTAssertEqual(coordinator.navigation.viewControllers.count, 2)
        XCTAssertTrue(
            coordinator.navigation.topViewController is UIHostingController<AnyView>
        )
        XCTAssertEqual(
            coordinator.navigation.topViewController?.hidesBottomBarWhenPushed,
            true,
            "The navigation controller must own the tab bar transition"
        )
    }

    func testSearchIsPushedWithoutHidingTheTabBar() throws {
        let environment = try makeEnvironment()
        let coordinator = CollectionCoordinator(status: .inProgress, app: environment)

        coordinator.openSearch()

        XCTAssertEqual(coordinator.navigation.viewControllers.count, 2)
        XCTAssertTrue(
            coordinator.navigation.topViewController is UIHostingController<AnyView>
        )
        XCTAssertEqual(
            coordinator.navigation.topViewController?.hidesBottomBarWhenPushed,
            false
        )
    }

    // MARK: Helpers

    private func makeEnvironment() throws -> AppEnvironment {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "mosaic-shell-\(UUID().uuidString)")
        let suite = "mosaic.tests.shell.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        return try AppEnvironment(
            databaseURL: directory.appending(path: "mosaic.sqlite"),
            defaults: defaults
        )
    }
}
