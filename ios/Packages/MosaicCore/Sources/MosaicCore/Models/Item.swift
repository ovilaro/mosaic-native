import Foundation

/// One collection row. Typed columns for querying, the JSON payload for content
/// (docs/data-contract.md §4); the display snapshot lives inside the payload.
public struct Item: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var apiId: String
    public var category: ItemCategory
    public var status: ItemStatus
    public var createdAt: Date
    public var modifiedAt: Date
    public var detailState: DetailState
    public var payload: ItemPayload
    public var updatedAt: Date
    public var deletedAt: Date?
    public var rev: Int64
    public var dirty: Bool

    public init(
        id: UUID,
        apiId: String,
        category: ItemCategory,
        status: ItemStatus,
        createdAt: Date,
        modifiedAt: Date,
        detailState: DetailState,
        payload: ItemPayload,
        updatedAt: Date,
        deletedAt: Date? = nil,
        rev: Int64 = 0,
        dirty: Bool = true
    ) {
        self.id = id
        self.apiId = apiId
        self.category = category
        self.status = status
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.detailState = detailState
        self.payload = payload
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.rev = rev
        self.dirty = dirty
    }

    /// The only place a view reads names, covers and metadata from.
    public var display: DisplaySnapshot {
        payload.display
    }

    /// A new, unsynced item: deterministic id, `rev = 0`, `dirty = 1`.
    /// Books default to `.pending` (their work/edition details arrive after
    /// search); games default to `.complete`.
    public static func make(
        payload: ItemPayload,
        status: ItemStatus = .notStarted,
        detailState: DetailState? = nil,
        now: Date = Date()
    ) throws -> Item {
        try payload.validate()
        guard let category = payload.category, let apiId = payload.apiId, !apiId.isEmpty else {
            throw PayloadError.malformedEnvelope("category/apiId")
        }
        // A book from search still needs its work/edition; a game arrives complete.
        let resolvedDetailState = detailState ?? (category == .book ? .pending : .complete)
        return Item(
            id: ItemID.make(category: category, apiId: apiId),
            apiId: apiId,
            category: category,
            status: status,
            createdAt: now,
            modifiedAt: now,
            detailState: resolvedDetailState,
            payload: payload,
            updatedAt: now,
            deletedAt: nil,
            rev: 0,
            dirty: true
        )
    }

    /// Recomputes `display` from the payload and writes it back: detail arrival,
    /// import and merges all go through here.
    public mutating func recomputeDisplay() throws {
        let snapshot = try DisplayDerivation.payload(payload)
        try payload.setDisplay(snapshot)
    }
}
