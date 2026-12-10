import Foundation

/// The two raw Open Library documents that complete a book (docs/ios-plan.md
/// §9.6). They stay JSON trees so unknown upstream fields survive verbatim
/// (docs/data-contract.md §1).
public struct BookDetail: Equatable, Sendable {
    public var work: JSONValue?
    public var edition: JSONValue?

    public init(work: JSONValue? = nil, edition: JSONValue? = nil) {
        self.work = work
        self.edition = edition
    }
}

/// The seam between the detail screen and Open Library, so the pending →
/// complete / failed → retry state machine is testable without a `URLSession`.
public protocol BookDetailFetching: Sendable {
    /// Fetches whichever documents have an OLID. Both requests run concurrently;
    /// any failure fails the whole load, so a partial record is never stored.
    func fetchDetails(workOLID: String?, editionOLID: String?) async throws -> BookDetail
}

/// Open Library work + edition details (docs/ios-plan.md §6). A missing OLID is
/// not a failure: books without an edition still get their work summary.
public struct OpenLibraryDetailService: BookDetailFetching {
    private let client: OpenLibraryClient

    public init(client: OpenLibraryClient) {
        self.client = client
    }

    public func fetchDetails(
        workOLID: String?,
        editionOLID: String?
    ) async throws -> BookDetail {
        // Start both before awaiting either: sequential detail calls are the
        // Flutter behaviour this replaces (parity.md row 6 has the same rule).
        async let work = Self.fetchWork(client, workOLID)
        async let edition = Self.fetchEdition(client, editionOLID)
        let (workValue, editionValue) = try await (work, edition)
        return BookDetail(work: workValue, edition: editionValue)
    }

    private static func fetchWork(
        _ client: OpenLibraryClient,
        _ olid: String?
    ) async throws -> JSONValue? {
        guard let olid, !olid.isEmpty else { return nil }
        return try await client.work(olid: olid).raw
    }

    private static func fetchEdition(
        _ client: OpenLibraryClient,
        _ olid: String?
    ) async throws -> JSONValue? {
        guard let olid, !olid.isEmpty else { return nil }
        return try await client.edition(olid: olid).raw
    }
}
