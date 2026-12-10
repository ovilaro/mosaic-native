import MosaicCore
import UIKit
import XCTest

@testable import Mosaic

/// The IOS7 detail state machine (docs/ios-plan.md §9.6; parity.md rows 11–13):
/// pending → complete, failed → retry → complete, and every action surfaces a
/// typed failure instead of crashing or leaving the UI stale. No network, no store.
@MainActor
final class DetailViewModelTests: XCTestCase {
    // MARK: States

    func testACompleteGameShowsContentWithoutADetailRequest() async throws {
        let item = try DetailTestItems.game()
        let repository = DetailStubRepository(items: [item])
        let service = DetailStubService(outcomes: [])
        let model = makeModel(item: item, repository: repository, service: service)

        await model.load()

        XCTAssertEqual(model.phase, .complete)
        XCTAssertNil(model.failure)
        XCTAssertEqual(model.item, item)
        let calls = await service.calls
        XCTAssertTrue(calls.isEmpty)
    }

    func testAPendingBookLoadsWorkAndEditionThenCompletes() async throws {
        let item = try DetailTestItems.book(withEdition: true)
        let repository = DetailStubRepository(items: [item])
        let service = DetailStubService(outcomes: [.success(DetailTestItems.detail)])
        let model = makeModel(item: item, repository: repository, service: service)

        await model.load()

        XCTAssertEqual(model.phase, .complete)
        let calls = await service.calls
        XCTAssertEqual(
            calls,
            [
                DetailStubService.Call(
                    workOLID: DetailTestItems.bookOLID,
                    editionOLID: DetailTestItems.editionOLID
                )
            ]
        )

        let updates = await repository.detailUpdates
        XCTAssertEqual(updates.count, 1)
        XCTAssertEqual(updates.first?.state, .complete)
        XCTAssertEqual(
            updates.first?.payload.raw["book"]?["work"]?["key"],
            .string("/works/\(DetailTestItems.bookOLID)")
        )
        XCTAssertEqual(updates.first?.payload.raw["book"]?["edition"]?["key"],
                       .string("/books/\(DetailTestItems.editionOLID)"))

        // The screen updates from the same write; no read-back is required.
        XCTAssertEqual(model.item?.detailState, .complete)
        XCTAssertEqual(model.item?.display.summary, "A summary")
        XCTAssertEqual(
            model.item?.display.itemInfo.first,
            LabeledValue(label: "Publishers", value: "Chilton Books")
        )
    }

    func testAPendingBookWithoutKeysIsMarkedCompleteWithoutARequest() async throws {
        let item = try DetailTestItems.game(detailState: .pending)
        let repository = DetailStubRepository(items: [item])
        let service = DetailStubService()
        let model = makeModel(item: item, repository: repository, service: service)

        await model.load()

        XCTAssertEqual(model.phase, .complete)
        let calls = await service.calls
        XCTAssertTrue(calls.isEmpty)
        let updates = await repository.stateUpdates
        XCTAssertEqual(
            updates,
            [DetailStubRepository.StateUpdate(id: item.id, state: .complete)]
        )
    }

    func testAFailedDetailStaysFailedWithRetryAndKeepsTheContentUsable() async throws {
        let item = try DetailTestItems.book()
        let repository = DetailStubRepository(items: [item])
        let service = DetailStubService(
            outcomes: [.failure(.timeout), .success(DetailTestItems.detail)]
        )
        let model = makeModel(item: item, repository: repository, service: service)

        await model.load()

        // parity.md row 12: the pending flag is never silently cleared; the row
        // becomes failed, the banner offers Retry, and the old content remains.
        XCTAssertEqual(model.phase, .failed)
        XCTAssertEqual(model.failure, .details(.timeout))
        XCTAssertEqual(model.item?.detailState, .failed)
        XCTAssertEqual(model.item?.display.name, "Dune")
        let stateUpdates = await repository.stateUpdates
        XCTAssertEqual(
            stateUpdates,
            [DetailStubRepository.StateUpdate(id: item.id, state: .failed)]
        )

        await model.retry()

        XCTAssertEqual(model.phase, .complete)
        XCTAssertNil(model.failure)
        XCTAssertEqual(model.item?.detailState, .complete)
        XCTAssertEqual(model.item?.display.summary, "A summary")
        let calls = await service.calls
        XCTAssertEqual(calls.count, 2)
        let detailUpdates = await repository.detailUpdates
        XCTAssertEqual(detailUpdates.count, 1)
    }

