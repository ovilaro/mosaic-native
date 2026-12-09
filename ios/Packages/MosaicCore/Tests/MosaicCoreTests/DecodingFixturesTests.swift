import Foundation
import Testing

@testable import MosaicCore

@Suite("Fixture decoding")
struct DecodingFixturesTests {
    @Test("IGDB games decode from the real response")
    func igdbGames() throws {
        let games = try JSONDecoder().decode(
            [IgdbGame].self,
            from: Fixtures.data("api/igdb-games.json")
        )

        #expect(games.count == 8)
        let first = try #require(games.first)
        #expect(first.id == 103298)
        #expect(first.name == "Doom Eternal")
        #expect(first.firstReleaseDate == 1_584_576_000)
        #expect(first.gameType?.type == "Main Game")
        #expect(first.cover?.url?.contains("t_thumb") == true)
        #expect(first.platforms?.isEmpty == false)
        #expect(first.genres?.isEmpty == false)
    }

    @Test("Open Library search decodes, including its nested editions")
    func openLibrarySearch() throws {
        let response = try JSONDecoder().decode(
            OpenLibrarySearchResponse.self,
            from: Fixtures.data("api/ol-search.json")
        )

        #expect(response.numFound == 3)
        #expect(response.docs.count == 3)
        let first = try #require(response.docs.first)
        #expect(first.key == "/works/OL27513W")
        #expect(first.authorName == ["J.R.R. Tolkien"])
        #expect(first.firstPublishYear == 1954)
        #expect(first.editions?.docs?.first?.coverI != nil)
    }

    @Test("Absent search arrays decode as nil, not a crash")
    func sparseSearch() throws {
        let response = try JSONDecoder().decode(
            OpenLibrarySearchResponse.self,
            from: Fixtures.data("api/ol-search-sparse.json")
        )

        #expect(response.docs.count == 2)
        #expect(response.docs[0].authorName == nil)
        #expect(response.docs[0].editions == nil)
        #expect(response.docs[1].authorName == ["A. Author"])
    }

    @Test("description decodes as a string and as { type, value }")
    func flexibleText() throws {
        let string = try JSONDecoder().decode(
            OpenLibraryWork.self,
            from: Fixtures.data("api/ol-work.json")
        )
        let object = try JSONDecoder().decode(
            OpenLibraryWork.self,
            from: Fixtures.data("api/ol-work-description-object.json")
        )

        #expect(string.description?.text == "An epic high-fantasy novel.")
        #expect(object.description?.text == string.description?.text)
        #expect(string.firstSentence?.text == object.firstSentence?.text)
        #expect(string.excerpts?.first?.comment == "Opening")
    }

    @Test("contributions decode as strings and as { name }")
    func contributions() throws {
        let strings = try JSONDecoder().decode(
            OpenLibraryEdition.self,
            from: Fixtures.data("api/ol-edition-contributions-strings.json")
        )
        let objects = try JSONDecoder().decode(
            OpenLibraryEdition.self,
            from: Fixtures.data("api/ol-edition-contributions-objects.json")
        )
        let details = try JSONDecoder().decode(
            OpenLibraryEdition.self,
            from: Fixtures.data("api/ol-edition.json")
        )

        #expect(strings.contributions?.compactMap { $0.name } == ["Tony Ross (Illustrator)"])
        #expect(objects.contributions?.compactMap { $0.name } == ["Francesc Parcerisas Vazquez"])
        #expect(details.contributions == nil)
        #expect(details.contributors?.first?.role == "Translator")
        #expect(details.physicalFormat == "hardcover")
    }
}
