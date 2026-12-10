import MosaicCore
import SwiftUI

/// The collection filter (docs/ios-plan.md §9.4). The `list` range is shared by all
/// three status tabs, which is the Flutter app's actual behaviour (§7.1), not the
/// per-tab filters its README claimed.
struct CollectionFilterSheet: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(ItemCategory.allCases, id: \.self) { category in
                        categoryCard(category)
                    }
                }
                .padding(16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color.mosaicScaffold)
            .navigationTitle(Strings.filterCategories)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(Strings.done) { dismiss() }
                        .accessibilityIdentifier("filter.done")
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    /// A solid, selectable card per category; the checkmark carries the state and
    /// the accent border repeats it, so colour is not the only signal.
    private func categoryCard(_ category: ItemCategory) -> some View {
        let enabled = settings.filterEnabled(category, in: .list)

        return Button {
            settings.toggleFilter(category, in: .list)
        } label: {
            cardLabel(category, enabled: enabled)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("filter.\(category.rawValue)")
        .accessibilityLabel(Strings.categoryName(category))
        .accessibilityValue(enabled ? Strings.selected : Strings.notSelected)
        .accessibilityAddTraits(enabled ? .isSelected : [])
    }

    private func cardLabel(_ category: ItemCategory, enabled: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: category.symbolName)
                .font(.title3)
                .foregroundStyle(Color.primary)
            Text(Strings.categoryName(category))
                .font(.mosaicH3)
                .foregroundStyle(Color.primary)
            Spacer(minLength: 0)
            stateIcon(enabled: enabled)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.veryLightGrey)
        .clipShape(.rect(cornerRadius: Color.mosaicCornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Color.mosaicCornerRadius)
                .strokeBorder(enabled ? Color.mosaicAccent : Color.clear, lineWidth: 2)
        }
        .contentShape(Rectangle())
    }

    private func stateIcon(enabled: Bool) -> some View {
        Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(enabled ? Color.mosaicAccent : Color.secondary)
    }
}

#Preview {
    CollectionFilterSheet()
        .environment(SettingsStore())
}
