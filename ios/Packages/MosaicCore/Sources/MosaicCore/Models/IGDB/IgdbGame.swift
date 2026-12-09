import Foundation

/// The IGDB game object, typed. Only the fields the UI uses are declared; the
/// payload keeps the full object verbatim in its raw tree, so unknown fields are
/// not this type's concern.
public struct IgdbGame: Codable, Equatable, Sendable {
    public var id: Int?
    public var name: String?
    public var cover: IgdbCover?
    public var firstReleaseDate: Int?
    public var gameType: IgdbGameType?
    public var gameModes: [IgdbNamed]?
    public var genres: [IgdbNamed]?
    public var platforms: [IgdbNamed]?
    public var summary: String?
    public var storyline: String?
    public var themes: [IgdbNamed]?

    public init(
        id: Int? = nil,
        name: String? = nil,
        cover: IgdbCover? = nil,
        firstReleaseDate: Int? = nil,
        gameType: IgdbGameType? = nil,
        gameModes: [IgdbNamed]? = nil,
        genres: [IgdbNamed]? = nil,
        platforms: [IgdbNamed]? = nil,
        summary: String? = nil,
        storyline: String? = nil,
        themes: [IgdbNamed]? = nil
    ) {
        self.id = id
        self.name = name
        self.cover = cover
        self.firstReleaseDate = firstReleaseDate
        self.gameType = gameType
        self.gameModes = gameModes
        self.genres = genres
        self.platforms = platforms
        self.summary = summary
        self.storyline = storyline
        self.themes = themes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(Int.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        cover = try container.decodeIfPresent(IgdbCover.self, forKey: .cover)
        firstReleaseDate = try container.decodeIfPresent(Int.self, forKey: .firstReleaseDate)
        gameType = try container.decodeIfPresent(IgdbGameType.self, forKey: .gameType)
        gameModes = try container.decodeLossyArray(IgdbNamed.self, forKey: .gameModes)
        genres = try container.decodeLossyArray(IgdbNamed.self, forKey: .genres)
        platforms = try container.decodeLossyArray(IgdbNamed.self, forKey: .platforms)
        summary = try container.decodeIfPresent(String.self, forKey: .summary)
        storyline = try container.decodeIfPresent(String.self, forKey: .storyline)
        themes = try container.decodeLossyArray(IgdbNamed.self, forKey: .themes)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, cover, genres, platforms, summary, storyline, themes
        case firstReleaseDate = "first_release_date"
        case gameType = "game_type"
        case gameModes = "game_modes"
    }
}

public struct IgdbCover: Codable, Equatable, Sendable {
    public var id: Int?
    public var url: String?

    public init(id: Int? = nil, url: String? = nil) {
        self.id = id
        self.url = url
    }
}

public struct IgdbGameType: Codable, Equatable, Sendable {
    public var id: Int?
    public var type: String?

    public init(id: Int? = nil, type: String? = nil) {
        self.id = id
        self.type = type
    }
}

public struct IgdbNamed: Codable, Equatable, Sendable {
    public var id: Int?
    public var name: String?

    public init(id: Int? = nil, name: String? = nil) {
        self.id = id
        self.name = name
    }
}
