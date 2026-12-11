import Foundation
import MosaicCore
import Observation
import os

private let searchLogger = Logger(
    subsystem: "app.mosaic-native.ios",
    category: "search"
)

/// The three search scopes (docs/ios-plan.md §9.5). They are the search-range
/// filters of the Flutter app expressed as one segmented choice; the booleans are
/// still persisted in `SettingsStore` so a relaunch keeps the scope.
enum SearchScope: String, CaseIterable, Sendable {
    case all
    case games
    case books

    var sources: SearchSources {
        switch self {
        case .all: .all
        case .games: .games
        case .books: .books
        }
    }

    init(categories: Set<ItemCategory>) {
        let games = categories.contains(.game)
        let books = categories.contains(.book)
        switch (games, books) {
        case (true, true), (false, false): self = .all
        case (true, false): self = .games
        case (false, true): self = .books
        }
    }
}

/// Which collection action failed, so the view can name it instead of showing a
/// generic error (parity.md row 11).
enum SearchActionFailure: Equatable, Sendable {
    case add
    case remove
}

/// The search screen's state machine (docs/ios-plan.md §7.3, §9.5).
///
/// Debounce, cancellation, paging and the added-set all live here so they can be
/// tested without a simulator. The service owns the network fan-out and the
/// "newest query wins" backstop; this model cancels the previous task as well
/// (parity.md row 3) and treats only the current generation's response as data.
@MainActor
@Observable
final class SearchViewModel {
    typealias Sleep = @Sendable (Duration) async throws -> Void

    static let pageSize = 50
    static let defaultDebounce: Duration = .milliseconds(400)

    let targetStatus: ItemStatus

    /// Bound to `.searchable`; every keystroke restarts the debounce.
    var query: String = "" {
        didSet {
            guard query != oldValue else { return }
            queryChanged()
        }
    }

    /// Bound to `.searchScopes`; changing it re-queries only the new sources.
    var scope: SearchScope {
        didSet {
            guard scope != oldValue else { return }
            scopeChanged()
        }
    }

    private let repository: any ItemRepository
    private let service: any SearchProviding
    private let settings: SettingsStore
    private let sleep: Sleep
    private let debounce: Duration

    private(set) var results: [SearchResult] = []
    private(set) var states: [ItemCategory: SearchSourceState] = [
        .game: .idle,
        .book: .idle,
    ]
    /// Every live `(category, apiId)`, refreshed once per page — never per row
    /// (parity.md row 5).
    private(set) var added: Set<ApiRef> = []
    private(set) var isSearching = false
    private(set) var isLoadingMore = false
    private(set) var hasMore = false
    private(set) var addedSetFailed = false
    private(set) var actionFailure: SearchActionFailure?

    /// Haptic triggers; a single revision per successful action.
    private(set) var addedRevision = 0
    private(set) var removedRevision = 0

    private var page = 0
    private var generation = 0
    private var searchTask: Task<Void, Never>?
    private var pagingTask: Task<Void, Never>?

    init(
        targetStatus: ItemStatus,
        repository: any ItemRepository,
        service: any SearchProviding,
        settings: SettingsStore,
        debounce: Duration = SearchViewModel.defaultDebounce,
        sleep: @escaping Sleep = { try await Task.sleep(for: $0) }
    ) {
        self.targetStatus = targetStatus
        self.repository = repository
        self.service = service
        self.settings = settings
        self.debounce = debounce
        self.sleep = sleep
        self.scope = SearchScope(categories: settings.enabledCategories(in: .search))
    }

    // MARK: Derived

    var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var recentSearches: [String] {
        settings.recentSearches
    }

    func isAdded(_ result: SearchResult) -> Bool {
        added.contains(ApiRef(category: result.category, apiId: result.apiId))
    }

    func failure(for category: ItemCategory) -> APIError? {
        guard case .failed(let error) = states[category] else { return nil }
        return error
    }

