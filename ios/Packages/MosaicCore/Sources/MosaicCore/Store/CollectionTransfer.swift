import Foundation

/// The user-facing result of a replace-on-import (docs/data-contract.md §6).
///
/// The counts describe the live set: *added* rows become visible, *removed* rows
/// leave it (tombstoned), and *replaced* rows stay visible with different content.
/// A tombstone that is already local and absent from the file is neither.
public struct ImportSummary: Equatable, Sendable {
    public var added: Int
    public var replaced: Int
    public var removed: Int

    public init(added: Int, replaced: Int, removed: Int) {
        self.added = added
        self.replaced = replaced
        self.removed = removed
    }

    /// What an import of `file` over `current` would report. Used for the
    /// confirmation *before* the write and for the result after it, so the two can
    /// never disagree.
    public init(file: CollectionFile, current: [Item]) {
        let currentByID = Dictionary(
            current.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let currentLive = Set(current.filter { $0.deletedAt == nil }.map(\.id))
        let fileLive = Set(file.liveItems.map(\.id))

        added = fileLive.subtracting(currentLive).count
        removed = currentLive.subtracting(fileLive).count
        replaced = file.liveItems.reduce(into: 0) { count, fileItem in
            guard let local = currentByID[fileItem.id], local.deletedAt == nil else { return }
            if !fileItem.matches(local) { count += 1 }
        }
    }
}

/// The store API the Settings → Data section uses: read every row (tombstones
/// included) for export, and replace the collection from a validated file.
///
/// Separate from `ItemRepository` so feature view models that only need the shelf
/// never grow an export dependency.
public protocol CollectionTransferring: Sendable {
    /// Every stored row, tombstones included, in a deterministic order. Strict:
    /// an unreadable row throws instead of silently leaving the export short.
    func storedItems() async throws -> [Item]

    /// Added / replaced / removed for this file, without writing anything.
    func previewImport(_ file: CollectionFile) async throws -> ImportSummary

    /// Applies the §6 replace rules in one transaction. Nothing is hard-deleted.
    func replaceCollection(with file: CollectionFile, now: Date) async throws -> ImportSummary
}

public extension CollectionTransferring {
    func previewImport(_ file: CollectionFile) async throws -> ImportSummary {
        ImportSummary(file: file, current: try await storedItems())
    }

    func replaceCollection(with file: CollectionFile) async throws -> ImportSummary {
        try await replaceCollection(with: file, now: Date())
    }
}
