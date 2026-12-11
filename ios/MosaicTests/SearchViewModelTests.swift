import Foundation
import MosaicCore
import XCTest

@testable import Mosaic

/// The search state machine (docs/ios-plan.md §10, test 14; parity.md rows 3–5,
/// 19, 23). No URLSession and no simulator: the service stub drives delays, pages
/// and partial failures.
@MainActor
final class SearchViewModelTests: XCTestCase {
    // MARK: Empty, debounce, cancellation

    func testEmptyQueryClearsResultsWithoutAnotherCall() async throws {
        let fixture = try makeSettings()
        defer { fixture.cleanup() }

        let result = try TestItems.searchResult(category: .game, apiId: "1", name: "Celeste")
        let service = SearchStubService { query, _, _ in
            searchResponse(query: query, results: [result], game: .ok(count: 1))
        }
        let model = makeModel(
            settings: fixture.store,
            repository: SearchStubRepository(),
            service: service
        )

        model.query = "celeste"
        let ready = await waitUntil { !model.isSearching && model.results.count == 1 }
        XCTAssertTrue(ready)

        model.query = "   "

        XCTAssertTrue(model.results.isEmpty)
        XCTAssertEqual(model.states[.game], .idle)
        XCTAssertFalse(model.isSearching)
        let calls = await service.calls
        XCTAssertEqual(calls.count, 1)
    }

    func testTypingIsDebouncedToTheLastQuery() async throws {
        let fixture = try makeSettings()
        defer { fixture.cleanup() }

        let result = try TestItems.searchResult(category: .game, apiId: "1", name: "Hades")
        let service = SearchStubService { query, _, _ in
            searchResponse(query: query, results: [result], game: .ok(count: 1))
        }
        let model = makeModel(
            settings: fixture.store,
            repository: SearchStubRepository(),
            service: service,
            debounce: .milliseconds(120)
        )

        model.query = "a"
        model.query = "ab"
        model.query = "abc"

        let searched = await waitUntil { model.results.count == 1 }
        XCTAssertTrue(searched)
        let calls = await service.calls
        XCTAssertEqual(calls.map(\.query), ["abc"])
    }

    func testANewerQueryWinsWhenTheOlderOneIsSlow() async throws {
        let fixture = try makeSettings()
        defer { fixture.cleanup() }

        let old = try TestItems.searchResult(category: .game, apiId: "old", name: "Old")
        let new = try TestItems.searchResult(category: .game, apiId: "new", name: "New")
        let service = SearchStubService { query, _, _ in
            if query == "old" {
                try await Task.sleep(for: .milliseconds(300))
                return searchResponse(query: query, results: [old], game: .ok(count: 1))
            }
            return searchResponse(query: query, results: [new], game: .ok(count: 1))
        }
        let model = makeModel(
            settings: fixture.store,
            repository: SearchStubRepository(),
            service: service,
            debounce: .milliseconds(1)
        )

        model.query = "old"
        var started = await waitUntil { await service.calls.count == 1 }
        XCTAssertTrue(started)

        model.query = "new"
        started = await waitUntil { model.results == [new] }
        XCTAssertTrue(started)

        // Wait past the old response's delay: it must not replace the new one.
        try? await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(model.results, [new])
        let calls = await service.calls
        XCTAssertEqual(calls.map(\.query), ["old", "new"])
    }

    // MARK: Paging

