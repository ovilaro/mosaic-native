import Foundation
import Testing

@testable import MosaicCore

/// What the detail screen needs from a payload, and what a completed load does to
/// it (docs/ios-plan.md §9.6; parity.md rows 12, 13, 17). Networking tests use the
/// process-global `URLProtocol` stub, so they are serialized.
@Suite("Detail loading", .serialized)
struct DetailTests {
    // MARK: What to fetch

    @Test("a search payload asks for its work and its first edition")
    func needsWorkAndEdition() throws {
        let payload = try Self.openLibraryPayload()
        #expect(
            try payload.detailNeeds()
                == .book(workOLID: "OL27513W", editionOLID: "OL47431089M")
        )
    }

    @Test("a Dune payload with no editions asks for its work only")
    func needsWorkOnly() throws {
        #expect(
            try StoreFixtures.dune().detailNeeds()
                == .book(workOLID: "OL893415W", editionOLID: nil)
        )
    }

    @Test("games never need a detail request")
    func gamesNeedNothing() throws {
        #expect(try StoreFixtures.game1234().detailNeeds() == .none)
    }

    @Test("a book with no work or edition key has nothing to fetch, not a failure")
    func bookWithoutKeysNeedsNothing() throws {
        var payload = try StoreFixtures.dune()
        var book = try #require(payload.raw["book"])
        var search = try #require(book["search"])
        search["key"] = .null
        book["search"] = search
        payload.raw["book"] = book
        #expect(try payload.detailNeeds() == .none)
    }

    // MARK: Applying the result

    @Test("applying a detail stores the raw documents and recomputes display")
    func applyingRecomputesDisplay() throws {
        let original = try StoreFixtures.dune()
        let work = try Fixtures.json("api/ol-work.json")
        let edition = try Fixtures.json("api/ol-edition.json")

        let updated = try original.applying(BookDetail(work: work, edition: edition))

        // Documents are stored verbatim: unknown fields survive for future versions.
        #expect(updated.raw["book"]?["work"]?["key"] == .string("/works/OL27448W"))
        #expect(updated.raw["book"]?["work"]?["type"]?["key"] == .string("/type/work"))
        #expect(updated.raw["book"]?["edition"]?["full_title"] != nil)

        #expect(updated.apiId == original.apiId)
        #expect(updated.category == .book)
        #expect(updated.display.name == "Dune")
        #expect(updated.display.summary == "An epic high-fantasy novel.")
        #expect(
            updated.display.storyInfo.map(\.label)
                == ["Opening", "First sentence", "Subjects"]
        )
        #expect(
            updated.display.itemInfo
                == [
                    LabeledValue(label: "Publishers", value: "Editorial Vicens Vives"),
                    LabeledValue(label: "Translator", value: "Francesc Parcerisas Vazquez"),
                    LabeledValue(label: "Format", value: "hardcover"),
                    LabeledValue(label: "Original title", value: "Dune"),
                    LabeledValue(label: "First publication", value: "1965"),
                    LabeledValue(label: "Pages", value: "412"),
                ]
        )

        // The input is a value: detail arrival never mutates the row in place.
        #expect(original.display.summary == nil)
        #expect(original.raw["book"]?["work"] == .null)
    }

    @Test("applying a detail keeps unknown fields in the search document")
    func applyingKeepsSearchFieldsVerbatim() throws {
        var payload = try Self.openLibraryPayload()
        var book = try #require(payload.raw["book"])
        var search = try #require(book["search"])
        search["future_field"] = .string("kept")
        book["search"] = search
        payload.raw["book"] = book

        let updated = try payload.applying(
            BookDetail(work: try Fixtures.json("api/ol-work.json"))
        )

        #expect(updated.raw["book"]?["search"]?["future_field"] == .string("kept"))
        #expect(updated.raw["book"]?["edition"] == .null)
    }

    @Test("a game payload rejects a book detail")
    func applyingToAGameFails() throws {
        let game = try StoreFixtures.game1234()
        #expect(throws: PayloadError.malformedEnvelope("book")) {
            try game.applying(BookDetail(work: JSONValue.object([:])))
        }
    }

    // MARK: The Open Library service

    @Test("work and edition requests start before either is awaited")
    func concurrentFetches() async throws {
        let work = try Fixtures.data("api/ol-work.json")
        let edition = try Fixtures.data("api/ol-edition.json")
        let started = LockedCounter()
        let overlapped = LockedFlag()

        StubURLProtocol.install { request in
            let path = CapturedRequest(request).path
            let count = started.increment("start")
            if count == 1 {
                // If the second request is sequential it cannot start until this
                // handler returns; a concurrent implementation sees it within the
                // wait window.
                var waited = 0
                while started.value("start") < 2 && waited < 1_000 {
                    try await Task.sleep(for: .milliseconds(5))
                    waited += 5
                }
                if started.value("start") == 2 { overlapped.set() }
            }
            return .init(body: path == "/works/OL27448W.json" ? work : edition)
        }
        defer { StubURLProtocol.reset() }

        let detail = try await Self.makeService().fetchDetails(
            workOLID: "OL27448W",
            editionOLID: "OL47431089M"
        )

        #expect(overlapped.isSet)
        #expect(detail.work?["key"] == .string("/works/OL27448W"))
        #expect(detail.edition?["key"] == .string("/books/OL47431089M"))
    }

    @Test("one failed document fails the whole load")
    func partialFailureFailsTheLoad() async throws {
        StubURLProtocol.install { request in
            let path = CapturedRequest(request).path
            if path == "/works/OL27448W.json" {
                return .init(status: 404, json: "{}")
            }
            return .init(body: try Fixtures.data("api/ol-edition.json"))
        }
        defer { StubURLProtocol.reset() }

        do {
            _ = try await Self.makeService().fetchDetails(
                workOLID: "OL27448W",
                editionOLID: "OL47431089M"
            )
            Issue.record("A failed work response was reported as a complete detail")
        } catch let error as APIError {
            #expect(error == .httpStatus(404))
        }
    }

    @Test("no OLIDs make no request")
    func noOLIDsMakesNoRequest() async throws {
        let counter = LockedCounter()
        StubURLProtocol.install { _ in
            counter.increment("requests")
            return .init(json: "{}")
        }
        defer { StubURLProtocol.reset() }

        let detail = try await Self.makeService().fetchDetails(
            workOLID: nil,
            editionOLID: nil
        )

        #expect(detail == BookDetail())
        #expect(counter.value("requests") == 0)
    }

    // MARK: Helpers

    private static func makeService() -> OpenLibraryDetailService {
        let http = HTTPClient(session: StubURLProtocol.session())
        let client = OpenLibraryClient(
            http: http,
            userAgent: "Mosaic/1.0 (test@example.com)",
            limiter: RateLimiter(interval: 0)
        )
        return OpenLibraryDetailService(client: client)
    }

    /// The first `ol-search` hit wrapped as a stored payload, exactly as search
    /// would have created it.
    private static func openLibraryPayload() throws -> ItemPayload {
        let search = try #require(
            Fixtures.json("api/ol-search.json")["docs"]?.arrayValue?.first
        )
        var payload = ItemPayload(
            raw: .object([
                "schemaVersion": .number(1),
                "category": .string("book"),
                "apiId": .string("/works/OL27513W"),
                "game": .null,
                "book": .object([
                    "search": search,
                    "work": .null,
                    "edition": .null,
                ]),
            ])
        )
        try payload.setDisplay(try DisplayDerivation.payload(payload))
        return payload
    }
}
