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
            List {
                Section {
                    ForEach(ItemCategory.allCases, id: \.self) { category in
                        row(category)
                    }
                }
            }
            .listStyle(.insetGrouped)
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

    /// A native list row: the checkmark carries the state and the accent repeats
    /// it, so colour is not the only signal (docs/ios-plan.md §9.1).
    private func row(_ category: ItemCategory) -> some View {
        let enabled = settings.filterEnabled(category, in: .list)

        return Button {
            settings.toggleFilter(category, in: .list)
        } label: {
            HStack(spacing: 12) {
                Label(Strings.categoryName(category), systemImage: category.symbolName)
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(enabled ? Color.mosaicAccent : Color.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("filter.\(category.rawValue)")
        .accessibilityLabel(Strings.categoryName(category))
        .accessibilityValue(enabled ? Strings.selected : Strings.notSelected)
        .accessibilityAddTraits(enabled ? .isSelected : [])
    }
}

#Preview {
    CollectionFilterSheet()
        .environment(SettingsStore())
}
