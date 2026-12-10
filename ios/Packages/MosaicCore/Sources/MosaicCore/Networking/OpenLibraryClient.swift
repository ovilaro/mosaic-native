import Foundation

/// Search hit for a book: the typed document for display derivation and the raw
/// object stored verbatim in the payload.
public struct OpenLibraryBookHit: Sendable, Equatable {
    public var doc: OpenLibrarySearchDoc
    public var raw: JSONValue

    public init(doc: OpenLibrarySearchDoc, raw: JSONValue) {
        self.doc = doc
        self.raw = raw
    }
}

public struct OpenLibraryWorkHit: Sendable, Equatable {
    public var work: OpenLibraryWork
    public var raw: JSONValue

    public init(work: OpenLibraryWork, raw: JSONValue) {
        self.work = work
        self.raw = raw
    }
}

public struct OpenLibraryEditionHit: Sendable, Equatable {
    public var edition: OpenLibraryEdition
    public var raw: JSONValue

    public init(edition: OpenLibraryEdition, raw: JSONValue) {
        self.edition = edition
        self.raw = raw
    }
}

/// Open Library search and detail calls. One rate limiter for every endpoint:
/// the API allows ~3 identified requests per second, so the contract spacing is
/// 400 ms, not the Flutter app's 250 ms (parity.md row 21).
public struct OpenLibraryClient: BookSearching, Sendable {
    public static let pageSize = 50
    public static let defaultInterval: TimeInterval = 0.4
    public static let searchURL = URL(string: "https://openlibrary.org/search.json")
    public static let baseURL = URL(string: "https://openlibrary.org")

    public static let fields = """
        key,title,subtitle,author_name,number_of_pages_median,person,place,subject,\
        first_publish_year,editions,editions.publish_date,editions.isbn,editions.key,\
        editions.title,editions.subtitle,editions.author_name,editions.cover_i,\
        editions.format,editions.publisher,editions.language
        """

    private let http: HTTPClient
    private let userAgent: String
    private let limiter: RateLimiter

    public init(
        http: HTTPClient,
        userAgent: String,
        limiter: RateLimiter = RateLimiter(interval: OpenLibraryClient.defaultInterval)
    ) {
        self.http = http
        self.userAgent = userAgent
        self.limiter = limiter
    }

    public func searchBooks(query: String, page: Int) async throws -> [OpenLibraryBookHit] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }
        guard
            let searchURL = Self.searchURL,
            var components = URLComponents(url: searchURL, resolvingAgainstBaseURL: false)
        else {
            throw APIError.invalidURL
        }
        components.queryItems = [
            URLQueryItem(name: "q", value: term),
            URLQueryItem(name: "fields", value: Self.fields),
            URLQueryItem(name: "limit", value: String(Self.pageSize)),
            URLQueryItem(name: "offset", value: String(max(0, page) * Self.pageSize)),
        ]
        guard let url = components.url else { throw APIError.invalidURL }

        let data = try await get(url, operation: "openlibrary.search")
        let root: JSONValue
        do {
            root = try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            throw APIError.decoding("openlibrary search")
        }

        guard let docs = root["docs"]?.arrayValue else { return [] }
        let hits = docs.compactMap { raw -> OpenLibraryBookHit? in
            guard
                let doc = try? raw.decoded(OpenLibrarySearchDoc.self),
                let key = doc.key,
                !key.isEmpty
            else { return nil }
            return OpenLibraryBookHit(doc: doc, raw: raw)
        }
        // Same rule as IGDB: a page of unusable documents is a failed source, so
        // the UI offers a retry instead of claiming there are no books.
        guard docs.isEmpty || !hits.isEmpty else {
            throw APIError.decoding("openlibrary search: no usable entries")
        }
        return hits
    }

    public func work(olid: String) async throws -> OpenLibraryWorkHit {
        let url = try detailURL(path: "works", olid: olid)
        let data = try await get(url, operation: "openlibrary.work")
        guard let raw = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            throw APIError.decoding("openlibrary work")
        }
        guard let work = try? raw.decoded(OpenLibraryWork.self) else {
            throw APIError.decoding("openlibrary work")
        }
        return OpenLibraryWorkHit(work: work, raw: raw)
    }

    public func edition(olid: String) async throws -> OpenLibraryEditionHit {
        let url = try detailURL(path: "books", olid: olid)
        let data = try await get(url, operation: "openlibrary.edition")
        guard let raw = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            throw APIError.decoding("openlibrary edition")
        }
        guard let edition = try? raw.decoded(OpenLibraryEdition.self) else {
            throw APIError.decoding("openlibrary edition")
        }
        return OpenLibraryEditionHit(edition: edition, raw: raw)
    }

    private func get(_ url: URL, operation: String) async throws -> Data {
        try await limiter.acquire()

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await http.send(request)
            try response.expectSuccess()
            return data
        } catch let error as APIError {
            NetworkLog.failure(operation, error: error)
            throw error
        }
    }

    private func detailURL(path: String, olid: String) throws -> URL {
        let trimmed = olid.trimmingCharacters(in: .whitespacesAndNewlines)
        let identifier = trimmed.hasPrefix("/\(path)/")
            ? String(trimmed.dropFirst(path.count + 2))
            : trimmed
        guard !identifier.isEmpty, let base = Self.baseURL else {
            throw APIError.invalidURL
        }
        return base
            .appending(path: path)
            .appending(path: "\(identifier).json")
    }
}
