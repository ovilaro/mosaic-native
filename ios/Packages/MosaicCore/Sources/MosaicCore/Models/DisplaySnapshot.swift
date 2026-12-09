import Foundation

/// One row of `display.storyInfo` or `display.itemInfo`.
///
/// An ordered pair, never a dictionary: order is part of the contract and Kotlin
/// maps do not preserve insertion order (docs/data-contract.md §1.1).
public struct LabeledValue: Codable, Hashable, Sendable {
    public var label: String
    public var value: String

    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }
}

/// The derived snapshot stored inside every payload (docs/data-contract.md §1.1).
///
/// It is computed at write time and recomputed whenever the payload changes, so a
/// view never walks the raw JSON. `name` and `shortDesc` are never nil; a missing
/// cover and a missing summary are nil and the UI shows its placeholder/omits the
/// section.
public struct DisplaySnapshot: Codable, Hashable, Sendable {
    public var name: String
    public var shortDesc: String
    public var thumbURL: URL?
    public var coverURL: URL?
    public var summary: String?
    public var storyInfo: [LabeledValue]
    public var itemInfo: [LabeledValue]

    public init(
        name: String,
        shortDesc: String,
        thumbURL: URL? = nil,
        coverURL: URL? = nil,
        summary: String? = nil,
        storyInfo: [LabeledValue] = [],
        itemInfo: [LabeledValue] = []
    ) {
        self.name = name
        self.shortDesc = shortDesc
        self.thumbURL = thumbURL
        self.coverURL = coverURL
        self.summary = summary
        self.storyInfo = storyInfo
        self.itemInfo = itemInfo
    }
}
