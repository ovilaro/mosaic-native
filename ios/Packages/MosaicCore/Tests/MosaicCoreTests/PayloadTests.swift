import Foundation
import Testing

@testable import MosaicCore

@Suite("Payload envelope")
struct PayloadTests {
    private func fixturePayload(_ path: String) throws -> JSONValue {
        let fixture = try Fixtures.json(path)
        let local = try #require(fixture["local"]?.arrayValue?.first)
        return try #require(local["payload"])
    }

    @Test("unknown fields survive a round-trip")
    func unknownFields() throws {
        var raw = try fixturePayload("merge/case-01-add-both-sides.json")
        var game = try #require(raw["game"])
        game["futureField"] = .string("kept")
        game["futureNumber"] = .number(42)
        game["futureBig"] = .number(9_007_199_254_740_993)
        raw["game"] = game

        let payload = ItemPayload(raw: raw)
        let decoded = try JSONDecoder().decode(JSONValue.self, from: payload.raw.encoded())

        #expect(decoded["game"]?["futureField"] == .string("kept"))
        #expect(decoded["game"]?["futureNumber"] == .number(42))
        #expect(decoded["game"]?["futureBig"] == .number(9_007_199_254_740_993))
        let decodedGame = try payload.decodedGame()
        #expect(decodedGame?.name == "Cyberpunk 2077")
    }

    @Test("display is replaced in place, leaving content untouched")
    func setDisplay() throws {
        var payload = ItemPayload(raw: try fixturePayload("merge/case-01-add-both-sides.json"))
        let originalContent = try #require(payload.raw["game"])
        let derived = try DisplayDerivation.payload(payload)

        try payload.setDisplay(derived)

        #expect(try payload.displayValue() == derived)
        #expect(payload.raw["game"] == originalContent)
        #expect(payload.raw["book"] == .null)
    }

    @Test("a future schemaVersion is refused gracefully")
    func futureVersion() throws {
        var raw = try fixturePayload("merge/case-01-add-both-sides.json")
        raw["schemaVersion"] = .number(2)
        let payload = ItemPayload(raw: raw)

        #expect(throws: PayloadError.unsupportedSchemaVersion(2)) {
            try payload.validate()
        }
    }

    @Test("a broken envelope is refused, not crashed on")
    func brokenEnvelope() throws {
        var raw = try fixturePayload("merge/case-01-add-both-sides.json")
        raw["category"] = .string("movie")
        let payload = ItemPayload(raw: raw)

        #expect(throws: (any Error).self) {
            try payload.validate()
        }
    }

    @Test("a malformed display renders the fallback snapshot")
    func fallbackDisplay() {
        let payload = ItemPayload(raw: .object([
            "schemaVersion": .number(1),
            "category": .string("game"),
            "apiId": .string("1"),
            "game": .object([:]),
            "book": .null,
        ]))

        #expect(payload.display == .fallback)
    }

    @Test("the display snapshot writes all seven members, nulls included")
    func displayNulls() throws {
        let value = try JSONValue(DisplaySnapshot(name: "X", shortDesc: ""))

        #expect(value["name"] == .string("X"))
        #expect(value["shortDesc"] == .string(""))
        #expect(value["thumbURL"] == .null)
        #expect(value["coverURL"] == .null)
        #expect(value["summary"] == .null)
        #expect(value["storyInfo"] == .array([]))
        #expect(value["itemInfo"] == .array([]))
    }

    @Test("Item.make derives the deterministic id and starts dirty")
    func itemMake() throws {
        var payload = ItemPayload(raw: try fixturePayload("merge/case-01-add-both-sides.json"))
        let now = Date(timeIntervalSince1970: 1_765_219_200)
        try payload.setDisplay(try DisplayDerivation.payload(payload))

        let item = try Item.make(payload: payload, now: now)

        #expect(item.id == ItemID.make(category: .game, apiId: "1234"))
        #expect(item.rev == 0)
        #expect(item.dirty)
        #expect(item.deletedAt == nil)
        #expect(item.display.name == "Cyberpunk 2077")
        #expect(item.detailState == .complete)
    }

    @Test("a book starts pending so its details are fetched")
    func bookStartsPending() throws {
        let payload = ItemPayload(raw: try fixturePayload("merge/case-05-payload-fill.json"))
        let item = try Item.make(payload: payload, now: Date(timeIntervalSince1970: 1_765_219_200))

        #expect(item.category == .book)
        #expect(item.detailState == .pending)
    }
}
