import Foundation
import MosaicCore

enum DetailTestError: Error, Equatable {
    case store
    case unimplemented
}

/// An in-memory repository for the detail state machine: reads and writes are real
/// enough to assert what the view model persisted, and each failure switch lets a
/// test drive the error path without a database.
actor DetailStubRepository: ItemRepository {
    struct DetailUpdate: Equatable, Sendable {
        var id: UUID
        var payload: ItemPayload
        var state: DetailState
    }

    struct StateUpdate: Equatable, Sendable {
        var id: UUID
        var state: DetailState
    }

    struct StatusUpdate: Equatable, Sendable {
        var id: UUID
        var status: ItemStatus
    }

    private var stored: [UUID: Item]
    private(set) var detailUpdates: [DetailUpdate] = []
    private(set) var stateUpdates: [StateUpdate] = []
    private(set) var statusUpdates: [StatusUpdate] = []
    private(set) var touches: [UUID] = []
    private(set) var deletes: [UUID] = []
    private var readError: DetailTestError?
    private var statusError: DetailTestError?
    private var touchError: DetailTestError?
    private var deleteError: DetailTestError?

    init(items: [Item]) {
        stored = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
    }

    func setReadError(_ error: DetailTestError?) { readError = error }
    func setStatusError(_ error: DetailTestError?) { statusError = error }
    func setTouchError(_ error: DetailTestError?) { touchError = error }
    func setDeleteError(_ error: DetailTestError?) { deleteError = error }

    func item(id: UUID) async throws -> Item? {
        if let readError { throw readError }
        return stored[id]
    }

    func items(
        status: ItemStatus,
        categories: Set<ItemCategory>,
        order: ItemOrder
    ) async throws -> [Item] {
        Array(stored.values)
    }

    func allItems(order: ItemOrder) async throws -> [Item] {
        Array(stored.values)
    }

    func addedApiIds() async throws -> Set<ApiRef> {
        Set(stored.values.map { ApiRef(category: $0.category, apiId: $0.apiId) })
    }

    func pendingConflictCount() async throws -> Int { 0 }

    func add(
        _ payload: ItemPayload,
        status: ItemStatus,
        now: Date
    ) async throws -> Item {
        throw DetailTestError.unimplemented
    }

    func setStatus(id: UUID, to status: ItemStatus, now: Date) async throws {
        if let statusError { throw statusError }
        guard var row = stored[id] else { throw StoreError.notFound(id) }
        row.status = status
        row.modifiedAt = now
        row.updatedAt = now
        row.dirty = true
        stored[id] = row
        statusUpdates.append(StatusUpdate(id: id, status: status))
    }

    func updateDetail(
        id: UUID,
        payload: ItemPayload,
        state: DetailState,
        now: Date
    ) async throws {
        guard var row = stored[id] else { throw StoreError.notFound(id) }
        row.payload = payload
        row.detailState = state
        row.modifiedAt = now
        row.updatedAt = now
        row.dirty = true
        stored[id] = row
        detailUpdates.append(DetailUpdate(id: id, payload: payload, state: state))
    }

    func setDetailState(id: UUID, state: DetailState, now: Date) async throws {
        guard var row = stored[id] else { throw StoreError.notFound(id) }
        row.detailState = state
        row.updatedAt = now
        row.dirty = true
        stored[id] = row
        stateUpdates.append(StateUpdate(id: id, state: state))
    }

    func touch(id: UUID, now: Date) async throws {
        if let touchError { throw touchError }
        guard var row = stored[id] else { throw StoreError.notFound(id) }
        row.modifiedAt = now
        row.updatedAt = now
        row.dirty = true
        stored[id] = row
        touches.append(id)
    }

    func delete(id: UUID, now: Date) async throws {
        if let deleteError { throw deleteError }
        stored[id] = nil
        deletes.append(id)
    }

    func deleteAll(now: Date) async throws -> Int {
        throw DetailTestError.unimplemented
    }

    nonisolated func observe(
        status: ItemStatus,
        categories: Set<ItemCategory>,
        order: ItemOrder
    ) -> AsyncThrowingStream<[Item], any Error> {
        AsyncThrowingStream { $0.finish() }
    }
}

