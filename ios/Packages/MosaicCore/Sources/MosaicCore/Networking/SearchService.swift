import Foundation

public protocol GameSearching: Sendable {
    func searchGames(query: String, page: Int) async throws -> [IGDBGameHit]
}

public protocol BookSearching: Sendable {
    func searchBooks(query: String, page: Int) async throws -> [OpenLibraryBookHit]
}

/// One search row, already shaped as a canonical payload so adding it later is a
/// store write, not a second API round trip.
public struct SearchResult: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var category: ItemCategory
    public var apiId: String
    public var payload: ItemPayload

    public init(category: ItemCategory, apiId: String, payload: ItemPayload) {
        self.id = ItemID.make(category: category, apiId: apiId)
        self.category = category
        self.apiId = apiId
        self.payload = payload
    }

    public var display: DisplaySnapshot {
        payload.display
    }
}

public enum SearchSourceState: Equatable, Sendable {
    case idle
    case loading
    case ok(count: Int)
    case failed(APIError)
}

/// Which sources a search should query. A scope of Games must not spend IGDB's
/// rate limit on an Open Library request (docs/ios-plan.md §9.5); an unrequested
/// source reports `.idle`, never `.ok(count: 0)`.
public struct SearchSources: OptionSet, Sendable, Hashable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let games = SearchSources(rawValue: 1 << 0)
    public static let books = SearchSources(rawValue: 1 << 1)
    public static let all: SearchSources = [.games, .books]
}

/// The seam between the feature and the network layer, so view-model tests can
/// drive pages, delays and partial failures without a URLSession.
public protocol SearchProviding: Sendable {
    func search(
        query: String,
        page: Int,
        sources: SearchSources
    ) async throws -> SearchResponse
}

public struct SearchResponse: Equatable, Sendable {
    public var query: String
    public var page: Int
    public var results: [SearchResult]
    /// One entry per source, so the UI can show a retry for one and results for
    /// the other (parity.md row 23).
    public var states: [ItemCategory: SearchSourceState]
    /// False when a newer query superseded this call; only the newest response
    /// may be rendered (parity.md row 3).
    public var isLatest: Bool

    public init(
        query: String,
        page: Int,
        results: [SearchResult],
        states: [ItemCategory: SearchSourceState],
        isLatest: Bool
    ) {
        self.query = query
        self.page = page
        self.results = results
        self.states = states
        self.isLatest = isLatest
    }
}

