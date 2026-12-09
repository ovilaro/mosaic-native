import Foundation
import Testing

@testable import MosaicCore

@Suite("Display derivation")
struct DisplayDerivationTests {
    @Test("games: name, type, year, covers and rows")
    func gameFull() {
        let game = IgdbGame(
            id: 1234,
            name: "Cyberpunk 2077",
            cover: IgdbCover(
                id: 999,
                url: "//images.igdb.com/igdb/image/upload/t_thumb/abc.jpg"
            ),
            firstReleaseDate: 1_606_780_800,
            gameType: IgdbGameType(id: 1, type: "Main Game"),
            gameModes: [IgdbNamed(id: 1, name: "Single player")],
            genres: [IgdbNamed(id: 5, name: "Role-playing (RPG)"), IgdbNamed(id: 7, name: "Shooter")],
            platforms: [IgdbNamed(id: 6, name: "PC"), IgdbNamed(id: 167, name: "PlayStation 5")],
            summary: "An open-world RPG.",
            storyline: "Night City."
        )

        let display = DisplayDerivation.game(game)

        #expect(display.name == "Cyberpunk 2077")
        #expect(display.shortDesc == " Main Game (2020)")
        #expect(display.thumbURL?.absoluteString == "https://images.igdb.com/igdb/image/upload/t_thumb_2x/abc.jpg")
        #expect(display.coverURL?.absoluteString == "https://images.igdb.com/igdb/image/upload/t_cover_big_2x/abc.jpg")
        #expect(display.summary == "An open-world RPG.")
        #expect(display.storyInfo == [LabeledValue(label: "Storyline", value: "Night City.")])
        #expect(display.itemInfo.map(\.label) == ["Platforms", "Game modes", "Genres"])
        #expect(display.itemInfo[0].value == "PC\nPlayStation 5")
        #expect(display.itemInfo[2].value == "Role-playing (RPG)\nShooter")
    }

