import Foundation
import MosaicCore

/// A minimal repository for view-model tests: only the observation stream is
/// meaningful; every write throws so a test can never pass by writing.
enum CollectionStubError: Error, Equatable {
    case unimplemented
}

struct CollectionStubRepository: ItemRepository {
    var stream: @Sendable (ItemStatus, Set<ItemCategory>, ItemOrder)
        -> AsyncThrowingStream<[Item], any Error>

    init(
        stream: @escaping @Sendable (ItemStatus, Set<ItemCategory>, ItemOrder)
            -> AsyncThrowingStream<[Item], any Error>
    ) {
        self.stream = stream
    }

    func item(id: UUID) async throws -> Item? { nil }

    func items(
        status: ItemStatus,
        categories: Set<ItemCategory>,
        order: ItemOrder
    ) async throws -> [Item] { [] }

    func allItems(order: ItemOrder) async throws -> [Item] { [] }

    func addedApiIds() async throws -> Set<ApiRef> { [] }

    func pendingConflictCount() async throws -> Int { 0 }

    func add(
        _ payload: ItemPayload,
        status: ItemStatus,
        now: Date
    ) async throws -> Item {
        throw CollectionStubError.unimplemented
    }

    func setStatus(id: UUID, to status: ItemStatus, now: Date) async throws {
        throw CollectionStubError.unimplemented
    }

    func updateDetail(
        id: UUID,
        payload: ItemPayload,
        state: DetailState,
        now: Date
    ) async throws {
        throw CollectionStubError.unimplemented
    }

    func setDetailState(id: UUID, state: DetailState, now: Date) async throws {
        throw CollectionStubError.unimplemented
    }

    func touch(id: UUID, now: Date) async throws {
        throw CollectionStubError.unimplemented
    }

    func delete(id: UUID, now: Date) async throws {
        throw CollectionStubError.unimplemented
    }

    func deleteAll(now: Date) async throws -> Int {
        throw CollectionStubError.unimplemented
    }

    func observe(
        status: ItemStatus,
        categories: Set<ItemCategory>,
        order: ItemOrder
    ) -> AsyncThrowingStream<[Item], any Error> {
        stream(status, categories, order)
    }
}

enum TestItems {
    /// A complete game payload, small enough to read in a test.
    static func game(
        apiId: String,
        name: String,
        status: ItemStatus = .notStarted,
        now: Date = Date(timeIntervalSince1970: 1_700_000_000)
    ) throws -> Item {
        let payload = ItemPayload(
            raw: .object([
                "schemaVersion": .number(1),
                "category": .string("game"),
                "apiId": .string(apiId),
                "game": .object([
                    "name": .string(name),
                    "first_release_date": .number(1_600_000_000),
                ]),
                "book": .null,
                "display": .object([
                    "name": .string(name),
                    "shortDesc": .string(""),
                    "thumbURL": .null,
                    "coverURL": .null,
                    "summary": .null,
                    "storyInfo": .array([]),
                    "itemInfo": .array([]),
                ]),
            ])
        )
        return try Item.make(payload: payload, status: status, now: now)
    }
}
