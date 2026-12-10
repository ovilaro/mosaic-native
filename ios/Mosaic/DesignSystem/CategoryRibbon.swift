import MosaicCore
import SwiftUI

/// The category badge on a cover: accent background, 4 pt padding, bottom-left
/// radius 8 and a white SF Symbol (docs/ios-plan.md §9.2).
struct CategoryRibbon: View {
    let category: ItemCategory

    var body: some View {
        Image(systemName: symbol)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(4)
            .background(Color.mosaicAccent)
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 8))
            .accessibilityLabel(Strings.categoryName(category))
    }

    private var symbol: String {
        switch category {
        case .game: "gamecontroller.fill"
        case .book: "book.closed.fill"
        }
    }
}

#Preview {
    HStack(spacing: 24) {
        CategoryRibbon(category: .game)
        CategoryRibbon(category: .book)
    }
    .padding()
}
