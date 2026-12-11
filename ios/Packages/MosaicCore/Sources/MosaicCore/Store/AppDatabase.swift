import Foundation
import GRDB
import os

/// Store diagnostics. Ids and error kinds only: never a payload or its content.
private let logger = Logger(subsystem: "app.mosaic-native.ios", category: "store")

/// Store failures. Every one is typed and recoverable: a corrupt row is skipped
/// (or surfaced), never a crash (parity.md row 11).
public enum StoreError: Error, Equatable, Sendable {
    /// No live row with this id (tombstones are not readable through the API).
    case notFound(UUID)
    /// A row exists but its columns or payload cannot be decoded.
    case corruptRow(String)
    /// A payload describes a different item than the row it is written to.
    case identityMismatch(UUID)
    /// Destructive actions wait until the user has decided every staged conflict.
    case conflictsPending(Int)
}

/// The SQLite database behind `MosaicCore` (docs/ios-plan.md §5.2).
///
/// The schema is a line-for-line mirror of `shared/schema.sql`; the first migration
/// is `v1_initial`. GRDB records applied migrations in its `grdb_migrations` table,
/// and every migration also stamps the contract's `PRAGMA user_version` marker
/// (docs/data-contract.md §4). The store is the only writer: views and features go
/// through `ItemRepository`.
public final class AppDatabase: Sendable {
    /// A pool in production, a queue in tests. GRDB serialises writes either way.
    /// Internal: features and views never touch the database directly.
    let writer: any DatabaseWriter

    /// Opens (or creates) the database at `path` and runs pending migrations.
    public init(path: URL) throws {
        let fileURL = path.standardizedFileURL
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var configuration = Configuration()
        configuration.busyMode = .timeout(5)
        let pool = try DatabasePool(
            path: fileURL.path(percentEncoded: false),
            configuration: configuration
        )
        try Self.makeMigrator().migrate(pool)
        writer = pool
    }

    /// Wraps an existing writer (tests use an in-memory `DatabaseQueue`).
    public init(writer: any DatabaseWriter) throws {
        try Self.makeMigrator().migrate(writer)
        self.writer = writer
    }

    /// An empty in-memory database, the fast path for tests.
    public static func inMemory() throws -> AppDatabase {
        try AppDatabase(writer: DatabaseQueue())
    }

    public func close() throws {
        try writer.close()
    }

    // MARK: - Migrations

