import MosaicCore
import UIKit
import XCTest

@testable import Mosaic

/// The collection shelf's state machine and the sort glyph mapping
/// (docs/ios-plan.md §10, test 14).
@MainActor
final class CollectionViewModelTests: XCTestCase {
    private let allCategories = Set(ItemCategory.allCases)

    func testTheModelStartsLoading() throws {
        let model = CollectionViewModel(
            status: .notStarted,
            repository: CollectionStubRepository { _, _, _ in
                AsyncThrowingStream { $0.finish() }
            }
        )

        XCTAssertEqual(model.state, .loading)
        XCTAssertEqual(model.content(isFiltering: false), .loading)
    }

    func testAnObservedBucketBecomesTheGrid() async throws {
        let item = try TestItems.game(apiId: "1", name: "Celeste")
        let model = CollectionViewModel(
            status: .notStarted,
            repository: CollectionStubRepository { _, _, _ in
                AsyncThrowingStream { continuation in
                    continuation.yield([item])
                    continuation.finish()
                }
            }
        )

        await model.observe(order: .addedAsc, categories: allCategories)

        XCTAssertEqual(model.state, .loaded([item]))
        XCTAssertEqual(model.content(isFiltering: false), .grid([item]))
        XCTAssertEqual(model.status, .notStarted)
    }

    func testAnEmptyBucketDiffersFromOneHiddenByFilters() async throws {
        let model = CollectionViewModel(
            status: .finished,
            repository: CollectionStubRepository { _, _, _ in
                AsyncThrowingStream { continuation in
                    continuation.yield([])
                    continuation.finish()
                }
            }
        )

        await model.observe(order: .modifiedDesc, categories: [.book])

        XCTAssertEqual(model.content(isFiltering: false), .empty)
        XCTAssertEqual(model.content(isFiltering: true), .filteredEmpty)
    }

    func testAStoreFailureBecomesARetryState() async throws {
        let item = try TestItems.game(apiId: "2", name: "Hades")
        let model = CollectionViewModel(
            status: .inProgress,
            repository: CollectionStubRepository { _, _, _ in
                AsyncThrowingStream { continuation in
                    continuation.yield([item])
                    continuation.finish(throwing: CollectionStubError.unimplemented)
                }
            }
        )

        await model.observe(order: .addedAsc, categories: allCategories)

        XCTAssertEqual(model.state, .failed)
        XCTAssertEqual(model.content(isFiltering: false), .failed)
    }

    func testANewerBucketReplacesTheOlderOne() async throws {
        let first = try TestItems.game(
            apiId: "1",
            name: "Hollow Knight",
            now: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let second = try TestItems.game(
            apiId: "2",
            name: "Celeste",
            now: Date(timeIntervalSince1970: 1_700_100_000)
        )
        let model = CollectionViewModel(
            status: .notStarted,
            repository: CollectionStubRepository { _, _, _ in
                AsyncThrowingStream { continuation in
                    continuation.yield([first])
                    continuation.yield([second, first])
                    continuation.finish()
                }
            }
        )

        await model.observe(order: .addedDesc, categories: allCategories)

        XCTAssertEqual(model.state, .loaded([second, first]))
        XCTAssertEqual(model.content(isFiltering: false), .grid([second, first]))
    }

    func testEverySortOrderHasABundledTemplateIcon() {
        for order in ItemOrder.allCases {
            let image = UIImage(named: order.iconName)
            XCTAssertNotNil(image, "Missing sort icon for \(order.rawValue)")
        }
    }
}