    @Test("games: missing type and date fall back in the contract's copy")
    func gameFallbacks() {
        #expect(DisplayDerivation.game(IgdbGame(name: "X")).shortDesc == "No release date")
        #expect(DisplayDerivation.game(IgdbGame(name: "X", firstReleaseDate: 1_606_780_800)).shortDesc == " (2020)")
        #expect(
            DisplayDerivation.game(IgdbGame(name: "X", gameType: IgdbGameType(type: "Main Game"))).shortDesc
                == " Main Game (No release date)"
        )
        #expect(DisplayDerivation.game(IgdbGame()).name == "No title")
        #expect(DisplayDerivation.game(IgdbGame()).summary == nil)
    }

    @Test("books: first edition supplies name, authors, date and cover")
    func bookWithEdition() {
        let search = OpenLibrarySearchDoc(
            key: "/works/OL27448W",
            title: "The Lord of the Rings",
            authorName: ["J. R. R. Tolkien"],
            firstPublishYear: 1954,
            numberOfPagesMedian: 1216,
            subject: ["Fantasy", "Adventure"],
            place: ["Middle-earth"],
            person: ["Frodo Baggins"],
            editions: OpenLibraryEditions(docs: [
                OpenLibraryEditionDoc(
                    key: "/books/OL7353617M",
                    title: "The Lord of the Rings",
                    coverI: 123456,
                    publishDate: ["Oct 30, 2002"],
                    authorName: ["J. R. R. Tolkien"],
                    isbn: ["9780618640157"]
                ),
            ])
        )
        let work = OpenLibraryWork(
            description: .string("An epic high-fantasy novel."),
            firstSentence: .object(type: nil, value: "When Mr. Bilbo Baggins..."),
            excerpts: [OpenLibraryExcerpt(comment: "Opening", excerpt: "One Ring.")]
        )
        let edition = OpenLibraryEdition(
            publishers: ["George Allen & Unwin"],
            contributions: [.string("J. R. R. Tolkien (Author)")],
            physicalFormat: "Hardcover",
            contributors: [OpenLibraryContributor(role: "Author", name: "J. R. R. Tolkien")]
        )

        let display = DisplayDerivation.book(search: search, work: work, edition: edition)

        #expect(display.name == "The Lord of the Rings")
        #expect(display.shortDesc == " J. R. R. Tolkien, (Oct 30, 2002)")
        #expect(display.thumbURL?.absoluteString == "https://covers.openlibrary.org/b/id/123456-S.jpg")
        #expect(display.coverURL?.absoluteString == "https://covers.openlibrary.org/b/id/123456-L.jpg")
        #expect(display.summary == "An epic high-fantasy novel.")
        #expect(display.storyInfo.map(\.label) == ["Opening", "First sentence", "Subjects"])
        #expect(display.itemInfo.map(\.label) == [
            "Publishers", "Author", "Format", "Contributors", "ISBN",
            "Original title", "First publication", "Pages", "Places", "Characters",
        ])
        #expect(display.itemInfo[1].value == "J. R. R. Tolkien")
        #expect(display.itemInfo[3].value == "J. R. R. Tolkien (Author)")
        #expect(display.itemInfo[5].value == "The Lord of the Rings")
    }

    @Test("books: no editions fall back to the search doc and no cover")
    func bookWithoutEdition() {
        let search = OpenLibrarySearchDoc(
            key: "/works/OL893415W",
            title: "Dune",
            authorName: ["Frank Herbert"],
            firstPublishYear: 1965,
            numberOfPagesMedian: 412,
            subject: ["Science fiction"]
        )

        let display = DisplayDerivation.book(search: search, work: nil, edition: nil)

        #expect(display.name == "Dune")
        #expect(display.shortDesc == " Frank Herbert, (1965)")
        #expect(display.thumbURL == nil)
        #expect(display.coverURL == nil)
        #expect(display.summary == nil)
        #expect(display.storyInfo == [LabeledValue(label: "Subjects", value: "Science fiction")])
        #expect(display.itemInfo.map(\.label) == ["Original title", "First publication", "Pages"])
    }

    @Test("books: an edition OLID is a cover; a work OLID never is")
    func bookCoverPrecedence() {
        let withEdition = OpenLibrarySearchDoc(
            key: "/works/OL3W",
            title: "Title",
            editions: OpenLibraryEditions(docs: [OpenLibraryEditionDoc(key: "/books/OL123M")])
        )
        #expect(
            DisplayDerivation.book(search: withEdition, work: nil, edition: nil).thumbURL?.absoluteString
                == "https://covers.openlibrary.org/b/olid/OL123M-S.jpg"
        )

        let workOnly = OpenLibrarySearchDoc(key: "/works/OL4W", title: "Title")
        #expect(DisplayDerivation.book(search: workOnly, work: nil, edition: nil).coverURL == nil)
    }

    @Test("books: repeated excerpts get 2, 3; blank labels become Excerpt")
    func repeatedExcerpts() {
        let work = OpenLibraryWork(excerpts: [
            OpenLibraryExcerpt(comment: "Opening", excerpt: "One"),
            OpenLibraryExcerpt(comment: " Opening ", excerpt: "Two"),
            OpenLibraryExcerpt(comment: "  ", excerpt: "Three"),
            OpenLibraryExcerpt(comment: "Opening", excerpt: "   "),
        ])

        let display = DisplayDerivation.book(
            search: OpenLibrarySearchDoc(key: "/works/OL5W", title: "Title"),
            work: work,
            edition: nil
        )

        #expect(display.storyInfo.map(\.label) == ["Opening", "Opening 2", "Excerpt"])
        #expect(display.storyInfo.map(\.value) == ["One", "Two", "Three"])
    }

    @Test("the shared golden payloads derive the same display")
    func goldenPayloads() throws {
        for path in ["merge/case-05-payload-fill.json", "merge/case-06-deterministic-order.json"] {
            let fixture = try Fixtures.json(path)
            let rows = fixture["expected"]?["rows"]?.arrayValue ?? []
            for row in rows {
                guard let raw = row["payload"] else { continue }
                let isStub = raw["game"]?.objectValue == nil && raw["book"]?.objectValue == nil
                if isStub { continue }

                let derived = try DisplayDerivation.payload(ItemPayload(raw: raw))
                let stored = try raw["display"]?.decoded(DisplaySnapshot.self)
                #expect(derived == stored, "\(path)")
            }
        }
    }
}