    /// `shared/schema.sql`, v1. Kept as a function because `DatabaseMigrator` is a
    /// value type: a shared static instance would be mutable global state.
    private static func makeMigrator() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1_initial") { db in
            try db.execute(sql: """
                CREATE TABLE item (
                    id            TEXT PRIMARY KEY NOT NULL,
                    api_id        TEXT NOT NULL DEFAULT '',
                    category      TEXT NOT NULL,
                    status        TEXT NOT NULL,
                    created_at    REAL NOT NULL,
                    modified_at   REAL NOT NULL,
                    detail_state  TEXT NOT NULL,
                    payload       TEXT NOT NULL,
                    updated_at    REAL NOT NULL,
                    deleted_at    REAL,
                    rev           INTEGER NOT NULL DEFAULT 0,
                    dirty         INTEGER NOT NULL DEFAULT 0
                );

                CREATE UNIQUE INDEX item_api_unique ON item(category, api_id)
                    WHERE deleted_at IS NULL AND api_id <> '';
                CREATE INDEX item_bucket ON item(status, deleted_at, modified_at);
                CREATE INDEX item_sync   ON item(updated_at);

                CREATE TABLE sync_conflict (
                    item_id      TEXT PRIMARY KEY NOT NULL,
                    remote       TEXT NOT NULL,
                    remote_rev   INTEGER NOT NULL,
                    detected_at  REAL NOT NULL
                );

                PRAGMA user_version = 1;
                """)
        }
        return migrator
    }

    // MARK: - Queries

    static let columns = """
        id, api_id, category, status, created_at, modified_at, detail_state, \
        payload, updated_at, deleted_at, rev, dirty
        """

    /// Live rows for one bucket. Filtering and sorting stay in SQL so the grid
    /// never re-sorts in Swift (parity.md row 9).
    ///
    /// `categories == nil` means every category; an empty set means none.
    /// `skippingCorruptRows` is the grid's behaviour: an unreadable row is logged and
    /// skipped. Export passes `false`, so a corrupt row throws instead of silently
    /// leaving a gap in the user's data.
    static func fetchItems(
        _ db: Database,
        status: ItemStatus?,
        categories: Set<ItemCategory>?,
        order: ItemOrder,
        skippingCorruptRows: Bool = true
    ) throws -> [Item] {
        var clauses = ["deleted_at IS NULL"]
        var arguments: [String: (any DatabaseValueConvertible)?] = [:]

        if let status {
            clauses.append("status = :status")
            arguments["status"] = status.rawValue
        }

        if let categories {
            guard !categories.isEmpty else { return [] }
            let names = categories
                .sorted { $0.rawValue < $1.rawValue }
                .enumerated()
                .map { index, category in
                    let name = "category\(index)"
                    arguments[name] = category.rawValue
                    return ":\(name)"
                }
            clauses.append("category IN (\(names.joined(separator: ", ")))")
        }

        let sql = """
            SELECT \(columns) FROM item
            WHERE \(clauses.joined(separator: " AND "))
            ORDER BY \(order.sqlOrder)
            """
        let rows = try Row.fetchAll(db, sql: sql, arguments: StatementArguments(arguments))
        // A corrupt row must not take the whole bucket down; skip it and log the id.
        // Single-row lookups and export are strict, so neither loses data silently.
        guard skippingCorruptRows else {
            return try rows.map { try ItemRecord(row: $0).item() }
        }
        return rows.compactMap { row in
            do {
                return try ItemRecord(row: row).item()
            } catch {
                Self.logSkipped(row, error: error)
                return nil
            }
        }
    }

    private static func logSkipped(_ row: Row, error: any Error) {
        let id: String = row["id"] ?? "?"
        let reason = String(describing: error)
        logger.warning(
            "Skipping unreadable item \(id, privacy: .public): \(reason, privacy: .public)"
        )
    }

    /// A live row. Tombstones are invisible to callers (docs/data-contract.md §4).
    static func fetchItem(_ db: Database, id: UUID) throws -> Item? {
        try Row.fetchOne(
            db,
            sql: "SELECT \(columns) FROM item WHERE id = ? AND deleted_at IS NULL",
            arguments: [id.uuidString]
        ).map { try ItemRecord(row: $0).item() }
    }

    /// Every row, tombstones included, in export order. Strict on purpose: an
    /// unreadable row must fail the export rather than lose an item silently.
    static func fetchAllStoredItems(_ db: Database) throws -> [Item] {
        let rows = try Row.fetchAll(
            db,
            sql: "SELECT \(columns) FROM item ORDER BY created_at ASC, id ASC"
        )
        return try rows.map { try ItemRecord(row: $0).item() }
    }

    /// A row including tombstones: the only lookup that may resurrect one.
    static func fetchStoredItem(_ db: Database, id: UUID) throws -> Item? {
        try Row.fetchOne(
            db,
            sql: "SELECT \(columns) FROM item WHERE id = ?",
            arguments: [id.uuidString]
        ).map { try ItemRecord(row: $0).item() }
    }

    /// The bulk added-set for search results: one query, never N+1 (parity.md row 5).
    static func fetchApiRefs(_ db: Database) throws -> Set<ApiRef> {
        let rows = try Row.fetchAll(
            db,
            sql: "SELECT category, api_id FROM item WHERE deleted_at IS NULL AND api_id <> ''"
        )
        return Set(rows.compactMap { row in
            let categoryText: String = row["category"]
            guard let category = ItemCategory(rawValue: categoryText) else { return nil }
            let apiId: String = row["api_id"]
            return ApiRef(category: category, apiId: apiId)
        })
    }

    // MARK: - Writes

    static func insert(_ item: Item, in db: Database) throws {
        let record = try ItemRecord(item)
        try db.execute(
            sql: """
                INSERT INTO item
                    (id, api_id, category, status, created_at, modified_at,
                     detail_state, payload, updated_at, deleted_at, rev, dirty)
                VALUES
                    (:id, :api_id, :category, :status, :created_at, :modified_at,
                     :detail_state, :payload, :updated_at, :deleted_at, :rev, :dirty)
                """,
            arguments: StatementArguments(record.arguments)
        )
    }

    static func update(_ item: Item, in db: Database) throws {
        var arguments = try ItemRecord(item).arguments
        arguments["id"] = item.id.uuidString
        try db.execute(
            sql: """
                UPDATE item SET
                    api_id = :api_id,
                    category = :category,
                    status = :status,
                    created_at = :created_at,
                    modified_at = :modified_at,
                    detail_state = :detail_state,
                    payload = :payload,
                    updated_at = :updated_at,
                    deleted_at = :deleted_at,
                    rev = :rev,
                    dirty = :dirty
                WHERE id = :id
                """,
            arguments: StatementArguments(arguments)
        )
    }

    /// Tombstones every live row in one statement. `updated_at` and `dirty` follow
    /// the same rule as any other content write (docs/data-contract.md §4).
    static func tombstoneAll(_ db: Database, now: Date) throws -> Int {
        try db.execute(
            sql: """
                UPDATE item
                SET deleted_at = :now, updated_at = :now, dirty = 1
                WHERE deleted_at IS NULL
                """,
            arguments: ["now": now.timeIntervalSince1970]
        )
        return db.changesCount
    }
}

