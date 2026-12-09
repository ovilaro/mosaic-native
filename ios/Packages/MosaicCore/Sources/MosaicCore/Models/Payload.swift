import Foundation

public enum PayloadError: Error, Equatable, Sendable {
    case unsupportedSchemaVersion(Int?)
    case malformedEnvelope(String)
    case missingContent
}

/// The typed book container inside the envelope: search is never nil; work and
/// edition arrive later and are null individually (docs/data-contract.md §1).
public struct BookContent: Codable, Equatable, Sendable {
    public var search: OpenLibrarySearchDoc
    public var work: OpenLibraryWork?
    public var edition: OpenLibraryEdition?

    public init(
        search: OpenLibrarySearchDoc,
        work: OpenLibraryWork? = nil,
        edition: OpenLibraryEdition? = nil
    ) {
        self.search = search
        self.work = work
        self.edition = edition
    }

    private enum CodingKeys: String, CodingKey {
        case search, work, edition
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(search, forKey: .search)
        if let work { try container.encode(work, forKey: .work) } else { try container.encodeNil(forKey: .work) }
        if let edition { try container.encode(edition, forKey: .edition) } else { try container.encodeNil(forKey: .edition) }
    }
}

/// The canonical payload envelope (docs/data-contract.md §1).
///
/// The typed parts are the identity, the category and `display`; `game` and `book`
/// stay a raw JSON tree so upstream fields survive every encode, including ones this
/// version does not know about. Typed models decode from that tree at write time,
/// never from a view.
public struct ItemPayload: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var raw: JSONValue

    public init(raw: JSONValue) {
        self.raw = raw
    }

    public init(game: IgdbGame, display: DisplaySnapshot) throws {
        raw = .object([
            "schemaVersion": .number(Double(Self.currentSchemaVersion)),
            "category": .string(ItemCategory.game.rawValue),
            "apiId": .string(game.id.map(String.init) ?? ""),
            "game": try JSONValue(game),
            "book": .null,
            "display": try JSONValue(display),
        ])
    }

    public init(book: BookContent, display: DisplaySnapshot) throws {
        raw = .object([
            "schemaVersion": .number(Double(Self.currentSchemaVersion)),
            "category": .string(ItemCategory.book.rawValue),
            "apiId": .string(book.search.key ?? ""),
            "game": .null,
            "book": try JSONValue(book),
            "display": try JSONValue(display),
        ])
    }

    public init(from decoder: Decoder) throws {
        raw = try JSONValue(from: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        try raw.encode(to: encoder)
    }

    // MARK: Identity

    public var schemaVersion: Int? {
        raw["schemaVersion"]?.intValue
    }

    public var category: ItemCategory? {
        raw["category"]?.stringValue.flatMap(ItemCategory.init(rawValue:))
    }

    public var apiId: String? {
        raw["apiId"]?.stringValue
    }

    // MARK: Display

    /// Never crashes: a malformed display renders the fallback snapshot.
    public var display: DisplaySnapshot {
        (try? displayValue()) ?? .fallback
    }

    public func displayValue() throws -> DisplaySnapshot {
        guard let value = raw["display"] else {
            throw PayloadError.malformedEnvelope("display")
        }
        return try value.decoded(DisplaySnapshot.self)
    }

    public mutating func setDisplay(_ snapshot: DisplaySnapshot) throws {
        guard raw.objectValue != nil else {
            throw PayloadError.malformedEnvelope("envelope")
        }
        raw["display"] = try JSONValue(snapshot)
    }

    // MARK: Content

    public func decodedGame() throws -> IgdbGame? {
        guard category == .game, let value = raw["game"], value != .null else { return nil }
        return try value.decoded(IgdbGame.self)
    }

    public func decodedBook() throws -> BookContent? {
        guard category == .book, let value = raw["book"], value != .null else { return nil }
        return try value.decoded(BookContent.self)
    }

    /// Throws for a future schema version or a structurally broken envelope.
    public func validate() throws {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw PayloadError.unsupportedSchemaVersion(schemaVersion)
        }
        guard let category, let apiId, !apiId.isEmpty else {
            throw PayloadError.malformedEnvelope("category/apiId")
        }

        let game = raw["game"]
        let book = raw["book"]
        switch category {
        case .game:
            guard game?.objectValue != nil, book == .null else {
                throw PayloadError.malformedEnvelope("game/book")
            }
        case .book:
            guard game == .null, let book, book != .null else {
                throw PayloadError.malformedEnvelope("game/book")
            }
            _ = try book.decoded(BookContent.self) // search must be present
        }

        _ = try displayValue()
    }
}
