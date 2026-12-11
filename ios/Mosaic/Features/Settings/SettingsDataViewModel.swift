import Foundation
import MosaicCore
import Observation

/// Settings → Data (IOS8a): export the §6 file and replace the collection from one.
///
/// Parsing, validation and the replace rules live in `MosaicCore`; this model only
/// sequences them for the screen and keeps the prepared import so the confirmation
/// can name its counts before anything is written.
@MainActor
@Observable
final class SettingsDataViewModel {
    struct PreparedExport: Equatable, Sendable {
        var data: Data
        var itemCount: Int
        var deletedCount: Int
    }

    enum Failure: Error, Equatable, Sendable {
        case export
        case invalidFile
        case futureVersion
        case store
        /// Nothing live to back up: the collection is empty or only tombstones.
        case emptyExport
        /// The file has no live items; it would wipe the collection.
        case emptyFile
    }

    private let transfer: any CollectionTransferring
    private(set) var isBusy = false
    private(set) var pendingImport: CollectionFile?
    private(set) var pendingSummary: ImportSummary?

    init(transfer: any CollectionTransferring) {
        self.transfer = transfer
    }

    /// Reads every stored row (tombstones included) and builds the file bytes.
    func prepareExport(now: Date = Date()) async -> Result<PreparedExport, Failure> {
        isBusy = true
        defer { isBusy = false }

        do {
            let file = try CollectionFile(items: try await transfer.storedItems(), exportedAt: now)
            return .success(
                PreparedExport(
                    data: try file.encoded(),
                    itemCount: file.items.count,
                    deletedCount: file.deletedCount
                )
            )
        } catch CollectionFileError.empty {
            return .failure(.emptyExport)
        } catch {
            return .failure(.export)
        }
    }

    /// Decodes and validates the whole file, then asks the store what would change.
    /// Nothing is written until `confirmImport()`.
    func prepareImport(data: Data) async -> Result<ImportSummary, Failure> {
        isBusy = true
        defer { isBusy = false }
        pendingImport = nil
        pendingSummary = nil

        let file: CollectionFile
        do {
            file = try CollectionFile.decode(data)
        } catch let error as CollectionFileError {
            switch error {
            case .unsupportedSchemaVersion: return .failure(.futureVersion)
            case .empty: return .failure(.emptyFile)
            default: return .failure(.invalidFile)
            }
        } catch {
            return .failure(.invalidFile)
        }

        do {
            let summary = try await transfer.previewImport(file)
            pendingImport = file
            pendingSummary = summary
            return .success(summary)
        } catch {
            return .failure(.store)
        }
    }

    /// Applies the prepared file. The store does the whole replace in one
    /// transaction, so a failure leaves the collection untouched.
    func confirmImport(now: Date = Date()) async -> Result<ImportSummary, Failure> {
        guard let file = pendingImport else { return .failure(.invalidFile) }
        isBusy = true
        defer { isBusy = false }

        do {
            let summary = try await transfer.replaceCollection(with: file, now: now)
            pendingImport = nil
            pendingSummary = nil
            return .success(summary)
        } catch {
            return .failure(.store)
        }
    }

    func cancelImport() {
        pendingImport = nil
        pendingSummary = nil
    }
}
