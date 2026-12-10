import Foundation
import Testing

@testable import MosaicCore

/// One suite, serialized: the `URLProtocol` stub is process-global, so IGDB and
/// Open Library tests must never overlap. Search service tests use injected
/// sources and run in their own suite.
@Suite("Networking clients", .serialized)
struct NetworkingClientTests {
    private let credentials = IGDBCredentials(clientID: "cid", clientSecret: "secret")
    private let userAgent = "Mosaic/1.0 (test@example.com)"

    private func makeHTTP() -> HTTPClient {
        HTTPClient(session: StubURLProtocol.session())
    }

    private func makeIGDBClient(
        http: HTTPClient,
        now: @escaping @Sendable () -> Date = Date.init
    ) -> IGDBClient {
        IGDBClient(
            http: http,
            credentials: credentials,
            tokens: IGDBTokenProvider(http: http, credentials: credentials, now: now),
            limiter: RateLimiter(interval: 0)
        )
    }

    private func makeOpenLibraryClient() -> OpenLibraryClient {
        OpenLibraryClient(
            http: makeHTTP(),
            userAgent: userAgent,
            limiter: RateLimiter(interval: 0)
        )
    }

    private func gamesJSON() throws -> Data {
        try Fixtures.data("api/igdb-games.json")
    }

    // MARK: Transport baseline

    @Test("the shared session enforces the contract's 10 s timeout")
    func sessionTimeout() {
        let configuration = HTTPClient.makeSession().configuration
        #expect(configuration.timeoutIntervalForRequest == 10)
        #expect(configuration.timeoutIntervalForResource == 10)
    }

    @Test("the image loader returns bytes and downsamples only real images")
    func imageLoader() async throws {
        let captured = LockedRequests()
        let bytes = Data([0xFF, 0xD8, 0xFF, 0xD9])

        StubURLProtocol.install { request in
            captured.append(CapturedRequest(request))
            return .init(
                headers: ["Content-Type": "image/jpeg"],
                body: bytes
            )
        }
        defer { StubURLProtocol.reset() }

        let loader = ImageLoader(http: makeHTTP())
        let url = try #require(URL(string: "https://images.example.com/cover.jpg"))
        let data = try await loader.data(for: url)

        #expect(data == bytes)
        #expect(captured.all.first?.method == "GET")
        #expect(captured.all.first?.path == "/cover.jpg")
        #expect(ImageLoader.downsample(Data("not an image".utf8), maxPixelSize: 64) == nil)
        #expect(ImageLoader.downsample(bytes, maxPixelSize: 0) == nil)
    }

    // MARK: IGDB escaping (test 8)

    @Test("APICalypse escaping follows the contract")
    func escaping() throws {
        #expect(IGDBQuery.escapedTerm("Gravity Rush \"") == "Gravity Rush \\\"")
        #expect(IGDBQuery.escapedTerm("a\\b") == "a\\\\b")
        #expect(IGDBQuery.escapedTerm("line\nbreak\r") == "linebreak")
        #expect(IGDBQuery.escapedTerm(" \n ") == nil)

        let body = try #require(IGDBQuery.gamesBody(term: "Doom", offset: 100))
        #expect(body.contains("search \"Doom\";"))
        #expect(body.contains("fields name, cover.url"))
        #expect(body.contains("limit 50;"))
        #expect(body.contains("offset 100;"))
    }

    @Test("an empty IGDB term returns no results without a request")
    func emptyIGDBTermMakesNoRequest() async throws {
        let counter = LockedCounter()
        StubURLProtocol.install { _ in
            counter.increment("requests")
            return .init(json: "[]")
        }
        defer { StubURLProtocol.reset() }

        let hits = try await makeIGDBClient(http: makeHTTP()).searchGames(query: "\n\r ", page: 0)
        #expect(hits.isEmpty)
        #expect(counter.value("requests") == 0)
    }

