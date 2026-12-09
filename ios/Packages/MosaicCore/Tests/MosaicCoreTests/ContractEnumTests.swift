import Foundation
import Testing
@testable import MosaicCore

/// The raw values are the export/sync contract (docs/data-contract.md §2). A
/// rename here silently breaks Android and the sync service, so pin them.
@Suite("Contract enums")
struct ContractEnumTests {
    @Test("categories keep the Flutter raw values")
    func categories() {
        #expect(ItemCategory.allCases.map(\.rawValue) == ["game", "book"])
    }

    @Test("statuses keep the Flutter raw values")
    func statuses() {
        #expect(ItemStatus.allCases.map(\.rawValue) == ["notStarted", "inProgress", "finished"])
    }

    @Test("detail states and settings enums are stable")
    func settings() {
        #expect(DetailState.allCases.map(\.rawValue) == ["pending", "complete", "failed"])
        #expect(ItemOrder.allCases.map(\.rawValue) == ["addedAsc", "addedDesc", "modifiedAsc", "modifiedDesc"])
        #expect(ThemePreference.allCases.map(\.rawValue) == ["white", "black", "device"])
    }

    @Test("the display snapshot round-trips and keeps order")
    func displaySnapshot() throws {
        let snapshot = DisplaySnapshot(
            name: "Cyberpunk 2077",
            shortDesc: " Main Game (2020)",
            thumbURL: URL(string: "https://images.igdb.com/igdb/image/upload/t_thumb_2x/abc.jpg"),
            summary: "An open-world RPG.",
            storyInfo: [LabeledValue(label: "Storyline", value: "Night City")],
            itemInfo: [
                LabeledValue(label: "Platforms", value: "PC\nPlayStation 5"),
                LabeledValue(label: "Genres", value: "RPG"),
            ]
        )

        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(DisplaySnapshot.self, from: data)

        #expect(decoded == snapshot)
        #expect(decoded.itemInfo.map(\.label) == ["Platforms", "Genres"])
    }
}