    func testAStoredFailedItemDoesNotFetchUntilRetryIsTapped() async throws {
        let item = try DetailTestItems.book(detailState: .failed)
        let repository = DetailStubRepository(items: [item])
        let service = DetailStubService(outcomes: [.success(DetailTestItems.detail)])
        let model = makeModel(item: item, repository: repository, service: service)

        await model.load()

        XCTAssertEqual(model.phase, .failed)
        let callsBeforeRetry = await service.calls
        XCTAssertTrue(callsBeforeRetry.isEmpty)

        await model.retry()

        XCTAssertEqual(model.phase, .complete)
        let callsAfterRetry = await service.calls
        XCTAssertEqual(callsAfterRetry.count, 1)
    }

    func testAStoreReadFailureShowsRetryAndRecovers() async throws {
        let item = try DetailTestItems.game()
        let repository = DetailStubRepository(items: [item])
        let service = DetailStubService()
        let model = makeModel(item: item, repository: repository, service: service)
        await repository.setReadError(.store)

        await model.load()

        XCTAssertEqual(model.phase, .failed)
        XCTAssertEqual(model.failure, .store)
        XCTAssertNil(model.item)

        await repository.setReadError(nil)
        await model.retry()

        XCTAssertEqual(model.phase, .complete)
        XCTAssertEqual(model.item, item)
    }

    func testAMissingRowShowsTheGoneState() async throws {
        let item = try DetailTestItems.game()
        let repository = DetailStubRepository(items: [])
        let service = DetailStubService()
        let model = makeModel(item: item, repository: repository, service: service)

        await model.load()

        XCTAssertEqual(model.phase, .missing)
        XCTAssertNil(model.item)
    }

    // MARK: Actions

    func testStatusChangesPersistAndAFailureRevertsThePicker() async throws {
        let item = try DetailTestItems.game()
        let repository = DetailStubRepository(items: [item])
        let service = DetailStubService()
        let model = makeModel(item: item, repository: repository, service: service)
        await model.load()

        await model.setStatus(.finished)

        XCTAssertEqual(model.item?.status, .finished)
        XCTAssertEqual(model.statusRevision, 1)
        let updates = await repository.statusUpdates
        XCTAssertEqual(
            updates,
            [DetailStubRepository.StatusUpdate(id: item.id, status: .finished)]
        )

        await repository.setStatusError(.store)
        await model.setStatus(.notStarted)

        XCTAssertEqual(model.item?.status, .finished)
        XCTAssertEqual(model.actionFailure, .status)

        model.dismissActionFailure()
        XCTAssertNil(model.actionFailure)
    }

    func testRefreshDateMovesTheDateAndAFailureRevertsIt() async throws {
        let item = try DetailTestItems.game()
        let repository = DetailStubRepository(items: [item])
        let service = DetailStubService()
        let model = makeModel(item: item, repository: repository, service: service)
        await model.load()
        let originalDate = try XCTUnwrap(model.item?.modifiedAt)

        await model.refreshDate()

        let touched = await repository.touches
        XCTAssertEqual(touched, [item.id])
        let refreshedDate = try XCTUnwrap(model.item?.modifiedAt)
        XCTAssertGreaterThan(refreshedDate, originalDate)

        let afterSuccess = refreshedDate
        await repository.setTouchError(.store)
        await model.refreshDate()

        XCTAssertEqual(model.actionFailure, .refresh)
        XCTAssertEqual(model.item?.modifiedAt, afterSuccess)
    }