// MARK: - Column mapping

/// Maps the twelve canonical columns to `Item`. Kept explicit so a schema change
/// fails a test instead of silently drifting.
struct ItemRecord {
    var id: String
    var apiId: String
    var category: String
    var status: String
    var createdAt: Double
    var modifiedAt: Double
    var detailState: String
    var payload: String
    var updatedAt: Double
    var deletedAt: Double?
    var rev: Int64
    var dirty: Int

    init(row: Row) throws {
        let idText: String = row["id"]
        guard UUID(uuidString: idText) != nil else {
            throw StoreError.corruptRow(idText)
        }

        id = idText
        apiId = row["api_id"]
        category = row["category"]
        status = row["status"]
        createdAt = row["created_at"]
        modifiedAt = row["modified_at"]
        detailState = row["detail_state"]
        payload = row["payload"]
        updatedAt = row["updated_at"]
        deletedAt = row["deleted_at"]
        rev = row["rev"]
        dirty = row["dirty"]
    }

    init(_ item: Item) throws {
        let data = try item.payload.raw.encoded()
        id = item.id.uuidString
        apiId = item.apiId
        category = item.category.rawValue
        status = item.status.rawValue
        createdAt = item.createdAt.wholeSeconds.timeIntervalSince1970
        modifiedAt = item.modifiedAt.wholeSeconds.timeIntervalSince1970
        detailState = item.detailState.rawValue
        payload = String(decoding: data, as: UTF8.self)
        updatedAt = item.updatedAt.wholeSeconds.timeIntervalSince1970
        deletedAt = item.deletedAt?.wholeSeconds.timeIntervalSince1970
        rev = item.rev
        dirty = item.dirty ? 1 : 0
    }

    var arguments: [String: (any DatabaseValueConvertible)?] {
        [
            "id": id,
            "api_id": apiId,
            "category": category,
            "status": status,
            "created_at": createdAt,
            "modified_at": modifiedAt,
            "detail_state": detailState,
            "payload": payload,
            "updated_at": updatedAt,
            "deleted_at": deletedAt,
            "rev": rev,
            "dirty": dirty,
        ]
    }

    func item() throws -> Item {
        guard let uuid = UUID(uuidString: id) else {
            throw StoreError.corruptRow(id)
        }
        guard let category = ItemCategory(rawValue: category) else {
            throw StoreError.corruptRow(id)
        }
        guard let status = ItemStatus(rawValue: status) else {
            throw StoreError.corruptRow(id)
        }
        guard let detailState = DetailState(rawValue: detailState) else {
            throw StoreError.corruptRow(id)
        }
        guard
            let data = payload.data(using: .utf8),
            let raw = try? JSONDecoder().decode(JSONValue.self, from: data)
        else {
            throw StoreError.corruptRow(id)
        }

        return Item(
            id: uuid,
            apiId: apiId,
            category: category,
            status: status,
            createdAt: Date(timeIntervalSince1970: createdAt),
            modifiedAt: Date(timeIntervalSince1970: modifiedAt),
            detailState: detailState,
            payload: ItemPayload(raw: raw),
            updatedAt: Date(timeIntervalSince1970: updatedAt),
            deletedAt: deletedAt.map(Date.init(timeIntervalSince1970:)),
            rev: rev,
            dirty: dirty != 0
        )
    }
}

private extension ItemOrder {
    /// Fixed SQL fragments, never user input. `id` is the stable tie-breaker so two
    /// rows sharing a timestamp still have one deterministic order.
    var sqlOrder: String {
        switch self {
        case .addedAsc: "created_at ASC, id ASC"
        case .addedDesc: "created_at DESC, id ASC"
        case .modifiedAsc: "modified_at ASC, id ASC"
        case .modifiedDesc: "modified_at DESC, id ASC"
        }
    }
}
