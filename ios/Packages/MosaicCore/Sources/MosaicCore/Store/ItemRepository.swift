import Foundation
import GRDB

/// The identity half of the `(category, api_id)` unique key. Search results are
/// checked against a set of these in one query (parity.md row 5).
public struct ApiRef: Hashable, Sendable {
    public var category: ItemCategory
    public var apiId: String

    public init(category: ItemCategory, apiId: String) {
        self.category = category
        self.apiId = apiId
    }
}

/// The local collection. The only writer of `AppDatabase`; features, view models
/// and (later) the sync layer all go through it.
public protocol ItemRepository: Sendable {
    /// A live item; tombstones read as `nil`.
    func item(id: UUID) async throws -> Item?

    /// One status bucket, filtered and sorted in SQL.
    func items(
        status: ItemStatus,
        categories: Set<ItemCategory>,
        order: ItemOrder
    ) async throws -> [Item]

    /// Every live row, for export and tests. Strict: a corrupt row throws instead of
    /// being skipped, so an export can never lose an item silently.
    func allItems(order: ItemOrder) async throws -> [Item]

    /// Every live `(category, apiId)`, one query for a whole search page.
    func addedApiIds() async throws -> Set<ApiRef>

    /// Staged conflicts. Rotation and "delete all" are refused while non-zero.
    func pendingConflictCount() async throws -> Int

    /// Adds an item, or updates/resurrects the row with the same deterministic id.
    /// `display` is recomputed from the raw content before it is stored. A book added
    /// from search lands in `.pending`, so its work/edition are fetched afterwards.
    func add(_ payload: ItemPayload, status: ItemStatus, now: Date) async throws -> Item

    func setStatus(id: UUID, to status: ItemStatus, now: Date) async throws

    /// Detail arrival: new payload plus the next `detail_state`.
    func updateDetail(
        id: UUID,
        payload: ItemPayload,
        state: DetailState,
        now: Date
    ) async throws

    /// Moves `detail_state` only (a failed fetch): the user-facing `modified_at`
    /// must not jump just because the network did (docs/ios-plan.md §5.2).
    func setDetailState(id: UUID, state: DetailState, now: Date) async throws

    /// "Refresh date": moves `modified_at` without touching the content.
    func touch(id: UUID, now: Date) async throws

    /// Soft delete. The row stays as a tombstone; reads stop returning it.
    func delete(id: UUID, now: Date) async throws

    /// The danger zone: tombstones every live row in one statement, returns the count.
    /// Refused with `StoreError.conflictsPending` while a staged decision is open.
    @discardableResult
    func deleteAll(now: Date) async throws -> Int

    /// Bucket observation for SwiftUI. It yields the bucket immediately, then on every
    /// change; a store failure finishes the stream with that error, never a crash.
    nonisolated func observe(
        status: ItemStatus,
        categories: Set<ItemCategory>,
        order: ItemOrder
    ) -> AsyncThrowingStream<[Item], any Error>
}

public extension ItemRepository {
    func add(_ payload: ItemPayload, status: ItemStatus) async throws -> Item {
        try await add(payload, status: status, now: Date())
    }

    func setStatus(id: UUID, to status: ItemStatus) async throws {
        try await setStatus(id: id, to: status, now: Date())
    }

    func updateDetail(
        id: UUID,
        payload: ItemPayload,
        state: DetailState
    ) async throws {
        try await updateDetail(id: id, payload: payload, state: state, now: Date())
    }

    func setDetailState(id: UUID, state: DetailState) async throws {
        try await setDetailState(id: id, state: state, now: Date())
    }

    func touch(id: UUID) async throws {
        try await touch(id: id, now: Date())
    }

    func delete(id: UUID) async throws {
        try await delete(id: id, now: Date())
    }

    @discardableResult
    func deleteAll() async throws -> Int {
        try await deleteAll(now: Date())
    }
}