    func testDeleteRemovesTheRowAndSignalsDismissal() async throws {
        let item = try DetailTestItems.game()
        let repository = DetailStubRepository(items: [item])
        let service = DetailStubService()
        let model = makeModel(item: item, repository: repository, service: service)
        await model.load()

        await model.delete()

        XCTAssertTrue(model.didDelete)
        let deleted = await repository.deletes
        XCTAssertEqual(deleted, [item.id])
    }

    func testAFailedDeleteKeepsTheScreenAndShowsTheAlert() async throws {
        let item = try DetailTestItems.game()
        let repository = DetailStubRepository(items: [item])
        let service = DetailStubService()
        let model = makeModel(item: item, repository: repository, service: service)
        await model.load()
        await repository.setDeleteError(.store)

        await model.delete()

        XCTAssertFalse(model.didDelete)
        XCTAssertEqual(model.actionFailure, .delete)
        XCTAssertEqual(model.item, item)
    }

    // MARK: Share prefetch

    func testAPrefetchedCoverBecomesTheShareImage() async throws {
        let item = try DetailTestItems.game(
            coverURL: "//images.example.com/t_thumb/cover.jpg"
        )
        let repository = DetailStubRepository(items: [item])
        let images = DetailStubImages(outcome: .data(try Self.makeJPEG()))
        let model = makeModel(
            item: item,
            repository: repository,
            service: DetailStubService(),
            images: images
        )

        await model.load()

        let ready = await waitUntil { model.shareImage != nil }
        XCTAssertTrue(ready)
        XCTAssertEqual(model.shareImage?.prefix(2), Data([0xFF, 0xD8]))
        let calls = await images.calls
        XCTAssertEqual(calls, 1)
    }

    func testAFailedCoverPrefetchLeavesTheShareTextOnly() async throws {
        let item = try DetailTestItems.game(
            coverURL: "//images.example.com/t_thumb/cover.jpg"
        )
        let repository = DetailStubRepository(items: [item])
        let images = DetailStubImages(outcome: .failure)
        let model = makeModel(
            item: item,
            repository: repository,
            service: DetailStubService(),
            images: images
        )

        await model.load()

        // The prefetch task runs alongside the screen; give it time to fail.
        let finished = await waitUntil {
            if case .complete = model.phase { return true }
            return false
        }
        XCTAssertTrue(finished)
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(model.shareImage)
        let calls = await images.calls
        XCTAssertEqual(calls, 1)
    }

    func testAnItemWithoutACoverNeverRequestsAnImage() async throws {
        let item = try DetailTestItems.game()
        XCTAssertNil(item.display.coverURL)
        let repository = DetailStubRepository(items: [item])
        let images = DetailStubImages(outcome: .data(Data()))
        let model = makeModel(
            item: item,
            repository: repository,
            service: DetailStubService(),
            images: images
        )

        await model.load()
        try? await Task.sleep(for: .milliseconds(100))

        XCTAssertNil(model.shareImage)
        let calls = await images.calls
        XCTAssertEqual(calls, 0)
    }

    // MARK: Helpers

    private func makeModel(
        item: Item,
        repository: DetailStubRepository,
        service: DetailStubService,
        images: DetailStubImages = DetailStubImages()
    ) -> DetailViewModel {
        DetailViewModel(
            id: item.id,
            repository: repository,
            details: service,
            images: images
        )
    }

    private func waitUntil(
        timeout: TimeInterval = 3,
        _ condition: @escaping @MainActor () async -> Bool
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }

    private static func makeJPEG() throws -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 60))
        let image = renderer.image { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 60))
        }
        return try XCTUnwrap(image.jpegData(compressionQuality: 0.8))
    }
}
