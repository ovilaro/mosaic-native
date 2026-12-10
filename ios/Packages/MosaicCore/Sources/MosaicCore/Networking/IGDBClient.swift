import Foundation

public struct IGDBCredentials: Sendable, Equatable {
    public var clientID: String
    public var clientSecret: String

    public init(clientID: String, clientSecret: String) {
        self.clientID = clientID
        self.clientSecret = clientSecret
    }
}

/// One search hit: the typed game for display derivation and the raw object that
/// is stored verbatim in the payload (docs/data-contract.md §1).
public struct IGDBGameHit: Sendable, Equatable {
    public var game: IgdbGame
    public var raw: JSONValue

    public init(game: IgdbGame, raw: JSONValue) {
        self.game = game
        self.raw = raw
    }
}

public struct IGDBToken: Sendable, Equatable {
    public var accessToken: String
    public var expiresAt: Date

    public init(accessToken: String, expiresAt: Date) {
        self.accessToken = accessToken
        self.expiresAt = expiresAt
    }

    public func isValid(at date: Date) -> Bool {
        date < expiresAt
    }
}

public protocol IGDBTokenProviding: Sendable {
    func accessToken() async throws -> IGDBToken
    func invalidate() async
}

/// APICalypse construction, kept separate so the escaping rules are testable
/// without a network (parity.md row 2).
public enum IGDBQuery {
    public static let pageSize = 50

    public static let fields = """
        name, cover.url, first_release_date, game_modes.name, genres.name, \
        platforms.name, summary, storyline, themes.name, game_type.type
        """

    /// Backslash first, then quote, then CR/LF. A term that is empty after
    /// sanitising returns nil: never send `search "";`.
    public static func escapedTerm(_ term: String) -> String? {
        let escaped = term
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
            .trimmingCharacters(in: .whitespaces)
        return escaped.isEmpty ? nil : escaped
    }

    public static func gamesBody(
        term: String,
        offset: Int,
        limit: Int = pageSize
    ) -> String? {
        guard let escaped = escapedTerm(term) else { return nil }
        return """
            search "\(escaped)";
            fields \(fields);
            limit \(max(0, limit));
            offset \(max(0, offset));
            """
    }
}

/// OAuth client-credentials token with single-flight refresh and the contract's
/// five-minute safety margin (parity.md row 22).
public actor IGDBTokenProvider: IGDBTokenProviding {
    public static let tokenURL = URL(string: "https://id.twitch.tv/oauth2/token")
    public static let safetyMargin: TimeInterval = 300

    private struct AuthResponse: Decodable {
        var accessToken: String
        var expiresIn: Int

        private enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case expiresIn = "expires_in"
        }
    }

    private let http: HTTPClient
    private let credentials: IGDBCredentials
    private let now: @Sendable () -> Date
    private var cached: IGDBToken?
    private var inFlight: Task<IGDBToken, any Error>?

    public init(
        http: HTTPClient,
        credentials: IGDBCredentials,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.http = http
        self.credentials = credentials
        self.now = now
    }

    public func accessToken() async throws -> IGDBToken {
        if let cached, cached.isValid(at: now()) {
            return cached
        }

        // One auth at a time: concurrent searches await the same task instead of
        // each minting a token.
        if let inFlight {
            return try await inFlight.value
        }

        // Unstructured on purpose: a cancelled search must not cancel a token mint
        // that other callers are waiting on, and the fresh token stays cached for
        // the next request.
        let task = Task { try await self.fetchToken() }
        inFlight = task
        defer { inFlight = nil }

        let token = try await task.value
        cached = token
        return token
    }

    public func invalidate() {
        cached = nil
    }

    private func fetchToken() async throws -> IGDBToken {
        guard let url = Self.tokenURL else { throw APIError.invalidURL }

        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "client_id", value: credentials.clientID),
            URLQueryItem(name: "client_secret", value: credentials.clientSecret),
            URLQueryItem(name: "grant_type", value: "client_credentials"),
        ]
        guard let body = components.percentEncodedQuery?.data(using: .utf8) else {
            throw APIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(
            "application/x-www-form-urlencoded",
            forHTTPHeaderField: "Content-Type"
        )
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = body

        let (data, response) = try await http.send(request)
        try response.expectSuccess()

        do {
            let payload = try JSONDecoder().decode(AuthResponse.self, from: data)
            let lifetime = max(0, TimeInterval(payload.expiresIn) - Self.safetyMargin)
            return IGDBToken(
                accessToken: payload.accessToken,
                expiresAt: now().addingTimeInterval(lifetime)
            )
        } catch {
            throw APIError.decoding("igdb token")
        }
    }
}

