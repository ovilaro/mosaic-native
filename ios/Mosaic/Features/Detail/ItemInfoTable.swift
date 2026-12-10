import MosaicCore
import SwiftUI

/// The detail metadata table (docs/ios-plan.md §9.6): two columns at a 1:2 ratio,
/// hairline separators, 8 pt padding and the insertion order from the display
/// snapshot — labels and values are never sorted or de-duplicated here.
struct ItemInfoTable: View {
    let rows: [LabeledValue]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                TwoColumnRow {
                    Text(row.label)
                        .font(.mosaicSecondary)
                        .foregroundStyle(.secondary)
                    Text(row.value)
                        .font(.mosaicSecondary)
                }
                .padding(8)

                if index < rows.count - 1 {
                    Divider()
                }
            }
        }
        .background(Color.darkWhite)
        .clipShape(.rect(cornerRadius: Color.mosaicCornerRadius))
        .accessibilityIdentifier("detail.itemInfo")
    }
}

/// A label/value row laid out as 1 : 2. A custom layout is the small, stable way
/// to keep that ratio at every Dynamic Type size; a fixed label width would clip
/// at accessibility sizes.
private struct TwoColumnRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard subviews.count == 2 else { return .zero }

        let width = proposal.width ?? 0
        let labelWidth = max(0, (width - spacing) / 3)
        let valueWidth = max(0, width - spacing - labelWidth)
        let label = subviews[0].sizeThatFits(
            ProposedViewSize(width: labelWidth, height: nil)
        )
        let value = subviews[1].sizeThatFits(
            ProposedViewSize(width: valueWidth, height: nil)
        )
        return CGSize(width: width, height: max(label.height, value.height))
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard subviews.count == 2 else { return }

        let labelWidth = max(0, (bounds.width - spacing) / 3)
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            proposal: ProposedViewSize(width: labelWidth, height: nil)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.minX + labelWidth + spacing, y: bounds.minY),
            proposal: ProposedViewSize(
                width: max(0, bounds.width - labelWidth - spacing),
                height: nil
            )
        )
    }
}

#Preview {
    ItemInfoTable(
        rows: [
            LabeledValue(label: "Publishers", value: "Chilton Books"),
            LabeledValue(label: "Original title", value: "Dune"),
            LabeledValue(label: "Pages", value: "412"),
        ]
    )
    .padding()
}