    func testPagingDedupesAndUsesOneBulkAddedSetQueryPerPage() async throws {
        let fixture = try makeSettings()
        defer { fixture.cleanup() }

        let first = try TestItems.searchResult(category: .game, apiId: "a", name: "A")
        let second = try TestItems.searchResult(category: .game, apiId: "b", name: "B")
        let third = try TestItems.searchResult(category: .game, apiId: "c", name: "C")

        let service = SearchStubService { query, page, _ in
            if page == 0 {
                return searchResponse(
                    query: query,
                    results: [first, second],
                    game: .ok(count: 50)
                )
            }
            // The first page's last row appears again on page 2.
            return searchResponse(
                query: query,
                page: page,
                results: [second, third],
                game: .ok(count: 50)
            )
        }
        let repository = SearchStubRepository(
            refs: [ApiRef(category: .game, apiId: third.apiId)]
        )
        let model = makeModel(
            settings: fixture.store,
            repository: repository,
            service: service,
            debounce: .milliseconds(1)
        )

        model.query = "x"
        var loaded = await waitUntil { model.results.count == 2 && model.hasMore }
        XCTAssertTrue(loaded)
        var bulkQueries = await repository.addedApiIdsCalls
        XCTAssertEqual(bulkQueries, 1)
        XCTAssertFalse(model.isAdded(first))
        XCTAssertTrue(model.isAdded(third))

        model.loadMore()
        loaded = await waitUntil { model.results.count == 3 && !model.isLoadingMore }
        XCTAssertTrue(loaded)

        XCTAssertEqual(model.results.map(\.id), [first, second, third].map(\.id))
        bulkQueries = await repository.addedApiIdsCalls
        XCTAssertEqual(bulkQueries, 2)
        let calls = await service.calls
        XCTAssertEqual(calls.map(\.page), [0, 1])
    }

    // MARK: Failures and retry

    func testPartialFailureKeepsTheHealthySourceAndRetryRecovers() async throws {
        let fixture = try makeSettings()
        defer { fixture.cleanup() }

        let game = try TestItems.searchResult(category: .game, apiId: "g", name: "Game")
        let book = try TestItems.searchResult(category: .book, apiId: "/works/b", name: "Book")
        let counter = AttemptCounter()
        let service = SearchStubService { query, _, _ in
            let attempt = await counter.next()
            if attempt == 1 {
                return searchResponse(
                    query: query,
                    results: [book],
                    game: .failed(.httpStatus(500)),
                    book: .ok(count: 1)
                )
            }
            return searchResponse(
                query: query,
                results: [game, book],
                game: .ok(count: 1),
                book: .ok(count: 1)
            )
        }
        let model = makeModel(
            settings: fixture.store,
            repository: SearchStubRepository(),
            service: service,
            debounce: .milliseconds(1)
        )

        model.query = "x"
        var loaded = await waitUntil { model.results == [book] }
        XCTAssertTrue(loaded)
        XCTAssertEqual(model.failure(for: .game), .httpStatus(500))
        XCTAssertNil(model.failure(for: .book))
        XCTAssertFalse(model.showsEmptyResults)

        model.retry()
        loaded = await waitUntil { model.results.count == 2 }
        XCTAssertTrue(loaded)
        XCTAssertNil(model.failure(for: .game))
        XCTAssertEqual(model.failure(for: .book), nil)
    }

    func testAStoreFailureShowsTheAddedSetBannerAndRetryClearsIt() async throws {
        let fixture = try makeSettings()
        defer { fixture.cleanup() }

        let result = try TestItems.searchResult(category: .game, apiId: "1", name: "Celeste")
        let service = SearchStubService { query, _, _ in
            searchResponse(query: query, results: [result], game: .ok(count: 1))
        }
        let repository = SearchStubRepository(
            refs: [ApiRef(category: .game, apiId: result.apiId)]
        )
        await repository.setAddedApiIdsError(SearchStubError.store)
        let model = makeModel(
            settings: fixture.store,
            repository: repository,
            service: service,
            debounce: .milliseconds(1)
        )

        model.query = "x"
        var loaded = await waitUntil { model.results.count == 1 }
        XCTAssertTrue(loaded)
        XCTAssertTrue(model.addedSetFailed)
        XCTAssertFalse(model.isAdded(result))

        await repository.setAddedApiIdsError(nil)
        model.retryAddedSet()
        loaded = await waitUntil { !model.addedSetFailed && model.isAdded(result) }
        XCTAssertTrue(loaded)
    }