/// IGDB games search. The actor serialises the rate-limited path; the token
/// provider is shared so a 401 refreshes once for every caller.
public actor IGDBClient: GameSearching {
    public static let gamesURL = URL(string: "https://api.igdb.com/v4/games")
    public static let defaultInterval: TimeInterval = 0.25

    private let http: HTTPClient
    private let credentials: IGDBCredentials
    private let tokens: any IGDBTokenProviding
    private let limiter: RateLimiter

    public init(
        http: HTTPClient,
        credentials: IGDBCredentials,
        tokens: any IGDBTokenProviding,
        limiter: RateLimiter
    ) {
        self.http = http
        self.credentials = credentials
        self.tokens = tokens
        self.limiter = limiter
    }

    public init(
        http: HTTPClient = HTTPClient(),
        credentials: IGDBCredentials,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.init(
            http: http,
            credentials: credentials,
            tokens: IGDBTokenProvider(http: http, credentials: credentials, now: now),
            limiter: RateLimiter(interval: Self.defaultInterval)
        )
    }

    public func searchGames(query: String, page: Int) async throws -> [IGDBGameHit] {
        let offset = max(0, page) * IGDBQuery.pageSize
        guard let body = IGDBQuery.gamesBody(term: query, offset: offset) else {
            return []
        }

        do {
            let (data, response) = try await send(body: body, mayRetry: true)
            try response.expectSuccess()
            return try Self.decodeHits(data)
        } catch let error as APIError {
            NetworkLog.failure("igdb.games", error: error)
            throw error
        }
    }

    private func send(
        body: String,
        mayRetry: Bool
    ) async throws -> (Data, HTTPURLResponse) {
        try await limiter.acquire()
        let token = try await tokens.accessToken()
        let (data, response) = try await http.send(makeRequest(body: body, token: token))

        if response.statusCode == 401, mayRetry {
            await tokens.invalidate()
            return try await send(body: body, mayRetry: false)
        }
        return (data, response)
    }

    private func makeRequest(body: String, token: IGDBToken) throws -> URLRequest {
        guard let url = Self.gamesURL else { throw APIError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        request.setValue(credentials.clientID, forHTTPHeaderField: "Client-ID")
        request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = body.data(using: .utf8)
        return request
    }

    private static func decodeHits(_ data: Data) throws -> [IGDBGameHit] {
        guard !data.isEmpty else { return [] }
        let raw: [JSONValue]
        do {
            raw = try JSONDecoder().decode([JSONValue].self, from: data)
        } catch {
            throw APIError.decoding("igdb games")
        }

        let hits = raw.compactMap { element -> IGDBGameHit? in
            guard
                let game = try? element.decoded(IgdbGame.self),
                game.id != nil
            else { return nil }
            return IGDBGameHit(game: game, raw: element)
        }
        // Entries with no usable hit mean the response no longer matches the
        // contract: that is a failed source, not an empty result set, so the UI
        // can offer a retry instead of "nothing found".
        guard raw.isEmpty || !hits.isEmpty else {
            throw APIError.decoding("igdb games: no usable entries")
        }
        return hits
    }
}
