import Foundation
import MosaicCore
import Observation

/// The one composition root (docs/ios-plan.md §6, §11 IOS4). Every feature gets
/// the store, settings and network clients from here; nothing constructs its own
/// database or `URLSession`.
@MainActor
@Observable
final class AppEnvironment {
    static let databaseFilename = "mosaic.sqlite"
    static let databaseFolder = "Mosaic"

    let database: AppDatabase
    let repository: StoreItemRepository
    let settings: SettingsStore
    let igdb: IGDBClient
    let openLibrary: OpenLibraryClient
    let search: any SearchProviding
    let details: any BookDetailFetching
    let images: ImageLoader
    let covers: CoverImageLoader

    init(
        databaseURL: URL,
        defaults: UserDefaults = .standard,
        searchProvider: (any SearchProviding)? = nil
    ) throws {
        Self.configureCoverCache()
        let database = try AppDatabase(path: databaseURL)
        let http = HTTPClient()
        let igdb = IGDBClient(
            http: http,
            credentials: IGDBCredentials(
                clientID: Secrets.igdbClientID,
                clientSecret: Secrets.igdbClientSecret
            )
        )
        let openLibrary = OpenLibraryClient(
            http: http,
            userAgent: Secrets.openLibraryUserAgent
        )

        self.database = database
        self.repository = StoreItemRepository(database: database)
        self.settings = SettingsStore(defaults: defaults)
        self.igdb = igdb
        self.openLibrary = openLibrary
        let images = ImageLoader()
        self.images = images
        self.covers = CoverImageLoader(images: images)
        self.search = searchProvider ?? SearchService(games: igdb, books: openLibrary)
        self.details = OpenLibraryDetailService(client: openLibrary)
    }

    /// The real entry point. A debug build may point the store elsewhere with
    /// `-mosaicDatabasePath <path>`; that is how the failure path is exercised
    /// without touching the user's collection. A UI test run also gets a wiped
    /// settings suite and, with `-uiTestSearch`, a deterministic fake search.
    static func live(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        defaults: UserDefaults = .standard
    ) throws -> AppEnvironment {
        #if DEBUG
        if arguments.contains(uiTestDatabaseArgument) {
            return try AppEnvironment(
                databaseURL: try databaseURL(arguments: arguments),
                defaults: uiTestDefaults(),
                searchProvider: arguments.contains(uiTestSearchArgument)
                    ? UITestSearchService()
                    : nil
            )
        }
        #endif
        return try AppEnvironment(
            databaseURL: try databaseURL(arguments: arguments),
            defaults: defaults
        )
    }

    static func databaseURL(arguments: [String]) throws -> URL {
        #if DEBUG
        if let flag = arguments.firstIndex(of: "-mosaicDatabasePath"),
           arguments.indices.contains(flag + 1) {
            return URL(fileURLWithPath: arguments[flag + 1])
        }
        // UI tests get a throwaway store, wiped on every launch.
        if arguments.contains(uiTestDatabaseArgument) {
            return try uiTestDatabaseURL()
        }
        #endif
        return try defaultDatabaseURL()
    }

    static func defaultDatabaseURL() throws -> URL {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return support
            .appending(path: databaseFolder, directoryHint: .isDirectory)
            .appending(path: databaseFilename)
    }

    // MARK: Cover cache

    /// The cover loader and the share prefetch share one `ImageLoader` session and
    /// therefore one `URLCache`: a cover fetched once is never downloaded again per
    /// screen. Sized once per process; tests may build several environments, so the
    /// flag keeps it idempotent.
    private static var coverCacheConfigured = false

    private static func configureCoverCache() {
        guard !coverCacheConfigured else { return }
        coverCacheConfigured = true
        URLCache.shared = URLCache(
            memoryCapacity: 32 * 1024 * 1024,
            diskCapacity: 256 * 1024 * 1024
        )
    }
}
