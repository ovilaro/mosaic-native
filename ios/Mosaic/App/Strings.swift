import Foundation
import MosaicCore

/// Every user-visible string in the app (docs/ios-plan.md §2). English only for
/// v1; keeping them in one place makes a later String Catalog migration cheap.
enum Strings {
    static let appName = "Mosaic"

    // Tabs
    static let notStarted = "Not Started"
    static let inProgress = "In Progress"
    static let finished = "Finished"
    static let settings = "Settings"

    static func statusTitle(_ status: ItemStatus) -> String {
        switch status {
        case .notStarted: notStarted
        case .inProgress: inProgress
        case .finished: finished
        }
    }

    // Categories
    static func categoryName(_ category: ItemCategory) -> String {
        switch category {
        case .game: "Games"
        case .book: "Books"
        }
    }

    // Sort order, shown verbatim in the menu
    static func orderName(_ order: ItemOrder) -> String {
        switch order {
        case .addedAsc: "Sort by date added ascending"
        case .addedDesc: "Sort by date added descending"
        case .modifiedAsc: "Sort by date modified ascending"
        case .modifiedDesc: "Sort by date modified descending"
        }
    }

    // Collection
    static let emptyTitle = "Nothing here yet"
    static let emptyDescription = "Games and books you add will appear on this shelf."
    static let filteredEmptyTitle = "Nothing matches your filters"
    static let filteredEmptyDescription =
        "Turn a category back on to see the rest of this shelf."
    static let clearFilters = "Clear Filters"
    static let addItem = "Add a Game or Book"
    static let collectionErrorTitle = "This shelf couldn't load"
    static let collectionErrorMessage = """
        Something went wrong while reading your collection. Your items are safe on \
        this device; try again.
        """

    // Collection toolbar
    static let sort = "Sort"
    static let filterCategories = "Categories to show"
    static let filterActive = "Filter active"
    static let done = "Done"
    static let selected = "Selected"
    static let notSelected = "Not selected"

    // Covers
    static let cover = "Cover"
    static let noCover = "No cover"

    // Detail (IOS7)
    static let itemDetailTitle = "Item"
    static let status = "Status"
    static let loadingDetails = "Loading details…"
    static let detailLoadFailed = "Couldn't load the details."
    static let detailReadFailedTitle = "This item couldn't load"
    static let detailReadFailedMessage = """
        Your collection is safe on this device. Try again, and if it keeps \
        happening, restart the app.
        """
    static let itemMissingTitle = "This item is no longer here"
    static let itemMissingMessage = "It may have been deleted on another device."
    static let deleteItem = "Delete Item"
    static let deleteTitle = "Delete this item?"
    static let delete = "Delete"
    static let deleteFailedTitle = "Couldn't delete that item"
    static let deleteFailedMessage =
        "The item is still in your collection. Please try again."
    static let statusFailedTitle = "Couldn't change the status"
    static let statusFailedMessage = "The status was not changed. Please try again."
    static let share = "Share"

    static func deleteMessage(_ name: String) -> String {
        "This removes \(name) from your collection on this device."
    }

    // Search (IOS6)
    static let searchTitle = "Search"
    static let searchPrompt = "Search games and books"
    static let searchHint =
        "Find a game on IGDB or a book on Open Library, then add it to this shelf."
    static let recentSearches = "Recent Searches"
    static let clear = "Clear"
    static let searching = "Searching…"
    static let loadMore = "Load More"
    static let searchFailedGeneric = "The service returned an error."
    static let addedSetFailed =
        "Couldn't check which results are already in your collection."
    static let addToCollection = "Add to collection"
    static let removeFromCollection = "Remove from collection"
    static let removeTitle = "Remove from collection?"
    static let remove = "Remove"
    static let cancel = "Cancel"
    static let ok = "OK"
    static let addFailedTitle = "Couldn't add that item"
    static let addFailedMessage = "Your collection was not changed. Please try again."
    static let removeFailedTitle = "Couldn't remove that item"
    static let removeFailedMessage =
        "The item is still in your collection. Please try again."

    static func searchSourceFailed(_ name: String) -> String {
        "\(name) results didn't load."
    }

    static func removeMessage(_ name: String) -> String {
        "This removes \(name) from your collection on this device."
    }

    static func scopeName(_ scope: SearchScope) -> String {
        switch scope {
        case .all: "All"
        case .games: "Games"
        case .books: "Books"
        }
    }

    // Settings
    static let appearance = "Appearance"
    static let theme = "Theme"
    static let about = "About"
    static let version = "Version"
    static let versionUnavailable = "—"

