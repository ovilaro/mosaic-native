import Foundation
import Testing

@testable import MosaicCore

/// IOS8a: the §6 export file and the replace-on-import rules.
///
/// The vectors are the contract's own files under `shared/fixtures/export/`,
/// read directly, so iOS and Android prove the same bytes.
@Suite("Collection file")
struct CollectionFileTests {
    private func date(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: seconds)
    }

    private func makeStore() throws -> (AppDatabase, StoreItemRepository) {
        let database = try AppDatabase.inMemory()
        return (database, StoreItemRepository(database: database))
    }

    private func fixtureRows(_ name: String) throws -> [JSONValue] {
        let json = try Fixtures.json("export/\(name).json")
        return try #require(json["rows"]?.arrayValue)
    }

    private func item(from row: JSONValue) throws -> Item {
        let payload = ItemPayload(raw: try #require(row["payload"]))
        return Item(
            id: try #require(row["id"]?.stringValue.flatMap(UUID.init(uuidString:))),
            apiId: try #require(row["api_id"]?.stringValue),
            category: try #require(row["category"]?.stringValue.flatMap(ItemCategory.init(rawValue:))),
            status: try #require(row["status"]?.stringValue.flatMap(ItemStatus.init(rawValue:))),
            createdAt: date(try #require(row["created_at"]?.doubleValue)),
            modifiedAt: date(try #require(row["modified_at"]?.doubleValue)),
            detailState: try #require(
                row["detail_state"]?.stringValue.flatMap(DetailState.init(rawValue:))
            ),
            payload: payload,
            updatedAt: date(try #require(row["updated_at"]?.doubleValue)),
            deletedAt: row["deleted_at"]?.doubleValue.map(date),
            rev: Int64(try #require(row["rev"]?.intValue)),
            dirty: try #require(row["dirty"]?.intValue) != 0
        )
    }

    private func seed(_ database: AppDatabase, _ name: String) async throws {
        let rows = try fixtureRows(name).map(item(from:))
        try await database.writer.write { db in
            for row in rows { try AppDatabase.insert(row, in: db) }
        }
    }

    // MARK: Decode and encode

    @Test("the shared collection vector decodes with tombstones and deterministic ids")
    func decodesTheSharedVector() throws {
        let file = try CollectionFile.decode(Fixtures.data("export/collection.json"))

        #expect(file.exportedAt == "2026-12-11T10:00:00Z")
        #expect(file.items.count == 4)
        #expect(file.liveItems.count == 3)
        #expect(file.deletedCount == 1)
        for item in file.items {
            #expect(item.id == ItemID.make(category: item.category, apiId: item.apiId))
            #expect(item.payload.category == item.category)
            #expect(item.payload.apiId == item.apiId)
        }
    }

    @Test("export round-trips through the shared format")
    func exportRoundTrips() throws {
        let original = try CollectionFile.decode(Fixtures.data("export/collection.json"))
        let decoded = try CollectionFile.decode(original.encoded())

        #expect(decoded == original)
    }

    @Test("an export carries no sync metadata, no key and only the contract keys")
    func exportShape() throws {
        let original = try CollectionFile.decode(Fixtures.data("export/collection.json"))
        let json = try JSONDecoder().decode(JSONValue.self, from: original.encoded())
        let object = try #require(json.objectValue)

        #expect(Set(object.keys) == ["format", "schemaVersion", "exportedAt", "items"])
        #expect(object["format"] == .string("mosaic-collection"))
        #expect(object["schemaVersion"]?.intValue == 1)

        for item in try #require(object["items"]?.arrayValue) {
            let keys = try #require(item.objectValue)
            #expect(
                Set(keys.keys) == [
                    "id", "status", "createdAt", "modifiedAt", "detailState",
                    "deletedAt", "payload",
                ]
            )
            #expect(keys["rev"] == nil)
            #expect(keys["dirty"] == nil)
            #expect(keys["syncKey"] == nil)
        }
    }

    @Test("a wrong format is refused")
    func wrongFormat() throws {
        var object = try #require(
            try JSONDecoder().decode(JSONValue.self, from: Fixtures.data("export/collection.json"))
                .objectValue
        )
        object["format"] = .string("other-collection")

        #expect(throws: CollectionFileError.wrongFormat("other-collection")) {
            _ = try CollectionFile.decode(try JSONEncoder().encode(JSONValue.object(object)))
        }
    }

    @Test("an unknown schema version is refused")
    func unknownVersion() throws {
        var object = try #require(
            try JSONDecoder().decode(JSONValue.self, from: Fixtures.data("export/collection.json"))
                .objectValue
        )
        object["schemaVersion"] = .number(2)

        #expect(throws: CollectionFileError.unsupportedSchemaVersion(2)) {
            _ = try CollectionFile.decode(try JSONEncoder().encode(JSONValue.object(object)))
        }
    }

    @Test("one broken id refuses the whole file")
    func brokenIdRefusesTheFile() {
        #expect(throws: CollectionFileError.idMismatch(index: 1)) {
            _ = try CollectionFile.decode(Fixtures.data("export/reject-bad-item.json"))
        }
    }

    @Test("duplicate ids are refused")
    func duplicateIDsRefused() throws {
        var object = try #require(
            try JSONDecoder().decode(JSONValue.self, from: Fixtures.data("export/collection.json"))
                .objectValue
        )
        var items = try #require(object["items"]?.arrayValue)
        items.append(items[0])
        object["items"] = .array(items)

        let duplicate = try #require(items[0]["id"]?.stringValue.flatMap(UUID.init(uuidString:)))
        #expect(throws: CollectionFileError.duplicateID(duplicate)) {
            _ = try CollectionFile.decode(try JSONEncoder().encode(JSONValue.object(object)))
        }
    }

    @Test("a stale display snapshot is re-derived at decode")
    func staleDisplayIsRedrawn() throws {
        let original = try CollectionFile.decode(Fixtures.data("export/collection.json"))
        let expected = original.items[0].payload.display.name

        var object = try #require(
            try JSONDecoder().decode(JSONValue.self, from: Fixtures.data("export/collection.json"))
                .objectValue
        )
        var items = try #require(object["items"]?.arrayValue)
        var item = try #require(items[0].objectValue)
        var payload = try #require(item["payload"]?.objectValue)
        var display = try #require(payload["display"]?.objectValue)
        display["name"] = .string("Wrong name")
        payload["display"] = .object(display)
        item["payload"] = .object(payload)
        items[0] = .object(item)
        object["items"] = .array(items)

        let decoded = try CollectionFile.decode(try JSONEncoder().encode(JSONValue.object(object)))

        #expect(decoded.items[0].payload.display.name == expected)
        #expect(decoded.items[0].payload.display.name != "Wrong name")
    }

    @Test("timestamps are whole seconds on both sides of the file")
    func wholeSecondTimestamps() throws {
        var object = try #require(
            try JSONDecoder().decode(JSONValue.self, from: Fixtures.data("export/collection.json"))
                .objectValue
        )
        var items = try #require(object["items"]?.arrayValue)
        var item = try #require(items[0].objectValue)
        item["createdAt"] = .number(Decimal(1_765_200_000.75))
        items[0] = .object(item)
        object["items"] = .array(items)

        let decoded = try CollectionFile.decode(try JSONEncoder().encode(JSONValue.object(object)))
        #expect(decoded.items[0].createdAt == date(1_765_200_000))

        // The export path truncates too, so a `Date()` with sub-second precision
        // cannot put binary-expansion noise into the file.
        let live = try Item.make(
            payload: try StoreFixtures.game1234(),
            status: .notStarted,
            now: date(1_000.9)
        )
        let exported = try CollectionFile(items: [live], exportedAt: date(1_000.9))
        let json = try JSONDecoder().decode(JSONValue.self, from: exported.encoded())
        let first = try #require(json["items"]?.arrayValue?.first)
        #expect(first["createdAt"]?.doubleValue == 1_000)
        #expect(first["modifiedAt"]?.doubleValue == 1_000)
        #expect(exported.items[0].createdAt == date(1_000))
    }

    @Test("a file with no live items is refused")
    func fileWithoutLiveItemsIsRefused() throws {
        var object = try #require(
            try JSONDecoder().decode(JSONValue.self, from: Fixtures.data("export/collection.json"))
                .objectValue
        )
        var items = try #require(object["items"]?.arrayValue)
        for index in items.indices {
            var item = try #require(items[index].objectValue)
            item["deletedAt"] = .number(Decimal(1_765_000_000))
            items[index] = .object(item)
        }
        object["items"] = .array(items)

        #expect(throws: CollectionFileError.empty) {
            _ = try CollectionFile.decode(try JSONEncoder().encode(JSONValue.object(object)))
        }

        var empty = try #require(
            try JSONDecoder().decode(JSONValue.self, from: Fixtures.data("export/collection.json"))
                .objectValue
        )
        empty["items"] = .array([])
        #expect(throws: CollectionFileError.empty) {
            _ = try CollectionFile.decode(try JSONEncoder().encode(JSONValue.object(empty)))
        }
    }

    @Test("an export needs a live item")
    func exportNeedsALiveItem() throws {
        #expect(throws: CollectionFileError.empty) {
            _ = try CollectionFile(items: [], exportedAt: date(1_000))
        }

        let live = try Item.make(
            payload: try StoreFixtures.game1234(),
            status: .notStarted,
            now: date(1_000)
        )
        var tombstone = live
        tombstone.deletedAt = date(2_000)
        #expect(throws: CollectionFileError.empty) {
            _ = try CollectionFile(items: [tombstone], exportedAt: date(3_000))
        }
    }

    // MARK: Replace

    @Test("import matches the contract's replace-after rows exactly")
    func replaceMatchesTheVector() async throws {
        let (database, repository) = try makeStore()
        try await seed(database, "replace-before")
        let file = try CollectionFile.decode(Fixtures.data("export/collection.json"))
        let now = date(1_765_500_000)

        let summary = try await repository.replaceCollection(with: file, now: now)
        #expect(summary.added == 2)
        #expect(summary.replaced == 1)
        #expect(summary.removed == 2)

        let actual = try await repository.storedItems()
        let expected = try fixtureRows("replace-after")
        #expect(actual.count == expected.count)
        let byID = Dictionary(
            actual.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        for want in expected {
            let id = try #require(want["id"]?.stringValue.flatMap(UUID.init(uuidString:)))
            let got = try #require(byID[id], "row \(id) is missing")
            #expect(got.apiId == want["api_id"]?.stringValue)
            #expect(got.category.rawValue == want["category"]?.stringValue)
            #expect(got.status.rawValue == want["status"]?.stringValue)
            #expect(got.createdAt == date(try #require(want["created_at"]?.doubleValue)))
            #expect(got.modifiedAt == date(try #require(want["modified_at"]?.doubleValue)))
            #expect(got.detailState.rawValue == want["detail_state"]?.stringValue)
            #expect(got.payload.raw == want["payload"])
            #expect(got.updatedAt == now)
            #expect(got.deletedAt?.timeIntervalSince1970 == want["deleted_at"]?.doubleValue)
            #expect(got.rev == Int64(try #require(want["rev"]?.intValue)))
            #expect(got.dirty == (want["dirty"]?.intValue == 1))
        }
    }

    @Test("nothing is hard-deleted: a removed row and a file tombstone remain as tombstones")
    func nothingIsHardDeleted() async throws {
        let database = try AppDatabase.inMemory()
        let repository = StoreItemRepository(database: database)
        try await seed(database, "replace-before")
        let file = try CollectionFile.decode(Fixtures.data("export/collection.json"))

        _ = try await repository.replaceCollection(with: file, now: date(1_765_500_000))

        let rowCount = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM item")
        }
        #expect(rowCount == 5)

        // Hades: a file tombstone applied to a live row.
        let hades = try await repository.storedItems().first {
            $0.apiId == "5678" && $0.category == .game
        }
        #expect(hades?.deletedAt != nil)

        // Celeste: absent from the file, so it is tombstoned at import time.
        let celeste = try await repository.storedItems().first {
            $0.apiId == "91011" && $0.category == .game
        }
        #expect(celeste?.deletedAt == date(1_765_500_000))
    }

    @Test("a live file row resurrects a local tombstone and keeps its rev")
    func liveRowResurrects() async throws {
        let (database, repository) = try makeStore()
        try await seed(database, "replace-before")
        let file = try CollectionFile.decode(Fixtures.data("export/collection.json"))

        _ = try await repository.replaceCollection(with: file, now: date(1_765_500_000))

        let dune = try #require(
            try await repository.storedItems().first { $0.apiId == "/works/OL893415W" }
        )
        #expect(dune.deletedAt == nil)
        #expect(dune.rev == 7) // survives from the local tombstone
        #expect(dune.status == .finished) // the file wins
        #expect(dune.modifiedAt == date(1_765_350_000))
    }

    @Test("a second import of the same file changes nothing")
    func secondImportIsANoop() async throws {
        let (database, repository) = try makeStore()
        try await seed(database, "replace-before")
        let file = try CollectionFile.decode(Fixtures.data("export/collection.json"))

        _ = try await repository.replaceCollection(with: file, now: date(1_765_500_000))
        let afterFirst = try await repository.storedItems()

        let second = try await repository.replaceCollection(
            with: file,
            now: date(1_765_600_000)
        )
        #expect(second == ImportSummary(added: 0, replaced: 0, removed: 0))
        #expect(try await repository.storedItems() == afterFirst)
    }

    @Test("export then import into a fresh store reproduces the collection")
    func exportThenImportIntoFreshStore() async throws {
        let (sourceDatabase, source) = try makeStore()
        try await seed(sourceDatabase, "replace-before")
        let file = try CollectionFile.decode(Fixtures.data("export/collection.json"))
        _ = try await source.replaceCollection(with: file, now: date(1_765_500_000))

        let data = try CollectionFile(
            items: try await source.storedItems(),
            exportedAt: date(1_765_700_000)
        ).encoded()

        let (_, target) = try makeStore()
        _ = try await target.replaceCollection(
            with: try CollectionFile.decode(data),
            now: date(1_765_800_000)
        )

        let sourceRows = try await source.storedItems()
        let targetRows = try await target.storedItems()
        #expect(targetRows.filter { $0.deletedAt == nil }.count
            == sourceRows.filter { $0.deletedAt == nil }.count)

        let byID = Dictionary(
            targetRows.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for want in sourceRows {
            let got = try #require(byID[want.id], "row \(want.apiId) is missing")
            #expect(got.status == want.status)
            #expect(got.createdAt == want.createdAt)
            #expect(got.modifiedAt == want.modifiedAt)
            #expect(got.detailState == want.detailState)
            #expect(got.deletedAt == want.deletedAt)
            #expect(got.payload.raw == want.payload.raw)
        }
    }

    @Test("an invalid file leaves every row untouched")
    func invalidFileLeavesRowsUntouched() async throws {
        let (database, repository) = try makeStore()
        try await seed(database, "replace-before")
        let before = try await repository.storedItems()

        #expect(throws: CollectionFileError.self) {
            _ = try CollectionFile.decode(Fixtures.data("export/reject-bad-item.json"))
        }
        #expect(try await repository.storedItems() == before)
    }

    @Test("importing into an empty store inserts the file's rows with rev 0")
    func importIntoEmptyStore() async throws {
        let (_, repository) = try makeStore()
        let file = try CollectionFile.decode(Fixtures.data("export/collection.json"))

        let summary = try await repository.replaceCollection(
            with: file,
            now: date(1_765_500_000)
        )
        #expect(summary == ImportSummary(added: 3, replaced: 0, removed: 0))

        let rows = try await repository.storedItems()
        #expect(rows.count == 4)
        #expect(rows.allSatisfy { $0.rev == 0 && $0.dirty })
        #expect(rows.filter { $0.deletedAt == nil }.count == 3)
    }

    @Test("a local tombstone absent from the file is left untouched")
    func absentTombstoneIsUntouched() async throws {
        let (database, repository) = try makeStore()
        try await seed(database, "replace-before")

        var extra = try Item.make(
            payload: try StoreFixtures.game1029(),
            status: .notStarted,
            now: date(1_000)
        )
        extra.deletedAt = date(2_000)
        extra.updatedAt = date(2_000)
        extra.rev = 9
        extra.dirty = false
        let id = extra.id
        let stored = extra
        try await database.writer.write { db in
            try AppDatabase.insert(stored, in: db)
        }

        let file = try CollectionFile.decode(Fixtures.data("export/collection.json"))
        _ = try await repository.replaceCollection(with: file, now: date(1_765_500_000))

        let row = try #require(try await repository.storedItems().first { $0.id == id })
        #expect(row.deletedAt == date(2_000))
        #expect(row.updatedAt == date(2_000))
        #expect(row.dirty == false)
    }

    @Test("export refuses a row whose id does not match its payload")
    func exportRefusesInconsistentRow() throws {
        var item = try Item.make(
            payload: try StoreFixtures.game1234(),
            status: .notStarted,
            now: date(1_000)
        )
        item.id = UUID()
        let id = item.id

        #expect(throws: CollectionFileError.invalidRow(id, reason: "identity")) {
            _ = try CollectionFile(items: [item])
        }
    }

    @Test("exporting stored rows includes tombstones")
    func exportIncludesTombstones() async throws {
        let (database, repository) = try makeStore()
        try await seed(database, "replace-before")

        let file = try CollectionFile(items: try await repository.storedItems())
        #expect(file.items.count == 4)
        #expect(file.liveItems.count == 3)
        #expect(file.deletedCount == 1)
    }
}
