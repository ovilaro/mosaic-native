import Foundation
import Testing

@testable import MosaicCore

private struct TestTimeout: Error {}

private actor Barrier {
    private var arrivals = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        arrivals += 1
        guard arrivals >= 2 else {
            await withCheckedContinuation { waiters.append($0) }
            return
        }
        waiters.forEach { $0.resume() }
        waiters.removeAll()
    }
}

private actor StartSignal {
    private var started = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func signal() {
        started = true
        waiters.forEach { $0.resume() }
        waiters.removeAll()
    }

    func wait() async {
        guard !started else { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}

private actor PageRecorder {
    private(set) var pages: [Int] = []

    func record(_ page: Int) {
        pages.append(page)
    }
}

private struct StubGames: GameSearching {
    var hits: [IGDBGameHit] = []
    var error: APIError?
    var delays: [String: Duration] = [:]
    var barrier: Barrier?
    var pages: PageRecorder?
    var start: StartSignal?

    func searchGames(query: String, page: Int) async throws -> [IGDBGameHit] {
        await start?.signal()
        await pages?.record(page)
        if let barrier { await barrier.wait() }
        if let delay = delays[query] {
            try await Task.sleep(for: delay)
        }
        if let error { throw error }
        return hits
    }
}

private struct StubBooks: BookSearching {
    var hits: [OpenLibraryBookHit] = []
    var error: APIError?
    var delays: [String: Duration] = [:]
    var barrier: Barrier?
    var pages: PageRecorder?

    func searchBooks(query: String, page: Int) async throws -> [OpenLibraryBookHit] {
        await pages?.record(page)
        if let barrier { await barrier.wait() }
        if let delay = delays[query] {
            try await Task.sleep(for: delay)
        }
        if let error { throw error }
        return hits
    }
}

private enum SearchFixtures {
    static func games() throws -> [IGDBGameHit] {
        guard let raw = try Fixtures.json("api/igdb-games.json").arrayValue else {
            throw TestTimeout()
        }
        return raw.compactMap { element in
            guard let game = try? element.decoded(IgdbGame.self) else { return nil }
            return IGDBGameHit(game: game, raw: element)
        }
    }

    static func books() throws -> [OpenLibraryBookHit] {
        let raw = try Fixtures.json("api/ol-search.json")
        return (raw["docs"]?.arrayValue ?? []).compactMap { element in
            guard let doc = try? element.decoded(OpenLibrarySearchDoc.self) else { return nil }
            return OpenLibraryBookHit(doc: doc, raw: element)
        }
    }
}

@Suite("Search service")
struct SearchServiceTests {
    @Test("both sources run and results interleave game, book, game, book")
    func interleavesSources() async throws {
        let games = Array(try SearchFixtures.games().prefix(2))
        let books = Array(try SearchFixtures.books().prefix(2))
        let service = SearchService(
            games: StubGames(hits: games),
            books: StubBooks(hits: books)
        )

        let response = try await service.search(query: "  Dune  ")

        #expect(response.query == "Dune")
        #expect(response.results.map(\.category) == [.game, .book, .game, .book])
        #expect(response.results.map(\.apiId) == [
            String(try #require(games[0].game.id)),
            try #require(books[0].doc.key),
            String(try #require(games[1].game.id)),
            try #require(books[1].doc.key),
        ])
        #expect(response.states[.game] == .ok(count: 2))
        #expect(response.states[.book] == .ok(count: 2))
        #expect(response.isLatest)

        for result in response.results {
            #expect((try? result.payload.validate()) != nil)
            #expect(result.display.name.isEmpty == false)
        }

        let latest = await service.latest
        #expect(latest == response)
    }

    @Test("duplicate api ids are removed without reordering")
    func deduplicates() async throws {
        let game = try #require(try SearchFixtures.games().first)
        let book = try #require(try SearchFixtures.books().first)

        let service = SearchService(
            games: StubGames(hits: [game, game]),
            books: StubBooks(hits: [book])
        )
        let response = try await service.search(query: "x")

        #expect(response.results.map(\.category) == [.game, .book])
        #expect(response.results.count == 2)
    }

    @Test("one failed source keeps the other source's results")
    func partialFailure() async throws {
        let book = try #require(try SearchFixtures.books().first)
        let service = SearchService(
            games: StubGames(error: .httpStatus(500)),
            books: StubBooks(hits: [book])
        )

        let response = try await service.search(query: "x")

        #expect(response.states[.game] == .failed(.httpStatus(500)))
        #expect(response.states[.book] == .ok(count: 1))
        #expect(response.results.map(\.category) == [.book])
    }

    @Test("a source returning only unusable hits reports failure, not an empty success")
    func unusableHits() async throws {
        let keyless = OpenLibraryBookHit(
            doc: OpenLibrarySearchDoc(title: "no key"),
            raw: .object([:])
        )
        let service = SearchService(
            games: StubGames(),
            books: StubBooks(hits: [keyless])
        )

        let response = try await service.search(query: "x")

        #expect(response.states[.book] == .failed(.decoding("openlibrary: no usable results")))
        #expect(response.states[.game] == .ok(count: 0))
        #expect(response.results.isEmpty)
    }

    @Test("the fan-out is concurrent, not sequential")
    func concurrentFanOut() async throws {
        let barrier = Barrier()
        let service = SearchService(
            games: StubGames(barrier: barrier),
            books: StubBooks(barrier: barrier)
        )

        // If the service awaited IGDB before starting Open Library, the two stubs
        // could never meet at the barrier and this would time out.
        let response = try await withThrowingTaskGroup(of: SearchResponse.self) { group in
            group.addTask { try await service.search(query: "both") }
            group.addTask {
                try await Task.sleep(for: .seconds(5))
                throw TestTimeout()
            }
            guard let first = try await group.next() else { throw TestTimeout() }
            group.cancelAll()
            return first
        }

        #expect(response.states[.game] == .ok(count: 0))
        #expect(response.states[.book] == .ok(count: 0))
    }

    @Test("paging reaches both sources")
    func paging() async throws {
        let gamePages = PageRecorder()
        let bookPages = PageRecorder()
        let service = SearchService(
            games: StubGames(pages: gamePages),
            books: StubBooks(pages: bookPages)
        )

        _ = try await service.search(query: "x", page: 2)

        #expect(await gamePages.pages == [2])
        #expect(await bookPages.pages == [2])
    }

    @Test("a scope queries only the requested source and reports the other idle")
    func sourceScope() async throws {
        let gamePages = PageRecorder()
        let bookPages = PageRecorder()
        let book = try #require(try SearchFixtures.books().first)
        let service = SearchService(
            games: StubGames(pages: gamePages),
            books: StubBooks(hits: [book], pages: bookPages)
        )

        let response = try await service.search(query: "x", sources: .books)

        #expect(await gamePages.pages.isEmpty)
        #expect(await bookPages.pages == [0])
        #expect(response.states[.game] == .idle)
        #expect(response.states[.book] == .ok(count: 1))
        #expect(response.results.map(\.category) == [.book])
    }

    @Test("an out-of-order completion cannot overwrite the newer query")
    func newestWins() async throws {
        let game = try #require(try SearchFixtures.games().first)
        let started = StartSignal()
        let service = SearchService(
            games: StubGames(
                hits: [game],
                delays: ["old": .milliseconds(150), "new": .milliseconds(10)],
                start: started
            ),
            books: StubBooks(delays: ["old": .milliseconds(150), "new": .milliseconds(10)])
        )

        let oldTask = Task { try await service.search(query: "old") }
        await started.wait() // the older query owns generation 1
        let newTask = Task { try await service.search(query: "new") }

        let old = try await oldTask.value
        let new = try await newTask.value

        #expect(old.isLatest == false)
        #expect(new.isLatest == true)
        #expect(new.query == "new")

        let latest = await service.latest
        #expect(latest?.query == "new")
        #expect(latest?.results.map(\.apiId) == [String(try #require(game.game.id))])
    }

    @Test("cancellation throws and publishes nothing")
    func cancellation() async throws {
        let game = try #require(try SearchFixtures.games().first)
        let service = SearchService(
            games: StubGames(hits: [game], delays: ["slow": .seconds(2)]),
            books: StubBooks()
        )

        let task = Task { try await service.search(query: "slow") }
        try await Task.sleep(for: .milliseconds(50))
        task.cancel()

        do {
            _ = try await task.value
            Issue.record("A cancelled search returned a response")
        } catch is CancellationError {
            // Expected.
        }

        let latest = await service.latest
        #expect(latest == nil)
    }

    @Test("an empty query returns idle states without calling either source")
    func emptyQuery() async throws {
        let gamePages = PageRecorder()
        let bookPages = PageRecorder()
        let service = SearchService(
            games: StubGames(pages: gamePages),
            books: StubBooks(pages: bookPages)
        )

        let response = try await service.search(query: "   ")

        #expect(response.states[.game] == .idle)
        #expect(response.states[.book] == .idle)
        #expect(response.results.isEmpty)
        #expect(response.isLatest)
        #expect(await gamePages.pages.isEmpty)
        #expect(await bookPages.pages.isEmpty)
    }
}
