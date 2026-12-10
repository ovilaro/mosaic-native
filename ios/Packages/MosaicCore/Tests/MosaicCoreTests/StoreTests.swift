import Foundation
import GRDB
import Testing

@testable import MosaicCore

@Suite("Store")
struct StoreTests {
    private func makeStore() throws -> (AppDatabase, StoreItemRepository) {
        let database = try AppDatabase.inMemory()
        return (database, StoreItemRepository(database: database))
    }

    private func date(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: seconds)
    }

    private func scalar(_ database: AppDatabase, _ sql: String) async throws -> Int? {
        try await database.writer.read { db in
            try Int.fetchOne(db, sql: sql)
        }
    }

    // MARK: Insert and upsert

    @Test("add stores a deterministic row with rev 0 and dirty")
    func addStoresRow() async throws {
        let (_, repository) = try makeStore()
        let item = try await repository.add(
            try StoreFixtures.game1234(),
            status: .notStarted,
            now: date(1_000)
        )

        #expect(item.id == ItemID.make(category: .game, apiId: "1234"))
        #expect(item.rev == 0)
        #expect(item.dirty)
        #expect(item.category == .game)
        #expect(item.status == .notStarted)
        #expect(item.detailState == .complete)
        #expect(item.createdAt == date(1_000))
        #expect(item.modifiedAt == date(1_000))
        #expect(item.updatedAt == date(1_000))
        #expect(item.display.name == "Cyberpunk 2077")

        let stored = try await repository.item(id: item.id)
        #expect(stored == item)
    }

    @Test("adding the same item twice updates one row and keeps created_at")
    func addIsIdempotent() async throws {
        let (database, repository) = try makeStore()
        let first = try await repository.add(
            try StoreFixtures.game1234(),
            status: .notStarted,
            now: date(1_000)
        )
        let second = try await repository.add(
            try StoreFixtures.game1234(),
            status: .finished,
            now: date(2_000)
        )

        #expect(second.id == first.id)
        #expect(second.createdAt == date(1_000))
        #expect(second.modifiedAt == date(2_000))
        #expect(second.updatedAt == date(2_000))
        #expect(second.status == .finished)
        #expect(second.dirty)
        #expect(try await scalar(database, "SELECT COUNT(*) FROM item") == 1)
    }

    @Test("add recomputes display from the raw payload")
    func addRecomputesDisplay() async throws {
        let (_, repository) = try makeStore()
        var payload = try StoreFixtures.game1234()
        var raw = payload.raw
        var display = try #require(raw["display"])
        display["name"] = .string("Stale name")
        raw["display"] = display
        payload = ItemPayload(raw: raw)

        let item = try await repository.add(payload, status: .notStarted, now: date(1_000))
        #expect(item.display.name == "Cyberpunk 2077")
    }

    @Test("the partial unique index rejects a second live row")
    func uniqueIndexRejectsDuplicate() async throws {
        let (database, repository) = try makeStore()
        _ = try await repository.add(
            try StoreFixtures.game1234(),
            status: .notStarted,
            now: date(1_000)
        )

        do {
            try await database.writer.write { db in
                try db.execute(
                    sql: """
                        INSERT INTO item
                            (id, api_id, category, status, created_at, modified_at,
                             detail_state, payload, updated_at, deleted_at, rev, dirty)
                        VALUES
                            (:id, '1234', 'game', 'notStarted', 1, 1,
                             'complete', '{}', 1, NULL, 0, 1)
                        """,
                    arguments: ["id": UUID().uuidString]
                )
            }
            Issue.record("A duplicate live (category, api_id) row was accepted")
        } catch let error as DatabaseError {
            // Expected: item_api_unique is partial on deleted_at IS NULL.
            #expect(error.extendedResultCode == .SQLITE_CONSTRAINT_UNIQUE)
        }
    }

    @Test("a corrupt row is skipped by buckets and typed by id")
    func corruptRow() async throws {
        let (database, repository) = try makeStore()
        let id = UUID()
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO item
                        (id, api_id, category, status, created_at, modified_at,
                         detail_state, payload, updated_at, deleted_at, rev, dirty)
                    VALUES
                        (:id, 'broken', 'game', 'notStarted', 1, 1,
                         'complete', 'not json', 1, NULL, 0, 1)
                    """,
                arguments: ["id": id.uuidString]
            )
        }

        #expect(try await repository.items(
            status: .notStarted,
            categories: Set(ItemCategory.allCases),
            order: .addedAsc
        ).isEmpty)
        // The added-set reads only the two indexable columns, so it still sees the
        // row even though its payload cannot be rendered.
        #expect(try await repository.addedApiIds() == [ApiRef(category: .game, apiId: "broken")])

        do {
            _ = try await repository.item(id: id)
            Issue.record("A corrupt row was returned as an item")
        } catch let error as StoreError {
            #expect(error == .corruptRow(id.uuidString))
        }

        // Export is strict: it must not silently drop the row.
        do {
            _ = try await repository.allItems(order: .addedAsc)
            Issue.record("Export skipped a corrupt row")
        } catch let error as StoreError {
            #expect(error == .corruptRow(id.uuidString))
        }
    }

    @Test("a payload without an apiId is refused, and every stored item has one")
    func apiIdIsRequired() async throws {
        let (database, repository) = try makeStore()
        _ = try await repository.add(
            try StoreFixtures.game1234(),
            status: .notStarted,
            now: date(1_000)
        )

        var raw = try StoreFixtures.game1029().raw
        raw["apiId"] = .string("")
        do {
            _ = try await repository.add(
                ItemPayload(raw: raw),
                status: .notStarted,
                now: date(2_000)
            )
            Issue.record("An item with an empty apiId was stored")
        } catch let error as PayloadError {
            #expect(error == .malformedEnvelope("category/apiId"))
        }

        let stored = try await repository.allItems(order: .addedAsc)
        #expect(stored.allSatisfy { !$0.apiId.isEmpty })
        #expect(try await scalar(database, "SELECT COUNT(*) FROM item") == 1)
    }

    // MARK: Updates, deletes, resurrection

    @Test("setStatus and touch move modified_at but not created_at")
    func statusAndTouch() async throws {
        let (_, repository) = try makeStore()
        let item = try await repository.add(
            try StoreFixtures.game1234(),
            status: .notStarted,
            now: date(1_000)
        )

        try await repository.setStatus(id: item.id, to: .inProgress, now: date(2_000))
        var updated = try #require(try await repository.item(id: item.id))
        #expect(updated.status == .inProgress)
        #expect(updated.createdAt == date(1_000))
        #expect(updated.modifiedAt == date(2_000))
        #expect(updated.updatedAt == date(2_000))
        #expect(updated.dirty)

        try await repository.touch(id: item.id, now: date(3_000))
        updated = try #require(try await repository.item(id: item.id))
        #expect(updated.status == .inProgress)
        #expect(updated.modifiedAt == date(3_000))
        #expect(updated.updatedAt == date(3_000))
    }

    @Test("detail arrival replaces the payload and state")
    func detailArrival() async throws {
        let (_, repository) = try makeStore()
        let item = try await repository.add(
            try StoreFixtures.dune(),
            status: .notStarted,
            now: date(1_000)
        )
        #expect(item.detailState == .pending)

        try await repository.updateDetail(
            id: item.id,
            payload: try StoreFixtures.dune(),
            state: .complete,
            now: date(2_000)
        )

        let updated = try #require(try await repository.item(id: item.id))
        #expect(updated.detailState == .complete)
        #expect(updated.modifiedAt == date(2_000))
        #expect(updated.display.name == "Dune")

        do {
            try await repository.updateDetail(
                id: item.id,
                payload: try StoreFixtures.game1234(),
                state: .complete,
                now: date(3_000)
            )
            Issue.record("A payload for another item was accepted")
        } catch let error as StoreError {
            #expect(error == .identityMismatch(item.id))
        }
    }

    @Test("a failed detail fetch changes detail_state without moving modified_at")
    func failedDetailKeepsModifiedDate() async throws {
        let (_, repository) = try makeStore()
        let item = try await repository.add(
            try StoreFixtures.dune(),
            status: .notStarted,
            now: date(1_000)
        )

        try await repository.setDetailState(id: item.id, state: .failed, now: date(2_000))

        let updated = try #require(try await repository.item(id: item.id))
        #expect(updated.detailState == .failed)
        // The user-facing date did not move: only a real content change does.
        #expect(updated.modifiedAt == date(1_000))
        #expect(updated.updatedAt == date(2_000))
        #expect(updated.dirty)
    }

    @Test("soft delete hides the row; re-adding resurrects the same row")
    func deleteAndResurrect() async throws {
        let (database, repository) = try makeStore()
        let item = try await repository.add(
            try StoreFixtures.game1234(),
            status: .notStarted,
            now: date(1_000)
        )

        try await repository.delete(id: item.id, now: date(2_000))
        #expect(try await repository.item(id: item.id) == nil)
        #expect(try await repository.allItems(order: .addedAsc).isEmpty)
        #expect(try await scalar(database, "SELECT COUNT(*) FROM item") == 1)
        #expect(try await scalar(database, "SELECT COUNT(*) FROM item WHERE deleted_at IS NULL") == 0)

        // Deleting twice is a no-op, not an error.
        try await repository.delete(id: item.id, now: date(2_500))

        let resurrected = try await repository.add(
            try StoreFixtures.game1234(),
            status: .inProgress,
            now: date(3_000)
        )
        #expect(resurrected.id == item.id)
        #expect(resurrected.deletedAt == nil)
        #expect(resurrected.status == .inProgress)
        #expect(resurrected.createdAt == date(1_000))
        #expect(resurrected.rev == 0)
        #expect(resurrected.detailState == .complete) // games arrive complete
        #expect(try await scalar(database, "SELECT COUNT(*) FROM item") == 1)
        #expect(try await repository.allItems(order: .addedAsc).count == 1)
    }

    @Test("re-adding a deleted book goes back to pending so its details are fetched again")
    func bookResurrectionRefetchesDetail() async throws {
        let (_, repository) = try makeStore()
        // `dune()` is the search payload (no work/edition); `duneDetail()` is what the
        // detail request stores for the same item.
        let searchStub = try StoreFixtures.dune()
        let full = try StoreFixtures.duneDetail()

        let added = try await repository.add(
            searchStub,
            status: .finished,
            now: date(1_000)
        )
        #expect(added.detailState == .pending)
        #expect(added.payload.raw["book"]?["work"] == .null)

        try await repository.updateDetail(
            id: added.id,
            payload: full,
            state: .complete,
            now: date(2_000)
        )
        try await repository.delete(id: added.id, now: date(3_000))

        let resurrected = try await repository.add(
            searchStub,
            status: .notStarted,
            now: date(4_000)
        )
        #expect(resurrected.id == added.id)
        #expect(resurrected.deletedAt == nil)
        // A stale `.complete` would skip the refetch and lose the details forever.
        #expect(resurrected.detailState == .pending)
        #expect(resurrected.payload.raw["book"]?["work"] == .null)

        try await repository.updateDetail(
            id: added.id,
            payload: full,
            state: .complete,
            now: date(5_000)
        )
        let refetched = try #require(try await repository.item(id: added.id))
        #expect(refetched.detailState == .complete)
        #expect(refetched.payload.raw["book"]?["work"] != .null)
    }

    @Test("deleting an unknown id is a typed error")
    func deleteUnknown() async throws {
        let (_, repository) = try makeStore()
        let id = UUID()
        do {
            try await repository.delete(id: id, now: date(1_000))
            Issue.record("Deleting an unknown id did not throw")
        } catch let error as StoreError {
            #expect(error == .notFound(id))
        }
    }

    @Test("deleteAll tombstones every live row in one write")
    func deleteAll() async throws {
        let (database, repository) = try makeStore()
        let first = try await repository.add(
            try StoreFixtures.game1234(),
            status: .notStarted,
            now: date(1_000)
        )
        _ = try await repository.add(
            try StoreFixtures.game1029(),
            status: .notStarted,
            now: date(1_100)
        )
        _ = try await repository.add(
            try StoreFixtures.dune(),
            status: .finished,
            now: date(1_200)
        )
        try await repository.delete(id: first.id, now: date(1_300))

        let tombstoned = try await repository.deleteAll(now: date(2_000))
        #expect(tombstoned == 2)
        #expect(try await repository.allItems(order: .addedAsc).isEmpty)
        #expect(try await scalar(database, "SELECT COUNT(*) FROM item WHERE deleted_at IS NOT NULL") == 3)
        #expect(try await scalar(database, "SELECT COUNT(*) FROM item WHERE dirty = 1") == 3)
    }

    @Test("a staged conflict is counted and blocks deleteAll")
    func conflictsBlockDeleteAll() async throws {
        let (database, repository) = try makeStore()
        let item = try await repository.add(
            try StoreFixtures.game1234(),
            status: .notStarted,
            now: date(1_000)
        )
        #expect(try await repository.pendingConflictCount() == 0)

        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO sync_conflict (item_id, remote, remote_rev, detected_at)
                    VALUES (?, '{}', 2, 1)
                    """,
                arguments: [item.id.uuidString]
            )
        }
        #expect(try await repository.pendingConflictCount() == 1)

        do {
            _ = try await repository.deleteAll(now: date(2_000))
            Issue.record("deleteAll ran while a conflict was pending")
        } catch let error as StoreError {
            #expect(error == .conflictsPending(1))
        }
        #expect(try await scalar(database, "SELECT COUNT(*) FROM item WHERE deleted_at IS NULL") == 1)
    }

    @Test("deleting one item is allowed while its conflict is staged")
    func deleteSingleWhileConflictPending() async throws {
        let (database, repository) = try makeStore()
        let item = try await repository.add(
            try StoreFixtures.game1234(),
            status: .notStarted,
            now: date(1_000)
        )

        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO sync_conflict (item_id, remote, remote_rev, detected_at)
                    VALUES (?, '{}', 2, 1)
                    """,
                arguments: [item.id.uuidString]
            )
        }

        try await repository.delete(id: item.id, now: date(2_000))
        #expect(try await repository.item(id: item.id) == nil)
        // The decision is not discarded: the sync layer applies it afterwards.
        #expect(try await repository.pendingConflictCount() == 1)
        #expect(try await scalar(database, "SELECT COUNT(*) FROM item WHERE deleted_at IS NOT NULL") == 1)
    }

    // MARK: Queries

    @Test("all four sort orders are stable")
    func sortOrders() async throws {
        let (_, repository) = try makeStore()
        let payloads = [
            try StoreFixtures.game1234(),
            try StoreFixtures.game1029(),
            try StoreFixtures.dune(),
            try StoreFixtures.lordOfTheRings(),
        ]
        var added: [Item] = []
        for (index, payload) in payloads.enumerated() {
            added.append(try await repository.add(
                payload,
                status: .notStarted,
                now: date(TimeInterval(100 * (index + 1)))
            ))
        }

        // Move two modified dates: A -> 500, C -> 700.
        try await repository.touch(id: added[0].id, now: date(500))
        try await repository.touch(id: added[2].id, now: date(700))

        let addedAsc = try await repository.allItems(order: .addedAsc).map(\.id)
        #expect(addedAsc == added.map(\.id))

        let addedDesc = try await repository.allItems(order: .addedDesc).map(\.id)
        #expect(addedDesc == added.reversed().map(\.id))

        let modifiedAsc = try await repository.allItems(order: .modifiedAsc).map(\.id)
        #expect(modifiedAsc == [added[1].id, added[3].id, added[0].id, added[2].id])

        let modifiedDesc = try await repository.allItems(order: .modifiedDesc).map(\.id)
        #expect(modifiedDesc == [added[2].id, added[0].id, added[3].id, added[1].id])
    }

    @Test("bucket queries filter status and category in SQL")
    func bucketFiltering() async throws {
        let (_, repository) = try makeStore()
        _ = try await repository.add(
            try StoreFixtures.game1234(),
            status: .notStarted,
            now: date(1_000)
        )
        _ = try await repository.add(
            try StoreFixtures.game1029(),
            status: .notStarted,
            now: date(1_100)
        )
        _ = try await repository.add(
            try StoreFixtures.dune(),
            status: .notStarted,
            now: date(1_200)
        )
        _ = try await repository.add(
            try StoreFixtures.lordOfTheRings(),
            status: .finished,
            now: date(1_300)
        )

        let games = try await repository.items(
            status: .notStarted,
            categories: [.game],
            order: .addedAsc
        )
        #expect(games.map(\.apiId) == ["1234", "1029"])

        let books = try await repository.items(
            status: .notStarted,
            categories: [.book],
            order: .addedAsc
        )
        #expect(books.map(\.apiId) == ["/works/OL893415W"])

        let none = try await repository.items(
            status: .notStarted,
            categories: [],
            order: .addedAsc
        )
        #expect(none.isEmpty)

        let both = try await repository.items(
            status: .notStarted,
            categories: Set(ItemCategory.allCases),
            order: .addedAsc
        )
        #expect(both.count == 3)
    }

    @Test("the added set is one bulk query and excludes tombstones")
    func addedSet() async throws {
        let (_, repository) = try makeStore()
        let game = try await repository.add(
            try StoreFixtures.game1234(),
            status: .notStarted,
            now: date(1_000)
        )
        _ = try await repository.add(
            try StoreFixtures.dune(),
            status: .notStarted,
            now: date(1_100)
        )

        var added = try await repository.addedApiIds()
        #expect(added == [
            ApiRef(category: .game, apiId: "1234"),
            ApiRef(category: .book, apiId: "/works/OL893415W"),
        ])

        try await repository.delete(id: game.id, now: date(2_000))
        added = try await repository.addedApiIds()
        #expect(added == [ApiRef(category: .book, apiId: "/works/OL893415W")])
    }

    // MARK: Observation

    @Test("observation emits the bucket and follows writes")
    func observationIsLive() async throws {
        let (_, repository) = try makeStore()
        let first = try await repository.add(
            try StoreFixtures.game1234(),
            status: .notStarted,
            now: date(1_000)
        )

        let stream = repository.observe(
            status: .notStarted,
            categories: Set(ItemCategory.allCases),
            order: .addedAsc
        )
        let (firstValueSeen, firstValueContinuation) = AsyncStream<Void>.makeStream()

        let collector = Task { () throws -> [[Item]] in
            var seen: [[Item]] = []
            for try await items in stream {
                seen.append(items)
                if seen.count == 1 {
                    firstValueContinuation.yield()
                }
                if items.count >= 2 { break }
            }
            return seen
        }

        // Wait until the initial value has been consumed before writing, so the
        // newest-value buffering policy cannot skip it.
        var iterator = firstValueSeen.makeAsyncIterator()
        _ = await iterator.next()

        _ = try await repository.add(
            try StoreFixtures.game1029(),
            status: .notStarted,
            now: date(1_100)
        )

        let seen = try await withThrowingTaskGroup(of: [[Item]].self) { group in
            group.addTask { try await collector.value }
            group.addTask {
                try await Task.sleep(for: .seconds(5))
                throw ObservationTimeout()
            }
            guard let result = try await group.next() else {
                throw ObservationTimeout()
            }
            group.cancelAll()
            return result
        }

        #expect(seen.first?.map(\.id) == [first.id])
        #expect(seen.last?.count == 2)
        #expect(seen.last?.map(\.apiId) == ["1234", "1029"])
    }
}

private struct ObservationTimeout: Error {}
