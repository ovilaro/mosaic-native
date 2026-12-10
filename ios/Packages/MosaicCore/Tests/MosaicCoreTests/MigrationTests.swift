import Foundation
import GRDB
import Testing

@testable import MosaicCore

@Suite("Migrations")
struct MigrationTests {
    private func assertSchema(_ database: AppDatabase) async throws {
        let itemColumns = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "PRAGMA table_info(item)").map { row -> String in
                row["name"]
            }
        }
        #expect(itemColumns == [
            "id", "api_id", "category", "status", "created_at", "modified_at",
            "detail_state", "payload", "updated_at", "deleted_at", "rev", "dirty",
        ])

        let conflictColumns = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "PRAGMA table_info(sync_conflict)").map { row -> String in
                row["name"]
            }
        }
        #expect(conflictColumns == ["item_id", "remote", "remote_rev", "detected_at"])

        let indexes = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "PRAGMA index_list(item)").compactMap { row -> String? in
                row["name"]
            }
        }
        // `sqlite_autoindex_item_1` backs the TEXT primary key; the three named
        // indexes are the contract's.
        #expect(Set(indexes.filter { !$0.hasPrefix("sqlite_autoindex_") })
            == ["item_api_unique", "item_bucket", "item_sync"])

        let uniqueSQL = try await database.writer.read { db in
            try String.fetchOne(
                db,
                sql: "SELECT sql FROM sqlite_master WHERE type = 'index' AND name = 'item_api_unique'"
            )
        }
        #expect(uniqueSQL?.contains("WHERE deleted_at IS NULL AND api_id <> ''") == true)

        let version = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "PRAGMA user_version")
        }
        #expect(version == 1)

        // GRDB decides what to run from `grdb_migrations`; `user_version` is the
        // contract marker every migration must also stamp.
        let applied = try await database.writer.read { db in
            try String.fetchSet(db, sql: "SELECT identifier FROM grdb_migrations")
        }
        #expect(applied == ["v1_initial"])
    }

    @Test("v1 creates the canonical schema on a file and reopening is idempotent")
    func migrateAndReopen() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "mosaic-migrations-\(UUID().uuidString)")
        let path = directory.appending(path: "mosaic.sqlite")
        defer { try? FileManager.default.removeItem(at: directory) }

        do {
            let database = try AppDatabase(path: path)
            try await assertSchema(database)

            let repository = StoreItemRepository(database: database)
            _ = try await repository.add(
                try StoreFixtures.game1234(),
                status: .notStarted,
                now: Date(timeIntervalSince1970: 1_000)
            )
            try database.close()
        }

        do {
            let database = try AppDatabase(path: path)
            try await assertSchema(database)

            let count = try await database.writer.read { db in
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM item")
            }
            #expect(count == 1)
            try database.close()
        }
    }
}