    // MARK: Scope

    func testScopeChangeQueriesOnlyTheSelectedSource() async throws {
        let fixture = try makeSettings()
        defer { fixture.cleanup() }

        let book = try TestItems.searchResult(category: .book, apiId: "/works/b", name: "Book")
        let service = SearchStubService { query, _, sources in
            if sources == .books {
                return searchResponse(
                    query: query,
                    results: [book],
                    game: .idle,
                    book: .ok(count: 1)
                )
            }
            return searchResponse(
                query: query,
                results: [book],
                game: .ok(count: 0),
                book: .ok(count: 1)
            )
        }
        let model = makeModel(
            settings: fixture.store,
            repository: SearchStubRepository(),
            service: service,
            debounce: .milliseconds(1)
        )

        model.query = "x"
        var loaded = await waitUntil { model.results.count == 1 }
        XCTAssertTrue(loaded)
        var calls = await service.calls
        XCTAssertEqual(calls.map(\.sources), [.all])

        model.scope = .books
        loaded = await waitUntil { await service.calls.count == 2 }
        XCTAssertTrue(loaded)
        calls = await service.calls
        XCTAssertEqual(calls.map(\.sources), [.all, .books])
        XCTAssertEqual(model.states[.game], .idle)
        XCTAssertEqual(model.states[.book], .ok(count: 1))
        XCTAssertFalse(fixture.store.filterEnabled(.game, in: .search))
        XCTAssertTrue(fixture.store.filterEnabled(.book, in: .search))
    }

    // MARK: Collection actions

    func testAddingAndRemovingUpdatesTheRowWithTheTargetStatus() async throws {
        let fixture = try makeSettings()
        defer { fixture.cleanup() }

        let result = try TestItems.searchResult(category: .game, apiId: "1", name: "Hades")
        let service = SearchStubService { query, _, _ in
            searchResponse(query: query, results: [result], game: .ok(count: 1))
        }
        let repository = SearchStubRepository()
        let model = makeModel(
            settings: fixture.store,
            repository: repository,
            service: service,
            debounce: .milliseconds(1)
        )

        await model.add(result)

        XCTAssertTrue(model.isAdded(result))
        XCTAssertEqual(model.addedRevision, 1)
        let added = await repository.added
        XCTAssertEqual(added.count, 1)
        XCTAssertEqual(added.first?.status, .notStarted)

        await model.remove(result)

        XCTAssertFalse(model.isAdded(result))
        XCTAssertEqual(model.removedRevision, 1)
        let deleted = await repository.deleted
        XCTAssertEqual(deleted, [result.id])
    }

    func testAFailedAddShowsAnActionErrorAndLeavesTheRowUnchanged() async throws {
        let fixture = try makeSettings()
        defer { fixture.cleanup() }

        let result = try TestItems.searchResult(category: .game, apiId: "1", name: "Hades")
        let service = SearchStubService { query, _, _ in
            searchResponse(query: query, results: [result], game: .ok(count: 1))
        }
        let repository = SearchStubRepository()
        await repository.setAddError(SearchStubError.store)
        let model = makeModel(
            settings: fixture.store,
            repository: repository,
            service: service,
            debounce: .milliseconds(1)
        )

        await model.add(result)

        XCTAssertEqual(model.actionFailure, .add)
        XCTAssertFalse(model.isAdded(result))
        XCTAssertEqual(model.addedRevision, 0)

        model.dismissActionFailure()
        XCTAssertNil(model.actionFailure)
    }

    // MARK: Recents

