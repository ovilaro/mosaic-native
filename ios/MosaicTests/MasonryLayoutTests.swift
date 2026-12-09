import XCTest

@testable import Mosaic

/// Snapshot-free checks for the grid's column rule and its height maths. The
/// SwiftUI `Layout` calls the same `MasonryMetrics`, so this is the geometry
/// `sizeThatFits` sees.
final class MasonryLayoutTests: XCTestCase {
    func testColumnCountFollowsThe300PointRule() {
        XCTAssertEqual(MasonryMetrics.columnCount(for: 320), 2)
        XCTAssertEqual(MasonryMetrics.columnCount(for: 390), 2)
        XCTAssertEqual(MasonryMetrics.columnCount(for: 700), 3)
        XCTAssertEqual(MasonryMetrics.columnCount(for: 1_024), 4)
    }

    func testColumnWidthRemovesSpacing() {
        XCTAssertEqual(
            MasonryMetrics.columnWidth(containerWidth: 310, columns: 2, spacing: 10),
            150,
            accuracy: 0.001
        )
    }

    func testShortestColumnReceivesTheNextItem() {
        let result = MasonryMetrics.layout(
            itemHeights: [100, 200, 50],
            containerWidth: 310,
            columns: 2,
            spacing: 10,
            itemSpacing: 10
        )

        XCTAssertEqual(result.frames.count, 3)
        XCTAssertEqual(result.frames[0].origin.x, 0)
        XCTAssertEqual(result.frames[1].origin.x, 160)
        // The third item goes under the shortest (first) column.
        XCTAssertEqual(result.frames[2].origin.x, 0)
        XCTAssertEqual(result.frames[2].origin.y, 110)
        // Height is the taller column, without a trailing gap.
        XCTAssertEqual(result.height, 200)
    }

    func testEmptyInputHasNoHeight() {
        let result = MasonryMetrics.layout(
            itemHeights: [],
            containerWidth: 310,
            columns: 2,
            spacing: 10,
            itemSpacing: 10
        )

        XCTAssertTrue(result.frames.isEmpty)
        XCTAssertEqual(result.height, 0)
    }
}