    // Settings: About (IOS8a)
    static let aboutMosaic = "About Mosaic"
    static let madeByAuthor = "Made by Oriol Vilaró"
    static let sourceCode = "Source Code"
    static let copyright = "© 2026 Oriol Vilaró · AGPL-3.0"
    static let aboutBlurb = """
        A quiet shelf for the games you play and the books you read. It works \
        offline, and your collection stays on this device.
        """
    static let build = "Build"
    static let poweredByIGDB = "Powered by IGDB"
    static let openLibraryAttribution = "Book data from Open Library"
    static let agpl = "GNU AGPL-3.0"
    static let acknowledgements = "Acknowledgements"
    static let privacyPolicy = "Privacy Policy"
    static let acknowledgementUnavailable = "The licence text is unavailable in this build."

    static let igdbURL = URL(string: "https://www.igdb.com")
    static let openLibraryURL = URL(string: "https://openlibrary.org")
    static let agplURL = URL(string: "https://www.gnu.org/licenses/agpl-3.0.html")
    static let repositoryURL = URL(string: "https://github.com/ovilaro/mosaic-native")
    /// The canonical policy, hosted from `site/privacy/` by GitHub Pages (round 2
    /// #3). The same URL goes into App Store Connect's Privacy Policy field.
    static let privacyPolicyURL = URL(
        string: "https://ovilaro.github.io/mosaic-native/privacy/"
    )
    static let privacyOnline = "Read the full policy online"
    static let privacyOnlineNote = """
        The hosted page is the canonical version and carries the contact address.
        """

    // Settings: Data (IOS8a)
    static let data = "Data"
    static let exportCollection = "Export Collection"
    static let importCollection = "Import Collection"
    static let dataFooter = """
        Backups are plain JSON. They contain your collection and never your sync key.
        """
    static let exportCompleteTitle = "Collection Exported"
    static let importTitle = "Replace your collection?"
    static let replace = "Replace"
    static let importCompleteTitle = "Collection Imported"
    static let exportFailedTitle = "Couldn't export your collection"
    static let exportFailedMessage = "Your collection was not changed. Please try again."
    static let importFailedTitle = "Couldn't import that file"
    static let importInvalidFileMessage =
        "This isn't a valid Mosaic collection file. Nothing was changed."
    static let importFutureVersionMessage = """
        This backup was made by a newer version of Mosaic. Nothing was changed.
        """
    static let importReadFailedMessage =
        "That file couldn't be read. Nothing was changed."
    static let exportEmptyTitle = "Nothing to export"
    static let exportEmptyMessage = """
        Your collection is empty, so there is nothing to export.
        """
    static let importEmptyTitle = "Nothing to import"
    static let importEmptyMessage = """
        This file has no items to import. Nothing was changed.
        """
    static let importStoreFailedMessage = """
        Your collection couldn't be read or replaced. Nothing was changed. Please try again.
        """

    static func exportCompleteMessage(_ count: Int, _ deleted: Int) -> String {
        "Exported \(count) items (\(deleted) deleted)."
    }

    static func importMessage(
        _ summary: ImportSummary,
        itemCount: Int,
        deletedCount: Int
    ) -> String {
        """
        This file has \(itemCount) items (\(deletedCount) deleted).

        Added: \(summary.added)
        Replaced: \(summary.replaced)
        Removed: \(summary.removed)

        Items that are not in the file are removed. This cannot be undone.
        """
    }

    static func importCompleteMessage(_ summary: ImportSummary) -> String {
        "\(summary.added) added, \(summary.replaced) replaced, \(summary.removed) removed."
    }

    // Privacy (IOS8a)
    static let privacyIntro = """
        Mosaic keeps your collection on this device. It has no account, no analytics \
        and no tracking.
        """
    static let privacyCollectionTitle = "Your collection"
    static let privacyCollectionBody = """
        Games, books, statuses, dates and recent searches are stored in a database on \
        this device. An export file is created only when you ask for one, and Mosaic \
        never uploads it.
        """
    static let privacyCoversTitle = "Covers and search"
    static let privacyCoversBody = """
        Cover images and search results come from IGDB and Open Library. Those services \
        receive the request needed to answer, including your IP address and the app's \
        user agent, under their own privacy terms.
        """
    static let privacySyncTitle = "Sync"
    static let privacySyncBody = """
        This version has no account and no sync service. When sync arrives it will be \
        optional and end-to-end encrypted, so the service will never receive readable \
        collection content.
        """
    static let privacyDeletionTitle = "Deleting your data"
    static let privacyDeletionBody = """
        Deleting an item removes it from this device. Deleting the app removes the whole \
        collection from this device. Backup files you saved elsewhere are yours to keep \
        or delete.
        """

    static func themeName(_ preference: ThemePreference) -> String {
        switch preference {
        case .white: "White"
        case .black: "Black"
        case .device: "System"
        }
    }

    // Bootstrap
    static let loading = "Loading your collection…"
    static let bootstrapTitle = "Mosaic couldn't start"
    static let bootstrapMessage = """
        Your collection couldn't be opened. Nothing has been deleted. Try again, \
        and if it keeps happening, restart the app.
        """
    static let retry = "Try Again"
}