    /// True when a search ran but neither source produced anything and no source
    /// failed (a failure already has its own banner).
    var showsEmptyResults: Bool {
        !trimmedQuery.isEmpty
            && results.isEmpty
            && !isSearching
            && !isLoadingMore
            && ItemCategory.allCases.allSatisfy { failure(for: $0) == nil }
    }

    // MARK: Query and scope

    private func queryChanged() {
        guard !trimmedQuery.isEmpty else {
            invalidate()
            results = []
            states = idleStates()
            page = 0
            hasMore = false
            isSearching = false
            isLoadingMore = false
            addedSetFailed = false
            return
        }
        beginSearch(reset: true, debounce: true)
    }

    private func scopeChanged() {
        persistScope()
        guard !trimmedQuery.isEmpty else {
            invalidate()
            states = idleStates()
            results = []
            return
        }
        beginSearch(reset: true, debounce: false)
    }

    private func persistScope() {
        settings.setFilter(scope != .books, for: .game, in: .search)
        settings.setFilter(scope != .games, for: .book, in: .search)
    }

    // MARK: Search

    func retry() {
        guard !trimmedQuery.isEmpty else { return }
        beginSearch(reset: true, debounce: false)
    }

    func clearRecentSearches() {
        settings.clearRecentSearches()
    }

    /// Submitting is a completed search, so the term joins the recents and runs
    /// now instead of waiting for the debounce (docs/ios-plan.md §7.3, §9.5).
    func commitSearch() {
        guard !trimmedQuery.isEmpty else { return }
        recordCurrentSearch()
        beginSearch(reset: true, debounce: false)
    }

    /// Only an explicit commit records a term: submit, add or remove. A prefix
    /// typed on the way there never joins the recents.
    private func recordCurrentSearch() {
        let term = trimmedQuery
        guard !term.isEmpty else { return }
        settings.recordSearch(term)
    }

    func dismissActionFailure() {
        actionFailure = nil
    }

    private func beginSearch(reset: Bool, debounce: Bool) {
        invalidate()
        let current = generation
        let term = trimmedQuery
        guard !term.isEmpty else { return }

        if reset {
            results = []
            page = 0
            hasMore = true
            addedSetFailed = false
        }
        isSearching = true
        isLoadingMore = false
        states = loadingStates()

        searchTask = Task { [weak self] in
            guard let self else { return }
            do {
                if debounce { try await self.sleep(self.debounce) }
                try Task.checkCancellation()
                await self.performSearch(
                    term: term,
                    page: 0,
                    append: false,
                    generation: current
                )
            } catch {
                // Cancellation is the normal path while the user keeps typing:
                // the next keystroke already owns the UI.
            }
        }
    }

    /// Fetches the next page and appends it, deduplicated by `SearchResult.id`
    /// (docs/ios-plan.md §7.3, parity.md row 4).
    func loadMore() {
        guard hasMore, !isSearching, !isLoadingMore else { return }
        let term = trimmedQuery
        guard !term.isEmpty else { return }

        pagingTask?.cancel()
        isLoadingMore = true
        let current = generation
        let nextPage = page + 1

        pagingTask = Task { [weak self] in
            guard let self else { return }
            await self.performSearch(
                term: term,
                page: nextPage,
                append: true,
                generation: current
            )
        }
    }

