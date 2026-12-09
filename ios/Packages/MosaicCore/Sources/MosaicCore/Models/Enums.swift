import Foundation

/// Enumerations shared by the app and the store. Raw values are the Flutter enum
/// names, frozen by docs/data-contract.md §2; never renumber or rename them.
///
/// They are stored in TEXT columns and in JSON, so they stay portable across iOS,
/// Android, the export format and the sync service.

public enum ItemCategory: String, Codable, CaseIterable, Sendable {
    case game
    case book

    public var displayName: String {
        switch self {
        case .game: "Games"
        case .book: "Books"
        }
    }
}

public enum ItemStatus: String, Codable, CaseIterable, Sendable {
    case notStarted
    case inProgress
    case finished

    public var displayName: String {
        switch self {
        case .notStarted: "Not Started"
        case .inProgress: "In Progress"
        case .finished: "Finished"
        }
    }
}

public enum DetailState: String, Codable, CaseIterable, Sendable {
    case pending
    case complete
    case failed
}

/// Settings only; device-local and never synced (docs/data-contract.md §2).
public enum ItemOrder: String, Codable, CaseIterable, Sendable {
    case addedAsc
    case addedDesc
    case modifiedAsc
    case modifiedDesc

    public var displayName: String {
        switch self {
        case .addedAsc: "Sort by date added ascending"
        case .addedDesc: "Sort by date added descending"
        case .modifiedAsc: "Sort by date modified ascending"
        case .modifiedDesc: "Sort by date modified descending"
        }
    }
}

/// Settings only; device-local and never synced (docs/data-contract.md §2).
public enum ThemePreference: String, Codable, CaseIterable, Sendable {
    case white
    case black
    case device

    public var displayName: String {
        switch self {
        case .white: "White"
        case .black: "Black"
        case .device: "System"
        }
    }
}
