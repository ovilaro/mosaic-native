import Foundation
import Testing

@testable import MosaicCore

@Suite("Settings")
@MainActor
struct SettingsTests {
    private enum TestError: Error {
        case missingSuite
    }

    private func makeDefaults() throws -> (UserDefaults, String) {
        let suite = "mosaic.tests.settings.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            throw TestError.missingSuite
        }
        defaults.removePersistentDomain(forName: suite)
        return (defaults, suite)
    }

    @Test("empty defaults are system theme, added ascending and all filters on")
    func defaults() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults)
        #expect(store.theme == .device)
        #expect(store.order == .addedAsc)
        for category in ItemCategory.allCases {
            for range in FilterRange.allCases {
                #expect(store.filterEnabled(category, in: range))
            }
        }
        #expect(store.enabledCategories(in: .list) == Set(ItemCategory.allCases))
        #expect(store.recentSearches.isEmpty)
    }

    @Test("theme, order and filters round-trip through UserDefaults")
    func roundTrip() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults)
        store.theme = .black
        store.order = .modifiedDesc
        store.setFilter(false, for: .game, in: .list)
        store.recordSearch("Dune")

        let reloaded = SettingsStore(defaults: defaults)
        #expect(reloaded.theme == .black)
        #expect(reloaded.order == .modifiedDesc)
        #expect(reloaded.filterEnabled(.game, in: .list) == false)
        #expect(reloaded.filterEnabled(.book, in: .list))
        #expect(reloaded.filterEnabled(.game, in: .search))
        #expect(reloaded.enabledCategories(in: .list) == [.book])
        #expect(reloaded.recentSearches == ["Dune"])
    }

    @Test("toggling a filter flips exactly one range/category pair")
    func toggleFilter() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults)
        store.toggleFilter(.book, in: .search)
        #expect(store.filterEnabled(.book, in: .search) == false)
        #expect(store.filterEnabled(.book, in: .list))
        #expect(store.filterEnabled(.game, in: .search))
    }

    @Test("recent searches trim, dedupe, cap at eight and clear")
    func recentSearches() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults)
        for index in 1...10 {
            store.recordSearch("query \(index)")
        }
        #expect(store.recentSearches == (3...10).reversed().map { "query \($0)" })

        store.recordSearch("  query 5  ")
        #expect(store.recentSearches.first == "query 5")
        #expect(store.recentSearches.count == 8)

        store.recordSearch("   ")
        #expect(store.recentSearches.count == 8)

        let reloaded = SettingsStore(defaults: defaults)
        #expect(reloaded.recentSearches.first == "query 5")
        #expect(reloaded.recentSearches.count == 8)

        store.clearRecentSearches()
        #expect(store.recentSearches.isEmpty)
        #expect(SettingsStore(defaults: defaults).recentSearches.isEmpty)
    }
}