    private func performSearch(
        term: String,
        page targetPage: Int,
        append: Bool,
        generation: Int
    ) async {
        let response: SearchResponse
        do {
            response = try await service.search(
                query: term,
                page: targetPage,
                sources: scope.sources
            )
        } catch is CancellationError {
            return
        } catch {
            guard isCurrent(generation) else { return }
            let apiError = (error as? APIError) ?? .transport(error.localizedDescription)
            let failure = error as NSError
            let domain = failure.domain
            let code = failure.code
            searchLogger.error(
                "Search failed: \(domain, privacy: .public) \(code, privacy: .public)"
            )
            states = failedStates(apiError)
            if !append { results = [] }
            hasMore = false
            isSearching = false
            isLoadingMore = false
            return
        }

        guard isCurrent(generation), !Task.isCancelled else { return }

        // One bulk added-set query per page (parity.md row 5). A store failure
        // leaves the previous set in place and shows a small banner with Retry.
        do {
            let refs = try await repository.addedApiIds()
            guard isCurrent(generation), !Task.isCancelled else { return }
            added = refs
            addedSetFailed = false
        } catch {
            guard isCurrent(generation), !Task.isCancelled else { return }
            let failure = error as NSError
            let domain = failure.domain
            let code = failure.code
            searchLogger.error(
                "Added-set query failed: \(domain, privacy: .public) \(code, privacy: .public)"
            )
            addedSetFailed = true
        }

        results = append ? Self.merged(results, response.results) : response.results
        states = response.states
        page = targetPage
        hasMore = Self.hasMore(states)
        isSearching = false
        isLoadingMore = false
    }

    private func isCurrent(_ candidate: Int) -> Bool {
        candidate == generation && !Task.isCancelled
    }

    private func invalidate() {
        generation += 1
        searchTask?.cancel()
        searchTask = nil
        pagingTask?.cancel()
        pagingTask = nil
    }

    // MARK: Added set and collection actions

    func add(_ result: SearchResult) async {
        do {
            _ = try await repository.add(result.payload, status: targetStatus)
            added.insert(ApiRef(category: result.category, apiId: result.apiId))
            addedRevision += 1
            recordCurrentSearch()
        } catch {
            let failure = error as NSError
            let domain = failure.domain
            let code = failure.code
            searchLogger.error(
                "Add from search failed: \(domain, privacy: .public) \(code, privacy: .public)"
            )
            actionFailure = .add
        }
    }

    func remove(_ result: SearchResult) async {
        do {
            try await repository.delete(id: result.id)
            added.remove(ApiRef(category: result.category, apiId: result.apiId))
            removedRevision += 1
            recordCurrentSearch()
        } catch {
            let failure = error as NSError
            let domain = failure.domain
            let code = failure.code
            searchLogger.error(
                "Remove from search failed: \(domain, privacy: .public) \(code, privacy: .public)"
            )
            actionFailure = .remove
        }
    }

    /// Retries only the added-set query, keeping the visible results.
    func retryAddedSet() {
        addedSetFailed = false
        let current = generation
        Task { [weak self] in
            guard let self else { return }
            do {
                let refs = try await self.repository.addedApiIds()
                guard self.isCurrent(current) else { return }
                self.added = refs
                self.addedSetFailed = false
            } catch {
                guard self.isCurrent(current) else { return }
                self.addedSetFailed = true
            }
        }
    }

    // MARK: States

    private func idleStates() -> [ItemCategory: SearchSourceState] {
        [.game: .idle, .book: .idle]
    }

    private func loadingStates() -> [ItemCategory: SearchSourceState] {
        var states = idleStates()
        if scope.sources.contains(.games) { states[.game] = .loading }
        if scope.sources.contains(.books) { states[.book] = .loading }
        return states
    }

    private func failedStates(_ error: APIError) -> [ItemCategory: SearchSourceState] {
        var states = idleStates()
        if scope.sources.contains(.games) { states[.game] = .failed(error) }
        if scope.sources.contains(.books) { states[.book] = .failed(error) }
        return states
    }

    private static func hasMore(_ states: [ItemCategory: SearchSourceState]) -> Bool {
        states.values.contains { state in
            if case .ok(let count) = state { return count >= pageSize }
            return false
        }
    }

    /// Appends new rows while preserving order and dropping ids already shown
    /// (parity.md row 4).
    static func merged(_ existing: [SearchResult], _ new: [SearchResult]) -> [SearchResult] {
        var seen = Set(existing.map(\.id))
        var merged = existing
        for result in new where seen.insert(result.id).inserted {
            merged.append(result)
        }
        return merged
    }
}
