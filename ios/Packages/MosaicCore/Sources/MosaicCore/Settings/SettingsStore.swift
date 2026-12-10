import Foundation
import Observation

/// The two filter sets the Flutter app keeps separately (docs/ios-plan.md §7.1):
/// the collection grid and the search screen each remember one boolean per
/// category, shared across all three status tabs.
public enum FilterRange: String, CaseIterable, Sendable {
    case list
    case search
}

/// Device-local preferences: theme, sort order, category filters and recent
/// searches. Never synced, never exported (docs/data-contract.md §2).
///
/// Backed by `UserDefaults` so a relaunch keeps every choice; `@Observable` so a
/// SwiftUI view updates when one changes. Inject `defaults` in tests.
@MainActor
@Observable
public final class SettingsStore {
    public static let maximumRecentSearches = 8

    @ObservationIgnored private let defaults: UserDefaults

    public var theme: ThemePreference {
        didSet { defaults.set(theme.rawValue, forKey: Keys.theme) }
    }

    public var order: ItemOrder {
        didSet { defaults.set(order.rawValue, forKey: Keys.order) }
    }

    public private(set) var recentSearches: [String]

    /// One boolean per category per filter range. Stored rather than four
    /// properties so a future category is a loop, not a code change.
    private var filters: [FilterKey: Bool]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        theme = defaults.string(forKey: Keys.theme)
            .flatMap(ThemePreference.init(rawValue:)) ?? .device
        order = defaults.string(forKey: Keys.order)
            .flatMap(ItemOrder.init(rawValue:)) ?? .addedAsc

        var filters: [FilterKey: Bool] = [:]
        for category in ItemCategory.allCases {
            for range in FilterRange.allCases {
                // `bool(forKey:)` returns false when absent, which is the wrong
                // default; object(forKey:) distinguishes "off" from "unset".
                let stored = defaults.object(forKey: Keys.filter(category, range)) as? Bool
                filters[FilterKey(category: category, range: range)] = stored ?? true
            }
        }
        self.filters = filters

        recentSearches = defaults.stringArray(forKey: Keys.recentSearches) ?? []
    }

    // MARK: Filters

    public func filterEnabled(_ category: ItemCategory, in range: FilterRange) -> Bool {
        filters[FilterKey(category: category, range: range)] ?? true
    }

    public func setFilter(
        _ enabled: Bool,
        for category: ItemCategory,
        in range: FilterRange
    ) {
        filters[FilterKey(category: category, range: range)] = enabled
        defaults.set(enabled, forKey: Keys.filter(category, range))
    }

    public func toggleFilter(_ category: ItemCategory, in range: FilterRange) {
        setFilter(!filterEnabled(category, in: range), for: category, in: range)
    }

    /// The categories a bucket or a search should include, in enum order.
    public func enabledCategories(in range: FilterRange) -> Set<ItemCategory> {
        Set(ItemCategory.allCases.filter { filterEnabled($0, in: range) })
    }

    // MARK: Recent searches

    /// Most recent first, trimmed, no duplicates, capped at eight (§7.3).
    public func recordSearch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        var updated = recentSearches.filter { $0 != trimmed }
        updated.insert(trimmed, at: 0)
        recentSearches = Array(updated.prefix(Self.maximumRecentSearches))
        defaults.set(recentSearches, forKey: Keys.recentSearches)
    }

    public func clearRecentSearches() {
        recentSearches = []
        defaults.removeObject(forKey: Keys.recentSearches)
    }
}

// MARK: - Keys

private struct FilterKey: Hashable {
    var category: ItemCategory
    var range: FilterRange
}

private enum Keys {
    static let theme = "mosaic.settings.theme"
    static let order = "mosaic.settings.itemOrder"
    static let recentSearches = "mosaic.settings.recentSearches"

    static func filter(_ category: ItemCategory, _ range: FilterRange) -> String {
        "mosaic.settings.filter.\(range.rawValue).\(category.rawValue)"
    }
}
