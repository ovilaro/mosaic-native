import Foundation

/// Open Library's search response and its nested documents, typed.
/// Arrays may be absent, so they are optional here; display derivation treats
/// nil and empty the same way (docs/android-plan.md §6.2).

public struct OpenLibrarySearchResponse: Codable, Equatable, Sendable {
    public var numFound: Int?
    public var docs: [OpenLibrarySearchDoc]

    public init(numFound: Int? = nil, docs: [OpenLibrarySearchDoc] = []) {
        self.numFound = numFound
        self.docs = docs
    }

    private enum CodingKeys: String, CodingKey {
        case numFound
        case docs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        numFound = try container.decodeIfPresent(Int.self, forKey: .numFound)
        docs = try container.decodeLossyArray(OpenLibrarySearchDoc.self, forKey: .docs) ?? []
    }
}

public struct OpenLibrarySearchDoc: Codable, Equatable, Sendable {
    public var key: String?
    public var title: String?
    public var authorName: [String]?
    public var firstPublishYear: Int?
    public var numberOfPagesMedian: Int?
    public var subject: [String]?
    public var place: [String]?
    public var person: [String]?
    public var editions: OpenLibraryEditions?

    public init(
        key: String? = nil,
        title: String? = nil,
        authorName: [String]? = nil,
        firstPublishYear: Int? = nil,
        numberOfPagesMedian: Int? = nil,
        subject: [String]? = nil,
        place: [String]? = nil,
        person: [String]? = nil,
        editions: OpenLibraryEditions? = nil
    ) {
        self.key = key
        self.title = title
        self.authorName = authorName
        self.firstPublishYear = firstPublishYear
        self.numberOfPagesMedian = numberOfPagesMedian
        self.subject = subject
        self.place = place
        self.person = person
        self.editions = editions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decodeIfPresent(String.self, forKey: .key)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        authorName = try container.decodeLossyArray(String.self, forKey: .authorName)
        firstPublishYear = try container.decodeIfPresent(Int.self, forKey: .firstPublishYear)
        numberOfPagesMedian = try container.decodeIfPresent(Int.self, forKey: .numberOfPagesMedian)
        subject = try container.decodeLossyArray(String.self, forKey: .subject)
        place = try container.decodeLossyArray(String.self, forKey: .place)
        person = try container.decodeLossyArray(String.self, forKey: .person)
        editions = try container.decodeIfPresent(OpenLibraryEditions.self, forKey: .editions)
    }

    private enum CodingKeys: String, CodingKey {
        case key, title, subject, place, person, editions
        case authorName = "author_name"
        case firstPublishYear = "first_publish_year"
        case numberOfPagesMedian = "number_of_pages_median"
    }
}

public struct OpenLibraryEditions: Codable, Equatable, Sendable {
    public var numFound: Int?
    public var docs: [OpenLibraryEditionDoc]?

    public init(numFound: Int? = nil, docs: [OpenLibraryEditionDoc]? = nil) {
        self.numFound = numFound
        self.docs = docs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        numFound = try container.decodeIfPresent(Int.self, forKey: .numFound)
        docs = try container.decodeLossyArray(OpenLibraryEditionDoc.self, forKey: .docs)
    }

    private enum CodingKeys: String, CodingKey {
        case numFound
        case docs
    }
}

/// An edition inside a search document: the source of the book's name, authors,
/// publication date and cover (docs/data-contract.md §1.1).
public struct OpenLibraryEditionDoc: Codable, Equatable, Sendable {
    public var key: String?
    public var title: String?
    public var subtitle: String?
    public var coverI: Int?
    public var publishDate: [String]?
    public var authorName: [String]?
    public var isbn: [String]?

    public init(
        key: String? = nil,
        title: String? = nil,
        subtitle: String? = nil,
        coverI: Int? = nil,
        publishDate: [String]? = nil,
        authorName: [String]? = nil,
        isbn: [String]? = nil
    ) {
        self.key = key
        self.title = title
        self.subtitle = subtitle
        self.coverI = coverI
        self.publishDate = publishDate
        self.authorName = authorName
        self.isbn = isbn
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decodeIfPresent(String.self, forKey: .key)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle)
        coverI = try container.decodeIfPresent(Int.self, forKey: .coverI)
        publishDate = try container.decodeLossyArray(String.self, forKey: .publishDate)
        authorName = try container.decodeLossyArray(String.self, forKey: .authorName)
        isbn = try container.decodeLossyArray(String.self, forKey: .isbn)
    }

    private enum CodingKeys: String, CodingKey {
        case key, title, subtitle, isbn
        case coverI = "cover_i"
        case publishDate = "publish_date"
        case authorName = "author_name"
    }
}

public struct OpenLibraryWork: Codable, Equatable, Sendable {
    public var key: String?
    public var title: String?
    public var description: FlexibleText?
    public var firstSentence: FlexibleText?
    public var excerpts: [OpenLibraryExcerpt]?

