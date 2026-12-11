import Foundation

/// Everything that can be wrong with an export file (docs/data-contract.md §6).
///
/// Import is all or nothing: any one of these refuses the whole file and leaves the
/// database untouched, so the caller only has to show a message.
public enum CollectionFileError: Error, Equatable, Sendable {
    /// `format` is missing or not `mosaic-collection`.
    case wrongFormat(String?)
    /// `schemaVersion` is missing, not an integer, or not one this build understands.
    case unsupportedSchemaVersion(Int?)
    /// The envelope itself is not the expected shape (exportedAt, items, …).
    case malformedFile(String)
    /// One item is unusable. `index` is its position in `items`.
    case malformedItem(index: Int, reason: String)
    /// Two rows claim the same id.
    case duplicateID(UUID)
    /// `id` is not `UUIDv5(category, apiId)`, so the file and this device would
    /// disagree about which row an item is (docs/data-contract.md §3).
    case idMismatch(index: Int)
    /// A stored row cannot be exported as a valid item (identity or payload).
    case invalidRow(UUID, reason: String)
    /// No live items: an export would be a wipe file, and a file like that has
    /// nothing to import (docs/data-contract.md §6). Tombstone-only counts as empty.
    case empty
}

/// The §6 backup file: the only portable form of the collection.
///
/// It carries content (`payload`) and user-facing state (`status`, dates,
/// `detailState`, `deletedAt`) but never sync metadata (`rev`, `dirty`) and never
/// the sync key. Tombstones are included because a later merge needs them.
public struct CollectionFile: Equatable, Sendable {
    public static let format = "mosaic-collection"
    public static let currentSchemaVersion = 1

    public struct Item: Equatable, Sendable {
        public var id: UUID
        public var status: ItemStatus
        public var createdAt: Date
        public var modifiedAt: Date
        public var detailState: DetailState
        public var deletedAt: Date?
        public var payload: ItemPayload

        /// Identity derived from the payload during decode; validated with the file.
        public let category: ItemCategory
        public let apiId: String

        public init(_ item: MosaicCore.Item) throws {
            guard ItemID.make(category: item.category, apiId: item.apiId) == item.id else {
                throw CollectionFileError.invalidRow(item.id, reason: "identity")
            }
            do {
                try item.payload.validate()
            } catch {
                throw CollectionFileError.invalidRow(item.id, reason: "payload: \(error)")
            }

            id = item.id
            status = item.status
            createdAt = item.createdAt.wholeSeconds
            modifiedAt = item.modifiedAt.wholeSeconds
            detailState = item.detailState
            deletedAt = item.deletedAt?.wholeSeconds
            payload = item.payload
            category = item.category
            apiId = item.apiId
        }

        /// The domain row an import writes. `rev` survives from the local row;
        /// everything else (including `dirty`) follows the file or the import time.
        func makeItem(rev: Int64, now: Date) -> MosaicCore.Item {
            MosaicCore.Item(
                id: id,
                apiId: apiId,
                category: category,
                status: status,
                createdAt: createdAt,
                modifiedAt: modifiedAt,
                detailState: detailState,
                payload: payload,
                updatedAt: now,
                deletedAt: deletedAt,
                rev: rev,
                dirty: true
            )
        }

        /// Content equality, ignoring sync metadata. A second import of the same
        /// file must write nothing.
        func matches(_ local: MosaicCore.Item) -> Bool {
            status == local.status
                && createdAt == local.createdAt
                && modifiedAt == local.modifiedAt
                && detailState == local.detailState
                && deletedAt == local.deletedAt
                && payload.raw == local.payload.raw
        }
    }

    public var exportedAt: String
    public var items: [Item]

    /// Builds the file from stored rows, tombstones included. A row whose id and
    /// payload disagree, or whose payload is invalid, fails the export instead of
    /// producing a file this same app would refuse to import — and a collection
    /// with no live items is refused outright (docs/data-contract.md §6).
    public init(items: [MosaicCore.Item], exportedAt: Date = Date()) throws {
        guard items.contains(where: { $0.deletedAt == nil }) else {
            throw CollectionFileError.empty
        }
        self.exportedAt = Self.iso8601(exportedAt)
        self.items = try items.map(Item.init)
    }

    init(exportedAt: String, items: [Item]) {
        self.exportedAt = exportedAt
        self.items = items
    }

    public var liveItems: [Item] {
        items.filter { $0.deletedAt == nil }
    }

    public var deletedCount: Int {
        items.count - liveItems.count
    }

    // MARK: Encode

    /// Deterministic, human-readable JSON. Keys are sorted so a diff between two
    /// exports is readable; slashes in Open Library ids stay unescaped.
    public func encoded() throws -> Data {
        let object: [String: JSONValue] = [
            "format": .string(Self.format),
            "schemaVersion": .number(Decimal(Self.currentSchemaVersion)),
            "exportedAt": .string(exportedAt),
            "items": .array(items.map(\.json)),
        ]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(JSONValue.object(object))
    }

    // MARK: Decode

