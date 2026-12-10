#if DEBUG
import Foundation
import MosaicCore
import os

private let uiTestLogger = Logger(
    subsystem: "app.mosaic-native.ios",
    category: "uitest"
)

/// Debug-only hooks used by `MosaicUITests` (docs/ios-plan.md §10, tests 14–15).
///
/// Both the launch arguments and the seeded payloads live behind `#if DEBUG`, so a
/// release build has no test path at all. The store is a throwaway file in the
/// app's temp directory, deleted on every launch, so one test can never observe
/// another test's data.
extension AppEnvironment {
    static let uiTestDatabaseArgument = "-uiTestDatabase"
    static let uiTestSeedArgument = "-uiTestSeed"

    static func uiTestDatabaseURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "MosaicUITests", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        return directory.appending(path: databaseFilename)
    }

    /// UI-test settings live in their own suite, cleared on every launch, so a
    /// previous test's sort order or filter cannot change the next one.
    static func uiTestDefaults() -> UserDefaults {
        let suite = "app.mosaic-native.ios.uitests"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    /// `-uiTestSeed` fills the throwaway store with a deterministic shelf: three
    /// games and two books across the three statuses, with distinct dates so the
    /// four sort orders are distinguishable.
    func prepareForUITests(arguments: [String] = ProcessInfo.processInfo.arguments) async {
        guard arguments.contains(Self.uiTestSeedArgument) else { return }

        do {
            guard try await repository.addedApiIds().isEmpty else { return }

            let now = Date()
            var ids: [String: UUID] = [:]
            for seed in Self.uiTestSeeds {
                let item = try await repository.add(
                    seed.payload(),
                    status: seed.status,
                    now: now.addingTimeInterval(-86_400 * seed.ageInDays)
                )
                ids[seed.apiId] = item.id
            }

            // Make "modified" order differ from "added" order: Dune was refreshed
            // today. Added ascending starts with Hollow Knight; modified descending
            // starts with Dune.
            if let dune = ids["uitest-book-1"] {
                try await repository.touch(id: dune, now: now)
            }
        } catch {
            // Seeding is a test helper: log the kind and let the test fail on the
            // missing grid rather than taking the app down.
            let failure = error as NSError
            let domain = failure.domain
            let code = failure.code
            uiTestLogger.error(
                "UI test seeding failed: \(domain, privacy: .public) \(code, privacy: .public)"
            )
        }
    }

    // MARK: Seed data

    private struct Seed {
        var apiId: String
        var category: ItemCategory
        var name: String
        var status: ItemStatus
        var ageInDays: Double

        func payload() -> ItemPayload {
            let envelope: JSONValue
            switch category {
            case .game:
                envelope = .object([
                    "schemaVersion": .number(1),
                    "category": .string(category.rawValue),
                    "apiId": .string(apiId),
                    "game": .object([
                        "name": .string(name),
                        "first_release_date": .number(1_600_000_000),
                        "game_type": .object([
                            "id": .number(0),
                            "type": .string("Main Game"),
                        ]),
                    ]),
                    "book": .null,
                    "display": AppEnvironment.placeholderDisplay(name: name),
                ])
            case .book:
                envelope = .object([
                    "schemaVersion": .number(1),
                    "category": .string(category.rawValue),
                    "apiId": .string(apiId),
                    "game": .null,
                    "book": .object([
                        "search": .object([
                            "key": .string("/works/\(apiId)"),
                            "title": .string(name),
                            "author_name": .array([.string("UI Test Author")]),
                            "first_publish_year": .number(1965),
                        ]),
                        "work": .null,
                        "edition": .null,
                    ]),
                    "display": AppEnvironment.placeholderDisplay(name: name),
                ])
            }
            return ItemPayload(raw: envelope)
        }
    }

    private static let uiTestSeeds: [Seed] = [
        Seed(
            apiId: "uitest-game-1",
            category: .game,
            name: "Hollow Knight",
            status: .notStarted,
            ageInDays: 5
        ),
        Seed(
            apiId: "uitest-book-1",
            category: .book,
            name: "Dune",
            status: .notStarted,
            ageInDays: 4
        ),
        Seed(
            apiId: "uitest-game-2",
            category: .game,
            name: "Celeste",
            status: .notStarted,
            ageInDays: 3
        ),
        Seed(
            apiId: "uitest-book-2",
            category: .book,
            name: "The Left Hand of Darkness",
            status: .inProgress,
            ageInDays: 2
        ),
        Seed(
            apiId: "uitest-game-3",
            category: .game,
            name: "Hades",
            status: .finished,
            ageInDays: 1
        ),
    ]

    /// A valid envelope before `add` recomputes the real display snapshot.
    nonisolated private static func placeholderDisplay(name: String) -> JSONValue {
        .object([
            "name": .string(name),
            "shortDesc": .string(""),
            "thumbURL": .null,
            "coverURL": .null,
            "summary": .null,
            "storyInfo": .array([]),
            "itemInfo": .array([]),
        ])
    }
}
#endif
