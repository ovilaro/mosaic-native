import Foundation
import MosaicCore

enum SearchStubError: Error, Equatable {
    case unimplemented
    case store
}

/// An in-memory collection for search tests: the added-set is real, so the
/// add/remove toggles and the per-page bulk query are observed, not mocked.
actor SearchStubRepository: ItemRepository {
    private(set) var refs: Set<ApiRef>
    private(set) var addedApiIdsCalls = 0
    private(set) var added: [Item] = []
    private(set) var deleted: [UUID] = []
    private var addedApiIdsError: SearchStubError?
    private var addError: SearchStubError?

    init(refs: Set<ApiRef> = []) {
        self.refs = refs
    }

    func setAddedApiIdsError(_ error: SearchStubError?) {
        addedApiIdsError = error
    }

    func setAddError(_ error: SearchStubError?) {
        addError = error
    }

    func item(id: UUID) async throws -> Item? {
        added.first { $0.id == id }
    }

    func items(
        status: ItemStatus,
        categories: Set<ItemCategory>,
        order: ItemOrder
    ) async throws -> [Item] {
        added
    }

    func allItems(order: ItemOrder) async throws -> [Item] {
        added
    }

    func addedApiIds() async throws -> Set<ApiRef> {
        addedApiIdsCalls += 1
        if let addedApiIdsError { throw addedApiIdsError }
        return refs
    }

    func pendingConflictCount() async throws -> Int { 0 }

    func add(
        _ payload: ItemPayload,
        status: ItemStatus,
        now: Date
    ) async throws -> Item {
        if let addError { throw addError }
        let item = try Item.make(payload: payload, status: status, now: now)
        refs.insert(ApiRef(category: item.category, apiId: item.apiId))
        added.append(item)
        return item
    }

    func setStatus(id: UUID, to status: ItemStatus, now: Date) async throws {
        throw SearchStubError.unimplemented
    }

    func updateDetail(
        id: UUID,
        payload: ItemPayload,
        state: DetailState,
        now: Date
    ) async throws {
        throw SearchStubError.unimplemented
    }

    func setDetailState(id: UUID, state: DetailState, now: Date) async throws {
        throw SearchStubError.unimplemented
    }

    func touch(id: UUID, now: Date) async throws {
        throw SearchStubError.unimplemented
    }

    func delete(id: UUID, now: Date) async throws {
        deleted.append(id)
        refs = refs.filter {
            ItemID.make(category: $0.category, apiId: $0.apiId) != id
        }
        added.removeAll { $0.id == id }
    }

    func deleteAll(now: Date) async throws -> Int {
        throw SearchStubError.unimplemented
    }

    nonisolated func observe(
        status: ItemStatus,
        categories: Set<ItemCategory>,
        order: ItemOrder
    ) -> AsyncThrowingStream<[Item], any Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

/// Records every call and delegates to the test's handler.
actor SearchStubService: SearchProviding {
    struct Call: Equatable, Sendable {
        var query: String
        var page: Int
        var sources: SearchSources
    }

    private(set) var calls: [Call] = []
    private let handler:
        @Sendable (String, Int, SearchSources) async throws -> SearchResponse

    init(
        handler: @escaping @Sendable (String, Int, SearchSources) async throws
            -> SearchResponse
    ) {
        self.handler = handler
    }

    func search(
        query: String,
        page: Int,
        sources: SearchSources
    ) async throws -> SearchResponse {
        calls.append(Call(query: query, page: page, sources: sources))
        return try await handler(query, page, sources)
    }
}

extension TestItems {
    static func searchResult(
        category: ItemCategory,
        apiId: String,
        name: String
    ) throws -> SearchResult {
        let game: JSONValue
        let book: JSONValue
        switch category {
        case .game:
            game = .object([
                "name": .string(name),
                "first_release_date": .number(1_600_000_000),
            ])
            book = .null
        case .book:
            game = .null
            book = .object([
                "search": .object([
                    "key": .string(apiId),
                    "title": .string(name),
                    "author_name": .array([.string("Author")]),
                    "first_publish_year": .number(1965),
                ]),
                "work": .null,
                "edition": .null,
            ])
        }

        var payload = ItemPayload(
            raw: .object([
                "schemaVersion": .number(1),
                "category": .string(category.rawValue),
                "apiId": .string(apiId),
                "game": game,
                "book": book,
            ])
        )
        try payload.setDisplay(try DisplayDerivation.payload(payload))
        return SearchResult(category: category, apiId: apiId, payload: payload)
    }
}

/// A response with both source states spelled out.
func searchResponse(
    query: String,
    page: Int = 0,
    results: [SearchResult],
    game: SearchSourceState = .idle,
    book: SearchSourceState = .idle,
    isLatest: Bool = true
) -> SearchResponse {
    SearchResponse(
        query: query,
        page: page,
        results: results,
        states: [.game: game, .book: book],
        isLatest: isLatest
    )
}