    public init(
        key: String? = nil,
        title: String? = nil,
        description: FlexibleText? = nil,
        firstSentence: FlexibleText? = nil,
        excerpts: [OpenLibraryExcerpt]? = nil
    ) {
        self.key = key
        self.title = title
        self.description = description
        self.firstSentence = firstSentence
        self.excerpts = excerpts
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decodeIfPresent(String.self, forKey: .key)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        description = try container.decodeIfPresent(FlexibleText.self, forKey: .description)
        firstSentence = try container.decodeIfPresent(FlexibleText.self, forKey: .firstSentence)
        excerpts = try container.decodeLossyArray(OpenLibraryExcerpt.self, forKey: .excerpts)
    }

    private enum CodingKeys: String, CodingKey {
        case key, title, description, excerpts
        case firstSentence = "first_sentence"
    }
}

public struct OpenLibraryExcerpt: Codable, Equatable, Sendable {
    public var comment: String?
    public var excerpt: String?

    public init(comment: String? = nil, excerpt: String? = nil) {
        self.comment = comment
        self.excerpt = excerpt
    }
}

/// `description` and `first_sentence` are a string or `{ "type", "value" }`.
public enum FlexibleText: Codable, Equatable, Sendable {
    case string(String)
    case object(type: String?, value: String?)

    public var text: String? {
        switch self {
        case .string(let value): value
        case .object(_, let value): value
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type, value
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(String.self) {
            self = .string(value)
            return
        }
        let keyed = try decoder.container(keyedBy: CodingKeys.self)
        self = .object(
            type: try keyed.decodeIfPresent(String.self, forKey: .type),
            value: try keyed.decodeIfPresent(String.self, forKey: .value)
        )
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .string(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case .object(let type, let value):
            var container = encoder.container(keyedBy: CodingKeys.self)
            if let type { try container.encode(type, forKey: .type) } else { try container.encodeNil(forKey: .type) }
            if let value { try container.encode(value, forKey: .value) } else { try container.encodeNil(forKey: .value) }
        }
    }
}

/// The detail edition (`/books/{id}.json`), typed.
public struct OpenLibraryEdition: Codable, Equatable, Sendable {
    public var key: String?
    public var title: String?
    public var subtitle: String?
    public var publishers: [String]?
    public var contributions: [OpenLibraryContribution]?
    public var physicalFormat: String?
    public var numberOfPages: Int?
    public var isbn10: [String]?
    public var isbn13: [String]?
    public var contributors: [OpenLibraryContributor]?

    public init(
        key: String? = nil,
        title: String? = nil,
        subtitle: String? = nil,
        publishers: [String]? = nil,
        contributions: [OpenLibraryContribution]? = nil,
        physicalFormat: String? = nil,
        numberOfPages: Int? = nil,
        isbn10: [String]? = nil,
        isbn13: [String]? = nil,
        contributors: [OpenLibraryContributor]? = nil
    ) {
        self.key = key
        self.title = title
        self.subtitle = subtitle
        self.publishers = publishers
        self.contributions = contributions
        self.physicalFormat = physicalFormat
        self.numberOfPages = numberOfPages
        self.isbn10 = isbn10
        self.isbn13 = isbn13
        self.contributors = contributors
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decodeIfPresent(String.self, forKey: .key)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle)
        publishers = try container.decodeLossyArray(String.self, forKey: .publishers)
        contributions = try container.decodeLossyArray(OpenLibraryContribution.self, forKey: .contributions)
        physicalFormat = try container.decodeIfPresent(String.self, forKey: .physicalFormat)
        numberOfPages = try container.decodeIfPresent(Int.self, forKey: .numberOfPages)
        isbn10 = try container.decodeLossyArray(String.self, forKey: .isbn10)
        isbn13 = try container.decodeLossyArray(String.self, forKey: .isbn13)
        contributors = try container.decodeLossyArray(OpenLibraryContributor.self, forKey: .contributors)
    }

    private enum CodingKeys: String, CodingKey {
        case key, title, subtitle, publishers, contributions, contributors
        case physicalFormat = "physical_format"
        case numberOfPages = "number_of_pages"
        case isbn10 = "isbn_10"
        case isbn13 = "isbn_13"
    }
}

/// `contributions` entries are a string or `{ "name" }`.
public enum OpenLibraryContribution: Codable, Equatable, Sendable {
    case string(String)
    case object(name: String?)

    public var name: String? {
        switch self {
        case .string(let value): value
        case .object(let name): name
        }
    }

    private enum CodingKeys: String, CodingKey {
        case name
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(String.self) {
            self = .string(value)
            return
        }
        let keyed = try decoder.container(keyedBy: CodingKeys.self)
        self = .object(name: try keyed.decodeIfPresent(String.self, forKey: .name))
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .string(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case .object(let name):
            var container = encoder.container(keyedBy: CodingKeys.self)
            if let name { try container.encode(name, forKey: .name) } else { try container.encodeNil(forKey: .name) }
        }
    }
}

public struct OpenLibraryContributor: Codable, Equatable, Sendable {
    public var role: String?
    public var name: String?

    public init(role: String? = nil, name: String? = nil) {
        self.role = role
        self.name = name
    }
}
