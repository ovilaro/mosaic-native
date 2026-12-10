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
    static let refreshDate = "Refresh Date"
    static let refreshDateInfoLabel = "About Refresh Date"
    static let refreshDateInfo = """
        This updates the modification date to now, so the item moves to the top \
        when you sort by date modified. The item's content does not change.
        """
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
    static let refreshFailedTitle = "Couldn't refresh the date"
    static let refreshFailedMessage = "The date was not changed. Please try again."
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
    static let syncOptional = "Sync is optional. Your collection works offline."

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