/// The GRDB implementation. An actor because it owns the write path: concurrent
/// callers are serialised, and no feature ever touches the database directly.
public actor StoreItemRepository: ItemRepository, CollectionTransferring {
    private let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    public init(path: URL) throws {
        database = try AppDatabase(path: path)
    }

    public func close() throws {
        try database.close()
    }

    // MARK: Reads

    public func item(id: UUID) async throws -> Item? {
        try await database.writer.read { db in
            try AppDatabase.fetchItem(db, id: id)
        }
    }

    public func items(
        status: ItemStatus,
        categories: Set<ItemCategory>,
        order: ItemOrder
    ) async throws -> [Item] {
        try await database.writer.read { db in
            try AppDatabase.fetchItems(db, status: status, categories: categories, order: order)
        }
    }

    public func allItems(order: ItemOrder) async throws -> [Item] {
        try await database.writer.read { db in
            try AppDatabase.fetchItems(
                db,
                status: nil,
                categories: nil,
                order: order,
                skippingCorruptRows: false
            )
        }
    }

    public func addedApiIds() async throws -> Set<ApiRef> {
        try await database.writer.read { db in
            try AppDatabase.fetchApiRefs(db)
        }
    }

    public func pendingConflictCount() async throws -> Int {
        try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sync_conflict") ?? 0
        }
    }

    // MARK: Collection transfer (IOS8a)

    public func storedItems() async throws -> [Item] {
        try await database.writer.read { db in
            try AppDatabase.fetchAllStoredItems(db)
        }
    }

    public func replaceCollection(
        with file: CollectionFile,
        now: Date
    ) async throws -> ImportSummary {
        try await database.writer.write { db in
            let before = try AppDatabase.fetchAllStoredItems(db)
            let beforeByID = Dictionary(
                before.map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            let fileIDs = Set(file.items.map(\.id))
            let summary = ImportSummary(file: file, current: before)

            for fileItem in file.items {
                let existing = beforeByID[fileItem.id]
                // A second import of the same file must change nothing, not even
                // `updated_at` or `dirty`.
                if let existing, fileItem.matches(existing) { continue }

                let row = fileItem.makeItem(rev: existing?.rev ?? 0, now: now)
                if existing == nil {
                    try AppDatabase.insert(row, in: db)
                } else {
                    try AppDatabase.update(row, in: db)
                }
            }

            // The file is the chosen collection: a live row it does not mention
            // leaves the shelf. A local tombstone stays untouched, because dropping
            // it would resurrect the item on the next sync.
            for row in before where !fileIDs.contains(row.id) && row.deletedAt == nil {
                var tombstone = row
                tombstone.deletedAt = now
                tombstone.updatedAt = now
                tombstone.dirty = true
                try AppDatabase.update(tombstone, in: db)
            }

            return summary
        }
    }

    // MARK: Writes

    public func add(
        _ payload: ItemPayload,
        status: ItemStatus,
        now: Date
    ) async throws -> Item {
        var storedPayload = payload
        try storedPayload.validate()
        try storedPayload.setDisplay(try DisplayDerivation.payload(storedPayload))
        let payload = storedPayload

        let candidate = try Item.make(payload: payload, status: status, now: now)

        return try await database.writer.write { db in
            if let existing = try AppDatabase.fetchStoredItem(db, id: candidate.id) {
                var row = existing
                row.status = status
                row.payload = payload
                row.modifiedAt = now
                row.updatedAt = now
                row.deletedAt = nil // tombstone resurrection, same row (§3)
                row.dirty = true
                // The caller's payload wins, so the detail state must follow it: a book
                // re-added from search goes back to `.pending` and is fetched again.
                // Never keep `.complete` over a payload whose details it no longer has.
                row.detailState = candidate.detailState
                try AppDatabase.update(row, in: db)
                return row
            }

            try AppDatabase.insert(candidate, in: db)
            return candidate
        }
    }

    public func setStatus(id: UUID, to status: ItemStatus, now: Date) async throws {
        try await database.writer.write { db in
            guard var row = try AppDatabase.fetchItem(db, id: id) else {
                throw StoreError.notFound(id)
            }
            row.status = status
            row.modifiedAt = now
            row.updatedAt = now
            row.dirty = true
            try AppDatabase.update(row, in: db)
        }
    }

    public func updateDetail(
        id: UUID,
        payload: ItemPayload,
        state: DetailState,
        now: Date
    ) async throws {
        var storedPayload = payload
        try storedPayload.validate()
        try storedPayload.setDisplay(try DisplayDerivation.payload(storedPayload))
        let payload = storedPayload

        try await database.writer.write { db in
            guard var row = try AppDatabase.fetchItem(db, id: id) else {
                throw StoreError.notFound(id)
            }
            guard payload.category == row.category, payload.apiId == row.apiId else {
                throw StoreError.identityMismatch(id)
            }

            row.payload = payload
            row.detailState = state
            row.modifiedAt = now
            row.updatedAt = now
            row.dirty = true
            try AppDatabase.update(row, in: db)
        }
    }

    public func setDetailState(
        id: UUID,
        state: DetailState,
        now: Date
    ) async throws {
        try await database.writer.write { db in
            guard var row = try AppDatabase.fetchItem(db, id: id) else {
                throw StoreError.notFound(id)
            }
            row.detailState = state
            row.updatedAt = now
            row.dirty = true
            try AppDatabase.update(row, in: db)
        }
    }

    public func touch(id: UUID, now: Date) async throws {
        try await database.writer.write { db in
            guard var row = try AppDatabase.fetchItem(db, id: id) else {
                throw StoreError.notFound(id)
            }
            row.modifiedAt = now
            row.updatedAt = now
            row.dirty = true
            try AppDatabase.update(row, in: db)
        }
    }

    public func delete(id: UUID, now: Date) async throws {
        try await database.writer.write { db in
            guard var row = try AppDatabase.fetchStoredItem(db, id: id) else {
                throw StoreError.notFound(id)
            }
            guard row.deletedAt == nil else { return } // already a tombstone
            row.deletedAt = now
            row.updatedAt = now
            row.dirty = true
            try AppDatabase.update(row, in: db)
        }
    }

    @discardableResult
    public func deleteAll(now: Date) async throws -> Int {
        try await database.writer.write { db in
            let pending = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sync_conflict") ?? 0
            guard pending == 0 else { throw StoreError.conflictsPending(pending) }
            return try AppDatabase.tombstoneAll(db, now: now)
        }
    }

    // MARK: Observation

    public nonisolated func observe(
        status: ItemStatus,
        categories: Set<ItemCategory>,
        order: ItemOrder
    ) -> AsyncThrowingStream<[Item], any Error> {
        ItemObservation.stream(
            in: database.writer,
            status: status,
            categories: categories,
            order: order
        )
    }
}
