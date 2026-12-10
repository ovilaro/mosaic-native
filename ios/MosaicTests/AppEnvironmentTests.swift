import XCTest

@testable import Mosaic

@MainActor
final class AppEnvironmentTests: XCTestCase {
    func testAnUnopenableDatabasePathThrowsInsteadOfCrashing() {
        let url = URL(fileURLWithPath: "/dev/null/mosaic.sqlite")
        XCTAssertThrowsError(try AppEnvironment(databaseURL: url))
    }

    func testDebugBuildAcceptsADatabasePathOverride() throws {
        let url = try AppEnvironment.databaseURL(arguments: [
            "Mosaic",
            "-mosaicDatabasePath",
            "/tmp/mosaic-collection.sqlite",
        ])
        XCTAssertEqual(url.path(percentEncoded: false), "/tmp/mosaic-collection.sqlite")
    }

    func testBootstrapCreatesTheStoreAndReadsSettingsDefaults() throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "mosaic-environment-\(UUID().uuidString)")
        let databaseURL = directory.appending(path: "mosaic.sqlite")
        defer { try? FileManager.default.removeItem(at: directory) }

        let suite = "mosaic.tests.environment.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let environment = try AppEnvironment(databaseURL: databaseURL, defaults: defaults)

        XCTAssertEqual(environment.settings.theme, .device)
        XCTAssertEqual(environment.settings.order, .addedAsc)
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: databaseURL.path(percentEncoded: false)
            )
        )
    }
}