    @Test("a response whose entries are all unusable is a decoding failure")
    func unusableIGDBEntries() async throws {
        StubURLProtocol.install { request in
            if CapturedRequest(request).path == "/oauth2/token" {
                return .init(json: #"{"access_token":"token-1","expires_in":3600}"#)
            }
            return .init(json: #"[{"name":"no id"}, 42, null]"#)
        }
        defer { StubURLProtocol.reset() }

        do {
            _ = try await makeIGDBClient(http: makeHTTP()).searchGames(query: "Doom", page: 0)
            Issue.record("Unusable IGDB entries were reported as no results")
        } catch let error as APIError {
            #expect(error == .decoding("igdb games: no usable entries"))
        }
    }

    // MARK: IGDB request shape

    @Test("auth and search send the contract headers and APICalypse body")
    func igdbRequestShape() async throws {
        let captured = LockedRequests()
        let games = try gamesJSON()

        StubURLProtocol.install { request in
            let record = CapturedRequest(request)
            captured.append(record)
            if record.path == "/oauth2/token" {
                return .init(json: #"{"access_token":"token-1","expires_in":3600,"token_type":"bearer"}"#)
            }
            if record.path == "/v4/games" {
                return .init(body: games)
            }
            return .init(status: 404, json: "{}")
        }
        defer { StubURLProtocol.reset() }

        let hits = try await makeIGDBClient(
            http: makeHTTP(),
            now: { Date(timeIntervalSince1970: 1_000_000) }
        ).searchGames(query: "Doom", page: 0)

        #expect(!hits.isEmpty)
        #expect(hits.first?.game.id != nil)
        #expect(hits.first?.game.name == "Doom Eternal")
        #expect(hits.first?.raw["id"] != nil)

        let auth = try #require(captured.all.first { $0.path == "/oauth2/token" })
        #expect(auth.method == "POST")
        #expect(auth.body.contains("grant_type=client_credentials"))
        #expect(auth.body.contains("client_id=cid"))
        #expect(auth.headers["Content-Type"] == "application/x-www-form-urlencoded")

        let search = try #require(captured.all.first { $0.path == "/v4/games" })
        #expect(search.method == "POST")
        #expect(search.headers["Client-ID"] == "cid")
        #expect(search.headers["Authorization"] == "Bearer token-1")
        #expect(search.headers["Content-Type"] == "text/plain")
        #expect(search.body.contains("search \"Doom\";"))
        #expect(search.body.contains("limit 50;"))
        #expect(search.body.contains("offset 0;"))
    }

    @Test("IGDB pagination uses a 50-row offset")
    func igdbPaginationOffset() async throws {
        let captured = LockedRequests()
        let games = try gamesJSON()

        StubURLProtocol.install { request in
            let record = CapturedRequest(request)
            captured.append(record)
            if record.path == "/oauth2/token" {
                return .init(json: #"{"access_token":"token-1","expires_in":3600}"#)
            }
            return .init(body: games)
        }
        defer { StubURLProtocol.reset() }

        _ = try await makeIGDBClient(http: makeHTTP()).searchGames(query: "Doom", page: 3)

        let search = try #require(captured.all.first { $0.path == "/v4/games" })
        #expect(search.body.contains("offset 150;"))
        #expect(search.body.contains("limit 50;"))
    }

    // MARK: IGDB auth (test 10)

    @Test("a 401 re-authenticates exactly once")
    func unauthorizedRetry() async throws {
        let authCount = LockedCounter()
        let gameCount = LockedCounter()
        let captured = LockedRequests()
        let games = try gamesJSON()

        StubURLProtocol.install { request in
            let record = CapturedRequest(request)
            captured.append(record)
            if record.path == "/oauth2/token" {
                let attempt = authCount.increment("auth")
                return .init(json: #"{"access_token":"token-\#(attempt)","expires_in":3600}"#)
            }
            let attempt = gameCount.increment("games")
            if attempt == 1 {
                return .init(status: 401, json: "{}")
            }
            return .init(body: games)
        }
        defer { StubURLProtocol.reset() }

        let hits = try await makeIGDBClient(http: makeHTTP()).searchGames(query: "Doom", page: 0)

        #expect(!hits.isEmpty)
        #expect(authCount.value("auth") == 2)
        #expect(gameCount.value("games") == 2)

        let gameRequests = captured.all.filter { $0.path == "/v4/games" }
        #expect(gameRequests.count == 2)
        #expect(gameRequests.first?.headers["Authorization"] == "Bearer token-1")
        #expect(gameRequests.last?.headers["Authorization"] == "Bearer token-2")
    }

    @Test("concurrent callers share one token fetch")
    func singleFlightAuth() async throws {
        let authCount = LockedCounter()
        let authData = Data(#"{"access_token":"token-1","expires_in":3600}"#.utf8)

        StubURLProtocol.install { request in
            guard CapturedRequest(request).path == "/oauth2/token" else {
                return .init(status: 404, json: "{}")
            }
            authCount.increment("auth")
            return .init(body: authData, delay: .milliseconds(30))
        }
        defer { StubURLProtocol.reset() }

        let http = makeHTTP()
        let provider = IGDBTokenProvider(
            http: http,
            credentials: credentials,
            now: { Date(timeIntervalSince1970: 1_000_000) }
        )

        let tokens = try await withThrowingTaskGroup(of: IGDBToken.self) { group in
            for _ in 0..<5 {
                group.addTask { try await provider.accessToken() }
            }
            var values: [IGDBToken] = []
            for try await token in group {
                values.append(token)
            }
            return values
        }

        #expect(tokens.count == 5)
        #expect(Set(tokens.map(\.accessToken)) == ["token-1"])
        #expect(authCount.value("auth") == 1)
    }

    @Test("the token expires five minutes before the server says so")
    func expiryBoundary() async throws {
        let authCount = LockedCounter()
        let start = Date(timeIntervalSince1970: 1_000_000)
        let clock = LockedDate(start)

        StubURLProtocol.install { request in
            guard CapturedRequest(request).path == "/oauth2/token" else {
                return .init(status: 404, json: "{}")
            }
            let attempt = authCount.increment("auth")
            return .init(json: #"{"access_token":"token-\#(attempt)","expires_in":600}"#)
        }
        defer { StubURLProtocol.reset() }

        let provider = IGDBTokenProvider(
            http: makeHTTP(),
            credentials: credentials,
            now: { clock.now }
        )

        let first = try await provider.accessToken()
        #expect(first.accessToken == "token-1")

        clock.now = start.addingTimeInterval(299)
        let stillValid = try await provider.accessToken()
        #expect(stillValid.accessToken == "token-1")
        #expect(authCount.value("auth") == 1)

        clock.now = start.addingTimeInterval(300)
        let refreshed = try await provider.accessToken()
        #expect(refreshed.accessToken == "token-2")
        #expect(authCount.value("auth") == 2)
    }

    // MARK: Open Library

    @Test("search sends q, fields, a 50-row page and the User-Agent")
    func openLibrarySearchRequest() async throws {
        let captured = LockedRequests()
        let search = try Fixtures.data("api/ol-search.json")

        StubURLProtocol.install { request in
            captured.append(CapturedRequest(request))
            return .init(body: search)
        }
        defer { StubURLProtocol.reset() }

        let hits = try await makeOpenLibraryClient()
            .searchBooks(query: "The Lord of the Rings", page: 2)

        let request = try #require(captured.all.first)
        #expect(request.method == "GET")
        #expect(request.path == "/search.json")
        #expect(request.query["q"] == "The Lord of the Rings")
        #expect(request.query["limit"] == "50")
        #expect(request.query["offset"] == "100")
        #expect(request.headers["User-Agent"] == userAgent)
        #expect(request.query["fields"]?.contains("editions.cover_i") == true)

        #expect(!hits.isEmpty)
        #expect(hits.first?.doc.key == "/works/OL27513W")
        #expect(hits.first?.raw["key"] != nil)
    }

    @Test("an empty Open Library query makes no request")
    func emptyOpenLibraryQuery() async throws {
        let counter = LockedCounter()
        StubURLProtocol.install { _ in
            counter.increment("requests")
            return .init(json: #"{"docs":[]}"#)
        }
        defer { StubURLProtocol.reset() }

        let hits = try await makeOpenLibraryClient().searchBooks(query: "   ", page: 0)
        #expect(hits.isEmpty)
        #expect(counter.value("requests") == 0)
    }

    @Test("an Open Library page with no usable documents is a decoding failure")
    func unusableOpenLibraryDocs() async throws {
        StubURLProtocol.install { _ in
            .init(json: #"{"docs":[{"title":"no key"}, 7, null]}"#)
        }
        defer { StubURLProtocol.reset() }

        do {
            _ = try await makeOpenLibraryClient().searchBooks(query: "x", page: 0)
            Issue.record("Docs without a key were reported as no results")
        } catch let error as APIError {
            #expect(error == .decoding("openlibrary search: no usable entries"))
        }
    }

    @Test("work and edition URLs normalise the OLID and send the User-Agent")
    func openLibraryDetails() async throws {
        let captured = LockedRequests()
        let work = try Fixtures.data("api/ol-work.json")
        let edition = try Fixtures.data("api/ol-edition.json")

        StubURLProtocol.install { request in
            let record = CapturedRequest(request)
            captured.append(record)
            if record.path == "/works/OL27448W.json" {
                return .init(body: work)
            }
            if record.path == "/books/OL47431089M.json" {
                return .init(body: edition)
            }
            return .init(status: 404, json: "{}")
        }
        defer { StubURLProtocol.reset() }

        let client = makeOpenLibraryClient()
        let workHit = try await client.work(olid: "/works/OL27448W")
        let editionHit = try await client.edition(olid: "/books/OL47431089M")

        #expect(workHit.work.title == "The Lord of the Rings")
        #expect(workHit.raw["key"] == .string("/works/OL27448W"))
        #expect(editionHit.edition.physicalFormat == "hardcover")
        #expect(editionHit.raw["key"] == .string("/books/OL47431089M"))

        #expect(captured.all.count == 2)
        #expect(captured.all.allSatisfy { $0.headers["User-Agent"] == userAgent })
        #expect(captured.all.allSatisfy { $0.method == "GET" })
    }
}
