import MosaicCore
import SwiftUI

/// One search hit (docs/ios-plan.md §9.5): a 60×60 thumb, two title lines, the
/// category and short description, and the add/remove control.
struct SearchResultRow: View {
    let result: SearchResult
    let isAdded: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            thumbnail
                .frame(width: 60, height: 60)
                .clipShape(.rect(cornerRadius: 8))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(result.display.name)
                    .font(.mosaicBody)
                    .lineLimit(2)
                HStack(spacing: 4) {
                    Image(systemName: result.category.symbolName)
                        .font(.caption)
                        .accessibilityHidden(true)
                    Text(result.display.shortDesc)
                        .font(.mosaicSecondary)
                        .lineLimit(1)
                }
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Button(action: toggle) {
                Image(systemName: isAdded ? "trash.circle.fill" : "plus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(isAdded ? Color.red : Color.mosaicAccent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isAdded ? Strings.removeFromCollection : Strings.addToCollection)
            .accessibilityIdentifier("search.toggle.\(result.apiId)")
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var thumbnail: some View {
        AsyncImage(url: result.display.thumbURL) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFill()
            default:
                Image("ThumbPlaceholder")
                    .resizable()
                    .scaledToFill()
            }
        }
    }
}
