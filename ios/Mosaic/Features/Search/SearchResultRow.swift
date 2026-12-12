import MosaicCore
import SwiftUI

/// One search hit (docs/ios-plan.md §9.5): a 60×60 thumb, two title lines, the
/// category and short description, and the add/remove control.
struct SearchResultRow: View {
    let result: SearchResult
    let isAdded: Bool
    let onAdd: () -> Void
    let onRemove: () -> Void

    @State private var confirmingRemoval = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            CoverImage(url: result.display.thumbURL, style: .thumbnail)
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

            Button {
                if isAdded {
                    confirmingRemoval = true
                } else {
                    onAdd()
                }
            } label: {
                Image(systemName: isAdded ? "trash.circle.fill" : "plus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(isAdded ? Color.red : Color.mosaicAccent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isAdded ? Strings.removeFromCollection : Strings.addToCollection)
            .accessibilityIdentifier("search.toggle.\(result.apiId)")
            // On the control that started it: the dialog attached to the list
            // anchored the popover to another row (QA round 2 #4).
            .alert(Strings.removeTitle, isPresented: $confirmingRemoval) {
                Button(Strings.remove, role: .destructive) {
                    confirmingRemoval = false
                    onRemove()
                }
                Button(Strings.cancel, role: .cancel) {
                    confirmingRemoval = false
                }
            } message: {
                Text(Strings.removeMessage(result.display.name))
            }
        }
        .padding(.vertical, 4)
    }
}