/// Concurrent IGDB + Open Library search with interleaved, deduplicated pages.
///
/// The service also owns the "newer query wins" rule: every call takes a
/// generation number, and a response is published only if it still is the latest
/// one when its fan-out completes. The view model must cancel the previous task
/// as well; this guard is the backstop for late completions.
public actor SearchService: SearchProviding {
    private let games: any GameSearching
    private let books: any BookSearching
    private var generation = 0
    public private(set) var latest: SearchResponse?

    public init(games: any GameSearching, books: any BookSearching) {
        self.games = games
        self.books = books
    }

    public func search(
        query: String,
        page: Int = 0,
        sources: SearchSources = .all
    ) async throws -> SearchResponse {
        generation += 1
        let token = generation
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let page = max(0, page)

        guard !term.isEmpty else {
            let response = SearchResponse(
                query: "",
                page: page,
                results: [],
                states: [.game: .idle, .book: .idle],
                isLatest: token == generation
            )
            latest = response
            return response
        }

        // Both requested sources start before either is awaited: sequential
        // fetches are the Flutter defect this replaces (parity.md row 6).
        async let gameLoad = Self.loadGamesIfRequested(games, term, page, sources)
        async let bookLoad = Self.loadBooksIfRequested(books, term, page, sources)
        let (gameResult, bookResult) = await (gameLoad, bookLoad)

        try Task.checkCancellation()

        let (gameResults, gameState) = Self.unpack(gameResult)
        let (bookResults, bookState) = Self.unpack(bookResult)

        let response = SearchResponse(
            query: term,
            page: page,
            results: Self.interleave(gameResults, bookResults),
            states: [.game: gameState, .book: bookState],
            isLatest: token == generation
        )

        if response.isLatest {
            latest = response
        }
        return response
    }

    // MARK: Fan-out

    /// An unrequested source costs nothing and reports `.idle`.
    private static func loadGamesIfRequested(
        _ source: any GameSearching,
        _ query: String,
        _ page: Int,
        _ sources: SearchSources
    ) async -> Result<[SearchResult], APIError>? {
        guard sources.contains(.games) else { return nil }
        return await loadGames(source, query, page)
    }

    private static func loadBooksIfRequested(
        _ source: any BookSearching,
        _ query: String,
        _ page: Int,
        _ sources: SearchSources
    ) async -> Result<[SearchResult], APIError>? {
        guard sources.contains(.books) else { return nil }
        return await loadBooks(source, query, page)
    }

    private static func loadGames(
        _ source: any GameSearching,
        _ query: String,
        _ page: Int
    ) async -> Result<[SearchResult], APIError> {
        do {
            let hits = try await source.searchGames(query: query, page: page)
            let results = hits.compactMap(result(game:))
            // A non-empty page that produces no renderable result is a failure,
            // not "no results": the source state drives the retry affordance.
            guard hits.isEmpty || !results.isEmpty else {
                return .failure(.decoding("igdb: no usable results"))
            }
            return .success(results)
        } catch is CancellationError {
            return .failure(.cancelled)
        } catch let error as APIError {
            return .failure(error)
        } catch {
            return .failure(.transport(error.localizedDescription))
        }
    }

    private static func loadBooks(
        _ source: any BookSearching,
        _ query: String,
        _ page: Int
    ) async -> Result<[SearchResult], APIError> {
        do {
            let hits = try await source.searchBooks(query: query, page: page)
            let results = hits.compactMap(result(book:))
            guard hits.isEmpty || !results.isEmpty else {
                return .failure(.decoding("openlibrary: no usable results"))
            }
            return .success(results)
        } catch is CancellationError {
            return .failure(.cancelled)
        } catch let error as APIError {
            return .failure(error)
        } catch {
            return .failure(.transport(error.localizedDescription))
        }
    }

    private static func unpack(
        _ result: Result<[SearchResult], APIError>?
    ) -> ([SearchResult], SearchSourceState) {
        guard let result else { return ([], .idle) }
        switch result {
        case .success(let results): return (results, .ok(count: results.count))
        case .failure(let error): return ([], .failed(error))
        }
    }

    // MARK: Payloads

    private static func result(game hit: IGDBGameHit) -> SearchResult? {
        guard let id = hit.game.id else { return nil }
        let apiId = String(id)

        var payload = ItemPayload(raw: .object([
            "schemaVersion": .number(1),
            "category": .string(ItemCategory.game.rawValue),
            "apiId": .string(apiId),
            "game": hit.raw,
            "book": .null,
        ]))
        guard (try? payload.setDisplay(try DisplayDerivation.payload(payload))) != nil else {
            return nil
        }
        return SearchResult(category: .game, apiId: apiId, payload: payload)
    }

    private static func result(book hit: OpenLibraryBookHit) -> SearchResult? {
        guard let key = hit.doc.key, !key.isEmpty else { return nil }

        var payload = ItemPayload(raw: .object([
            "schemaVersion": .number(1),
            "category": .string(ItemCategory.book.rawValue),
            "apiId": .string(key),
            "game": .null,
            "book": .object([
                "search": hit.raw,
                "work": .null,
                "edition": .null,
            ]),
        ]))
        guard (try? payload.setDisplay(try DisplayDerivation.payload(payload))) != nil else {
            return nil
        }
        return SearchResult(category: .book, apiId: key, payload: payload)
    }

    /// `game, book, game, book…`, deduplicated by `(category, apiId)`.
    private static func interleave(
        _ games: [SearchResult],
        _ books: [SearchResult]
    ) -> [SearchResult] {
        var merged: [SearchResult] = []
        var seen = Set<ApiRef>()

        for index in 0..<max(games.count, books.count) {
            if index < games.count {
                let result = games[index]
                if seen.insert(ApiRef(category: result.category, apiId: result.apiId)).inserted {
                    merged.append(result)
                }
            }
            if index < books.count {
                let result = books[index]
                if seen.insert(ApiRef(category: result.category, apiId: result.apiId)).inserted {
                    merged.append(result)
                }
            }
        }
        return merged
    }
}
