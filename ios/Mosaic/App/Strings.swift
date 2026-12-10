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