    /// A debounced prefix is not a completed search: only submit, add or remove
    /// may write to the recents (docs/ios-plan.md §7.3).
    func testDebouncedPrefixesAreNotRecorded() async throws {
        let fixture = try makeSettings()
        defer { fixture.cleanup() }

        let result = try TestItems.searchResult(category: .game, apiId: "1", name: "Dune")
        let service = SearchStubService { query, _, _ in
            searchResponse(query: query, results: [result], game: .ok(count: 1))
        }
        let model = makeModel(
            settings: fixture.store,
            repository: SearchStubRepository(),
            service: service,
            debounce: .milliseconds(120)
        )

        model.query = "d"
        model.query = "du"
        model.query = "dun"
        model.query = "dune"

        let loaded = await waitUntil { model.results.count == 1 }
        XCTAssertTrue(loaded)
        XCTAssertTrue(model.recentSearches.isEmpty)
        XCTAssertTrue(fixture.store.recentSearches.isEmpty)
    }

    func testSubmittingRecordsTheQueryAndRunsItImmediately() async throws {
        let fixture = try makeSettings()
        defer { fixture.cleanup() }

        let result = try TestItems.searchResult(category: .game, apiId: "1", name: "Dune")
        let service = SearchStubService { query, _, _ in
            searchResponse(query: query, results: [result], game: .ok(count: 1))
        }
        let model = makeModel(
            settings: fixture.store,
            repository: SearchStubRepository(),
            service: service,
            debounce: .milliseconds(120)
        )

        model.query = "dune"
        let loaded = await waitUntil { model.results.count == 1 }
        XCTAssertTrue(loaded)
        XCTAssertTrue(model.recentSearches.isEmpty)

        model.commitSearch()

        XCTAssertEqual(model.recentSearches, ["dune"])
        let settled = await waitUntil { !model.isSearching }
        XCTAssertTrue(settled)
        let calls = await service.calls
        XCTAssertEqual(calls.map(\.query), ["dune", "dune"])
    }

    func testAddingOrRemovingAResultRecordsTheQuery() async throws {
        let fixture = try makeSettings()
        defer { fixture.cleanup() }

        let result = try TestItems.searchResult(category: .game, apiId: "1", name: "Dune")
        let service = SearchStubService { query, _, _ in
            searchResponse(query: query, results: [result], game: .ok(count: 1))
        }
        let repository = SearchStubRepository()
        let model = makeModel(
            settings: fixture.store,
            repository: repository,
            service: service,
            debounce: .milliseconds(1)
        )

        model.query = "dune"
        let loaded = await waitUntil { model.results.count == 1 }
        XCTAssertTrue(loaded)
        XCTAssertTrue(model.recentSearches.isEmpty)

        await model.add(result)
        XCTAssertEqual(model.recentSearches, ["dune"])

        model.clearRecentSearches()
        XCTAssertTrue(model.recentSearches.isEmpty)

        await model.remove(result)
        XCTAssertEqual(model.recentSearches, ["dune"])
        XCTAssertTrue(fixture.store.recentSearches == ["dune"])
    }

    // MARK: Helpers

    private struct SettingsFixture {
        let store: SettingsStore
        let defaults: UserDefaults
        let suite: String

        func cleanup() {
            defaults.removePersistentDomain(forName: suite)
        }
    }

    private func makeSettings() throws -> SettingsFixture {
        let suite = "mosaic.tests.search.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        return SettingsFixture(
            store: SettingsStore(defaults: defaults),
            defaults: defaults,
            suite: suite
        )
    }

    private func makeModel(
        settings: SettingsStore,
        repository: SearchStubRepository,
        service: SearchStubService,
        debounce: Duration = .milliseconds(20)
    ) -> SearchViewModel {
        SearchViewModel(
            targetStatus: .notStarted,
            repository: repository,
            service: service,
            settings: settings,
            debounce: debounce
        )
    }

    private func waitUntil(
        timeout: TimeInterval = 3,
        _ condition: @escaping @MainActor () async -> Bool
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }
}

private actor AttemptCounter {
    private var value = 0

    func next() -> Int {
        value += 1
        return value
    }
}
