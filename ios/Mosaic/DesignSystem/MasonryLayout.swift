import SwiftUI

/// Pure column geometry for the collection grid. Kept apart from the SwiftUI
/// `Layout` wrapper so it can be unit-tested without a view hierarchy.
enum MasonryMetrics {
    struct Result: Equatable {
        var frames: [CGRect]
        var height: CGFloat
    }

    /// Two columns on an iPhone, three in landscape: Flutter's 300 pt rule
    /// (docs/ios-plan.md §9.4).
    static func columnCount(for width: CGFloat, minimumColumnWidth: CGFloat = 300) -> Int {
        max(2, Int(ceil(width / minimumColumnWidth)))
    }

    static func columnWidth(containerWidth: CGFloat, columns: Int, spacing: CGFloat) -> CGFloat {
        guard columns > 0 else { return containerWidth }
        let available = containerWidth - spacing * CGFloat(columns - 1)
        return max(0, available / CGFloat(columns))
    }

    /// Shortest column first; equal heights go to the leftmost column.
    static func layout(
        itemHeights: [CGFloat],
        containerWidth: CGFloat,
        columns: Int,
        spacing: CGFloat,
        itemSpacing: CGFloat
    ) -> Result {
        guard !itemHeights.isEmpty, columns > 0 else {
            return Result(frames: [], height: 0)
        }

        let width = columnWidth(containerWidth: containerWidth, columns: columns, spacing: spacing)
        var columnHeights = Array(repeating: CGFloat.zero, count: columns)
        var frames: [CGRect] = []
        frames.reserveCapacity(itemHeights.count)

        for height in itemHeights {
            var column = 0
            for index in columnHeights.indices where columnHeights[index] < columnHeights[column] {
                column = index
            }

            frames.append(
                CGRect(
                    x: CGFloat(column) * (width + spacing),
                    y: columnHeights[column],
                    width: width,
                    height: height
                )
            )
            columnHeights[column] += height + itemSpacing
        }

        let height = columnHeights.map { max(0, $0 - itemSpacing) }.max() ?? 0
        return Result(frames: frames, height: height)
    }
}

/// A staggered grid. The card keeps its own aspect ratio; this only chooses the
/// column and the y position.
struct MasonryLayout: Layout {
    var columns: Int
    var spacing: CGFloat = 8
    var itemSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        guard width > 0, !subviews.isEmpty else {
            return CGSize(width: width, height: 0)
        }

        let itemWidth = MasonryMetrics.columnWidth(
            containerWidth: width,
            columns: columns,
            spacing: spacing
        )
        let heights = subviews.map {
            $0.sizeThatFits(ProposedViewSize(width: itemWidth, height: nil)).height
        }
        let result = MasonryMetrics.layout(
            itemHeights: heights,
            containerWidth: width,
            columns: columns,
            spacing: spacing,
            itemSpacing: itemSpacing
        )
        return CGSize(width: width, height: result.height)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard bounds.width > 0, !subviews.isEmpty else { return }

        let itemWidth = MasonryMetrics.columnWidth(
            containerWidth: bounds.width,
            columns: columns,
            spacing: spacing
        )
        let heights = subviews.map {
            $0.sizeThatFits(ProposedViewSize(width: itemWidth, height: nil)).height
        }
        let result = MasonryMetrics.layout(
            itemHeights: heights,
            containerWidth: bounds.width,
            columns: columns,
            spacing: spacing,
            itemSpacing: itemSpacing
        )

        for (subview, frame) in zip(subviews, result.frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(width: frame.width, height: frame.height)
            )
        }
    }
}
