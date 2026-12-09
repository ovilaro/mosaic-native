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
///
/// Encoding is explicit because the envelope requires all seven members: a nil
/// cover or summary must appear as `null`, not disappear from the JSON.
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

    /// A safe fallback for a malformed or unreadable payload: render, never crash.
    public static let fallback = DisplaySnapshot(name: "No title", shortDesc: "")

    private enum CodingKeys: String, CodingKey {
        case name, shortDesc, thumbURL, coverURL, summary, storyInfo, itemInfo
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        shortDesc = try container.decode(String.self, forKey: .shortDesc)
        thumbURL = try container.decodeIfPresent(URL.self, forKey: .thumbURL)
        coverURL = try container.decodeIfPresent(URL.self, forKey: .coverURL)
        summary = try container.decodeIfPresent(String.self, forKey: .summary)
        storyInfo = try container.decodeIfPresent([LabeledValue].self, forKey: .storyInfo) ?? []
        itemInfo = try container.decodeIfPresent([LabeledValue].self, forKey: .itemInfo) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(shortDesc, forKey: .shortDesc)
        if let thumbURL { try container.encode(thumbURL, forKey: .thumbURL) } else { try container.encodeNil(forKey: .thumbURL) }
        if let coverURL { try container.encode(coverURL, forKey: .coverURL) } else { try container.encodeNil(forKey: .coverURL) }
        if let summary { try container.encode(summary, forKey: .summary) } else { try container.encodeNil(forKey: .summary) }
        try container.encode(storyInfo, forKey: .storyInfo)
        try container.encode(itemInfo, forKey: .itemInfo)
    }
}