    /// Parses and validates the whole file. Any problem throws before a single row
    /// is written.
    public static func decode(_ data: Data) throws -> CollectionFile {
        let root: JSONValue
        do {
            root = try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            throw CollectionFileError.malformedFile("not JSON")
        }
        guard root.objectValue != nil else {
            throw CollectionFileError.malformedFile("top-level is not an object")
        }

        guard root["format"]?.stringValue == format else {
            throw CollectionFileError.wrongFormat(root["format"]?.stringValue)
        }
        guard let version = root["schemaVersion"]?.intValue else {
            throw CollectionFileError.unsupportedSchemaVersion(nil)
        }
        guard version == currentSchemaVersion else {
            throw CollectionFileError.unsupportedSchemaVersion(version)
        }
        guard let exportedAt = root["exportedAt"]?.stringValue, !exportedAt.isEmpty else {
            throw CollectionFileError.malformedFile("exportedAt")
        }
        guard let rawItems = root["items"]?.arrayValue else {
            throw CollectionFileError.malformedFile("items")
        }

        var items: [Item] = []
        var ids = Set<UUID>()
        items.reserveCapacity(rawItems.count)
        for (index, value) in rawItems.enumerated() {
            let item = try Item(json: value, index: index)
            guard ids.insert(item.id).inserted else {
                throw CollectionFileError.duplicateID(item.id)
            }
            items.append(item)
        }
        guard items.contains(where: { $0.deletedAt == nil }) else {
            throw CollectionFileError.empty
        }

        return CollectionFile(exportedAt: exportedAt, items: items)
    }

    // MARK: Helpers

    private static func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}

// MARK: - Item coding

extension CollectionFile.Item {
    init(json: JSONValue, index: Int) throws {
        guard json.objectValue != nil else {
            throw CollectionFileError.malformedItem(index: index, reason: "not an object")
        }
        guard let idText = json["id"]?.stringValue, let id = UUID(uuidString: idText) else {
            throw CollectionFileError.malformedItem(index: index, reason: "id")
        }
        guard
            let statusText = json["status"]?.stringValue,
            let status = ItemStatus(rawValue: statusText)
        else {
            throw CollectionFileError.malformedItem(index: index, reason: "status")
        }
        guard let createdAt = Self.date(json["createdAt"]) else {
            throw CollectionFileError.malformedItem(index: index, reason: "createdAt")
        }
        guard let modifiedAt = Self.date(json["modifiedAt"]) else {
            throw CollectionFileError.malformedItem(index: index, reason: "modifiedAt")
        }
        guard
            let stateText = json["detailState"]?.stringValue,
            let detailState = DetailState(rawValue: stateText)
        else {
            throw CollectionFileError.malformedItem(index: index, reason: "detailState")
        }
        let deletedValue = json["deletedAt"]
        let deletedAt: Date?
        if deletedValue == nil || deletedValue == .null {
            deletedAt = nil
        } else if let date = Self.date(deletedValue) {
            deletedAt = date
        } else {
            throw CollectionFileError.malformedItem(index: index, reason: "deletedAt")
        }
        guard let payloadValue = json["payload"], payloadValue.objectValue != nil else {
            throw CollectionFileError.malformedItem(index: index, reason: "payload")
        }

        var payload = ItemPayload(raw: payloadValue)
        do {
            try payload.validate()
            // `display` is derived data (§1.1), not user data: re-derive it rather
            // than trusting the file's snapshot, like every other write path. An
            // honest file yields the same snapshot, so a re-import still compares
            // equal; a stale or hand-edited one self-heals instead of landing in
            // the store.
            try payload.setDisplay(try DisplayDerivation.payload(payload))
        } catch {
            throw CollectionFileError.malformedItem(
                index: index,
                reason: "payload: \(error)"
            )
        }
        guard let category = payload.category, let apiId = payload.apiId else {
            throw CollectionFileError.malformedItem(index: index, reason: "category/apiId")
        }
        guard ItemID.make(category: category, apiId: apiId) == id else {
            throw CollectionFileError.idMismatch(index: index)
        }

        self.id = id
        self.status = status
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.detailState = detailState
        self.deletedAt = deletedAt
        self.payload = payload
        self.category = category
        self.apiId = apiId
    }

    var json: JSONValue {
        .object([
            "id": .string(id.uuidString),
            "status": .string(status.rawValue),
            "createdAt": .number(Decimal(createdAt.timeIntervalSince1970)),
            "modifiedAt": .number(Decimal(modifiedAt.timeIntervalSince1970)),
            "detailState": .string(detailState.rawValue),
            "deletedAt": deletedAt.map { .number(Decimal($0.timeIntervalSince1970)) } ?? .null,
            "payload": payload.raw,
        ])
    }

    /// JSON has one numeric type; `Double` keeps fractional seconds exact enough for
    /// the same file to be imported twice with no change. §6 timestamps are whole
    /// seconds, so sub-second noise is dropped here: a hand-made file and our own
    /// stores then agree, which keeps a second import a no-op.
    private static func date(_ value: JSONValue?) -> Date? {
        guard let seconds = value?.doubleValue, seconds.isFinite else { return nil }
        return Date(timeIntervalSince1970: seconds).wholeSeconds
    }
}

extension Date {
    /// The §6 timestamp granularity. Every stored date is a whole second so an
    /// export is readable and diffable (a `Date()` carries binary-expansion noise
    /// like `1765500000.1234561024`), and a re-import compares equal.
    var wholeSeconds: Date {
        Date(timeIntervalSince1970: timeIntervalSince1970.rounded(.down))
    }
}