/// Sequential detail outcomes: the first call takes the first outcome, repeated
/// calls reuse the last one. Records the OLIDs the view model asked for.
actor DetailStubService: BookDetailFetching {
    struct Call: Equatable, Sendable {
        var workOLID: String?
        var editionOLID: String?
    }

    enum Outcome: Sendable {
        case success(BookDetail)
        case failure(APIError)
    }

    private(set) var calls: [Call] = []
    private var outcomes: [Outcome]

    init(outcomes: [Outcome] = [.success(BookDetail())]) {
        self.outcomes = outcomes
    }

    func fetchDetails(
        workOLID: String?,
        editionOLID: String?
    ) async throws -> BookDetail {
        calls.append(Call(workOLID: workOLID, editionOLID: editionOLID))
        guard let outcome = outcomes.first else {
            throw APIError.transport("no detail outcome")
        }
        if outcomes.count > 1 {
            outcomes.removeFirst()
        }
        switch outcome {
        case .success(let detail):
            return detail
        case .failure(let error):
            throw error
        }
    }
}

/// Images for the detail tests: the prefetch either yields the given bytes or
/// fails; every request is counted so "no cover means no request" is provable.
actor DetailStubImages: ImageLoading {
    enum Outcome: Sendable {
        case data(Data)
        case failure
    }

    private let outcome: Outcome
    private(set) var calls = 0

    init(outcome: Outcome = .failure) {
        self.outcome = outcome
    }

    func data(for url: URL) async throws -> Data {
        calls += 1
        switch outcome {
        case .data(let data): return data
        case .failure: throw DetailTestError.unimplemented
        }
    }
}

/// Payloads shaped exactly like the ones the app stores, with the detail
/// documents absent so the pending path is real.
enum DetailTestItems {
    static let bookOLID = "OL893415W"
    static let editionOLID = "OL47431089M"

    static func game(
        name: String = "Celeste",
        detailState: DetailState = .complete,
        coverURL: String? = nil
    ) throws -> Item {
        var game: [String: JSONValue] = [
            "name": .string(name),
            "first_release_date": .number(1_600_000_000),
        ]
        if let coverURL {
            game["cover"] = .object(["url": .string(coverURL)])
        }

        var payload = ItemPayload(
            raw: .object([
                "schemaVersion": .number(1),
                "category": .string("game"),
                "apiId": .string("uitest-\(name)"),
                "game": .object(game),
                "book": .null,
            ])
        )
        try payload.setDisplay(try DisplayDerivation.payload(payload))
        return try Item.make(
            payload: payload,
            detailState: detailState,
            now: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }

    static func book(
        name: String = "Dune",
        detailState: DetailState = .pending,
        withEdition: Bool = false
    ) throws -> Item {
        var search: [String: JSONValue] = [
            "key": .string("/works/\(bookOLID)"),
            "title": .string(name),
            "author_name": .array([.string("Frank Herbert")]),
            "first_publish_year": .number(1965),
        ]
        if withEdition {
            search["editions"] = .object([
                "docs": .array([
                    .object(["key": .string("/books/\(editionOLID)")])
                ])
            ])
        }

        var payload = ItemPayload(
            raw: .object([
                "schemaVersion": .number(1),
                "category": .string("book"),
                "apiId": .string("/works/\(bookOLID)"),
                "game": .null,
                "book": .object([
                    "search": .object(search),
                    "work": .null,
                    "edition": .null,
                ]),
            ])
        )
        try payload.setDisplay(try DisplayDerivation.payload(payload))
        return try Item.make(
            payload: payload,
            detailState: detailState,
            now: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }

    static let detail = BookDetail(
        work: .object([
            "key": .string("/works/\(bookOLID)"),
            "description": .string("A summary"),
        ]),
        edition: .object([
            "key": .string("/books/\(editionOLID)"),
            "publishers": .array([.string("Chilton Books")]),
        ])
    )
}
