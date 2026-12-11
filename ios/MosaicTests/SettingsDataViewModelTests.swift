import Foundation
import MosaicCore
import XCTest

@testable import Mosaic

/// IOS8a Settings → Data: the view model sequences export, preview and replace.
/// The replace rules themselves are covered by `CollectionFileTests` in the core
/// package, against the shared vectors.
@MainActor
final class SettingsDataViewModelTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_765_500_000)

    func testPreparingAnExportIncludesTombstonesAndCounts() async throws {
        var tombstone = try TestItems.game(apiId: "tomb-1", name: "Gone")
        tombstone.deletedAt = now
        let stub = TransferStub(items: [try TestItems.game(apiId: "live-1", name: "Here"), tombstone])
        let model = SettingsDataViewModel(transfer: stub)

        let prepared = try await model.prepareExport(now: now).get()

        XCTAssertEqual(prepared.itemCount, 2)
        XCTAssertEqual(prepared.deletedCount, 1)
        let file = try CollectionFile.decode(prepared.data)
        XCTAssertEqual(file.items.count, 2)
        XCTAssertEqual(file.deletedCount, 1)
        XCTAssertFalse(model.isBusy)
    }

    func testAnExportFailureIsReportedWithoutADocument() async {
        let stub = TransferStub(items: [], storedItemsError: TestError.store)
        let model = SettingsDataViewModel(transfer: stub)

        let result = await model.prepareExport(now: now)

        XCTAssertEqual(result.failure, .export)
    }

    func testAnEmptyCollectionCannotBeExported() async {
        let model = SettingsDataViewModel(transfer: TransferStub(items: []))

        let result = await model.prepareExport(now: now)

        XCTAssertEqual(result.failure, .emptyExport)
    }

    func testAnExportOfOnlyTombstonesIsRefused() async throws {
        var tombstone = try TestItems.game(apiId: "tomb-1", name: "Gone")
        tombstone.deletedAt = now
        let model = SettingsDataViewModel(transfer: TransferStub(items: [tombstone]))

        let result = await model.prepareExport(now: now)

        XCTAssertEqual(result.failure, .emptyExport)
    }

    func testAFileWithNoLiveItemsIsRefused() async {
        let empty = Data("""
            {"format":"mosaic-collection","schemaVersion":1,"exportedAt":"x","items":[]}
            """.utf8)
        let stub = TransferStub(items: [])
        let model = SettingsDataViewModel(transfer: stub)

        let result = await model.prepareImport(data: empty)

        XCTAssertEqual(result.failure, .emptyFile)
        XCTAssertNil(model.pendingImport)
        let previewCount = await stub.previewCount
        XCTAssertEqual(previewCount, 0)
    }

    func testPreparingAnImportPreviewsWithoutWriting() async throws {
        let incoming = try TestItems.game(apiId: "new-1", name: "New")
        let data = try CollectionFile(items: [incoming], exportedAt: now).encoded()
        let stub = TransferStub(items: [])
        let model = SettingsDataViewModel(transfer: stub)

        let summary = try await model.prepareImport(data: data).get()

        XCTAssertEqual(summary, ImportSummary(added: 1, replaced: 0, removed: 0))
        let replaceCount = await stub.replaceCount
        XCTAssertEqual(replaceCount, 0)
        XCTAssertNotNil(model.pendingImport)
        XCTAssertEqual(model.pendingSummary, summary)
    }

    func testConfirmingAnImportReturnsTheStoreSummaryAndClearsThePrompt() async throws {
        let incoming = try TestItems.game(apiId: "new-1", name: "New")
        let data = try CollectionFile(items: [incoming], exportedAt: now).encoded()
        let expected = ImportSummary(added: 4, replaced: 5, removed: 6)
        let stub = TransferStub(items: [], replaceSummary: expected)
        let model = SettingsDataViewModel(transfer: stub)
        _ = try await model.prepareImport(data: data).get()

        let summary = try await model.confirmImport(now: now).get()

        XCTAssertEqual(summary, expected)
        let replaceCount = await stub.replaceCount
        XCTAssertEqual(replaceCount, 1)
        XCTAssertNil(model.pendingImport)
        XCTAssertNil(model.pendingSummary)
    }

    func testAnInvalidFileNeverReachesTheStore() async {
        let stub = TransferStub(items: [])
        let model = SettingsDataViewModel(transfer: stub)

        let result = await model.prepareImport(data: Data("{}".utf8))

        XCTAssertEqual(result.failure, .invalidFile)
        XCTAssertNil(model.pendingImport)
        let previewCount = await stub.previewCount
        let replaceCount = await stub.replaceCount
        XCTAssertEqual(previewCount, 0)
        XCTAssertEqual(replaceCount, 0)
    }

    func testAFutureSchemaVersionHasItsOwnMessage() async {
        let data = Data("""
            {"format":"mosaic-collection","schemaVersion":2,"exportedAt":"x","items":[]}
            """.utf8)
        let model = SettingsDataViewModel(transfer: TransferStub(items: []))

        let result = await model.prepareImport(data: data)

        XCTAssertEqual(result.failure, .futureVersion)
        XCTAssertNil(model.pendingImport)
    }

    func testCancellingAnImportDropsThePreparedFile() async throws {
        let incoming = try TestItems.game(apiId: "new-1", name: "New")
        let data = try CollectionFile(items: [incoming], exportedAt: now).encoded()
        let model = SettingsDataViewModel(transfer: TransferStub(items: []))
        _ = try await model.prepareImport(data: data).get()

        model.cancelImport()

        XCTAssertNil(model.pendingImport)
        XCTAssertNil(model.pendingSummary)
    }

    // MARK: Shipped resources

    func testTheAcknowledgementTextsAreInTheAppBundle() {
        for acknowledgement in Acknowledgements.all {
            let text = Acknowledgements.text(for: acknowledgement)
            XCTAssertNotEqual(
                text,
                Strings.acknowledgementUnavailable,
                "\(acknowledgement.resource).txt is missing from the app bundle"
            )
            XCTAssertFalse(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
}

private enum TestError: Error, Equatable {
    case store
}

/// A tiny store stand-in: the real replace logic is a core test concern.
private actor TransferStub: CollectionTransferring {
    private let items: [Item]
    private let storedItemsError: (any Error)?
    private let replaceSummary: ImportSummary?
    private(set) var previewCount = 0
    private(set) var replaceCount = 0

    init(
        items: [Item],
        storedItemsError: (any Error)? = nil,
        replaceSummary: ImportSummary? = nil
    ) {
        self.items = items
        self.storedItemsError = storedItemsError
        self.replaceSummary = replaceSummary
    }

    func storedItems() async throws -> [Item] {
        if let storedItemsError { throw storedItemsError }
        return items
    }

    func previewImport(_ file: CollectionFile) async throws -> ImportSummary {
        previewCount += 1
        return ImportSummary(file: file, current: items)
    }

    func replaceCollection(
        with file: CollectionFile,
        now: Date
    ) async throws -> ImportSummary {
        replaceCount += 1
        return replaceSummary ?? ImportSummary(file: file, current: items)
    }
}

private extension Result {
    var failure: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
