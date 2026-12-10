import Foundation
import MosaicCore
import Observation
import os

/// Detail diagnostics: error kinds only, never item content.
private let detailLogger = Logger(
    subsystem: "app.mosaic-native.ios",
    category: "detail"
)

/// The detail state machine (docs/ios-plan.md §9.6; parity.md rows 12 and 13).
///
/// A book added from search is stored `pending`; this model loads its work and
/// first edition in `.task`, never from `body`. A failed load stays `failed`
/// with a Retry and keeps the search-derived content usable; only a successful
/// load moves the row to `complete` (the Flutter defect cleared the flag on
/// failure and could never retry).
@MainActor
@Observable
final class DetailViewModel {
    enum Phase: Equatable {
        case loading
        case pending
        case failed
        case complete
        case missing
    }

    enum Failure: Equatable {
        case store
        case details(APIError?)
    }

    enum ActionFailure: Equatable {
        case status
        case refresh
        case delete
    }

    let id: UUID
    private let repository: any ItemRepository
    private let details: any BookDetailFetching
    private let images: any ImageLoading

    private(set) var item: Item?
    private(set) var phase: Phase = .loading
    private(set) var failure: Failure?
    private(set) var actionFailure: ActionFailure?
    /// Haptic trigger: one increment per successful status change.
    private(set) var statusRevision = 0
    private(set) var didDelete = false
    /// Downsampled cover bytes for the share sheet. The prefetch starts with the
    /// screen; a miss simply means the share is text-only.
    private(set) var shareImage: Data?
    private var shareTask: Task<Void, Never>?

    init(
        id: UUID,
        repository: any ItemRepository,
        details: any BookDetailFetching,
        images: any ImageLoading
    ) {
        self.id = id
        self.repository = repository
        self.details = details
        self.images = images
    }

    // MARK: Loading

    func load() async {
        guard !didDelete else { return }
        phase = .loading
        failure = nil
        shareTask?.cancel()
        shareTask = nil
        shareImage = nil

        do {
            guard let loaded = try await repository.item(id: id) else {
                item = nil
                phase = .missing
                return
            }
            item = loaded
            startSharePrefetch(for: loaded)
            switch loaded.detailState {
            case .complete:
                phase = .complete
            case .failed:
                // A previous attempt already failed: show Retry instead of
                // retrying silently every time the screen opens.
                failure = .details(nil)
                phase = .failed
            case .pending:
                await fetchDetails()
            }
        } catch is CancellationError {
            return
        } catch {
            log(error, operation: "read")
            item = nil
            failure = .store
            phase = .failed
        }
    }

    func retry() async {
        guard item != nil else {
            await load()
            return
        }
        await fetchDetails()
    }

    private func fetchDetails() async {
        guard let current = item else { return }
        phase = .pending
        failure = nil

        do {
            let needs = try current.payload.detailNeeds()
            guard case let .book(workOLID, editionOLID) = needs else {
                // Nothing to fetch (a game from search, or a book without keys):
                // correct the stored state without touching the content.
                let now = Date()
                try await repository.setDetailState(
                    id: current.id,
                    state: .complete,
                    now: now
                )
                var updated = current
                updated.detailState = .complete
                updated.updatedAt = now
                updated.dirty = true
                item = updated
                phase = .complete
                return
            }

            let detail = try await details.fetchDetails(
                workOLID: workOLID,
                editionOLID: editionOLID
            )
            try Task.checkCancellation()

            let payload = try current.payload.applying(detail)
            let now = Date()
            try await repository.updateDetail(
                id: current.id,
                payload: payload,
                state: .complete,
                now: now
            )

            // The repository stores exactly these values; no read-back is needed,
            // and a failed read-back must not turn a successful write into a failure.
            var updated = current
            updated.payload = payload
            updated.detailState = .complete
            updated.modifiedAt = now
            updated.updatedAt = now
            updated.dirty = true
            item = updated
            phase = .complete
        } catch is CancellationError {
            // The screen went away. Leave pending so the next visit retries.
            return
        } catch {
            log(error, operation: "detail")
            let apiError = error as? APIError
            do {
                try await repository.setDetailState(
                    id: current.id,
                    state: .failed,
                    now: Date()
                )
                var updated = current
                updated.detailState = .failed
                item = updated
            } catch {
                // The banner below is still honest about the detail failure.
                log(error, operation: "mark failed")
            }
            failure = .details(apiError)
            phase = .failed
        }
    }

    // MARK: Actions

    func setStatus(_ status: ItemStatus) async {
        guard let previous = item, previous.status != status, !didDelete else { return }

        let now = Date()
        var optimistic = previous
        optimistic.status = status
        optimistic.modifiedAt = now
        optimistic.updatedAt = now
        optimistic.dirty = true
        item = optimistic

        do {
            try await repository.setStatus(id: previous.id, to: status, now: now)
            statusRevision += 1
        } catch {
            log(error, operation: "setStatus")
            item = previous
            actionFailure = .status
        }
    }

    func refreshDate() async {
        guard let previous = item, !didDelete else { return }

        let now = Date()
        var optimistic = previous
        optimistic.modifiedAt = now
        optimistic.updatedAt = now
        optimistic.dirty = true
        item = optimistic

        do {
            try await repository.touch(id: previous.id, now: now)
        } catch {
            log(error, operation: "touch")
            item = previous
            actionFailure = .refresh
        }
    }

    func delete() async {
        guard let current = item, !didDelete else { return }

        do {
            try await repository.delete(id: current.id, now: Date())
            shareTask?.cancel()
            shareTask = nil
            didDelete = true
        } catch {
            log(error, operation: "delete")
            actionFailure = .delete
        }
    }

    func dismissActionFailure() {
        actionFailure = nil
    }

    // MARK: Share prefetch

    /// Fetches and shrinks the cover once so the share sheet never has to touch
    /// the network while exporting (docs/ios-plan.md §9.6). A game or book with
    /// no cover URL skips the request entirely.
    private func startSharePrefetch(for item: Item) {
        shareTask?.cancel()
        shareTask = nil
        shareImage = nil
        guard let url = item.display.coverURL else { return }

        shareTask = Task { [weak self] in
            guard let self else { return }
            let data = await ItemShare.fetchImageData(from: url, images: self.images)
            guard !Task.isCancelled, !self.didDelete else { return }
            self.shareImage = data
        }
    }

    // MARK: Diagnostics

    private func log(_ error: any Error, operation: String) {
        let failure = error as NSError
        let reason = "\(failure.domain) \(failure.code)"
        detailLogger.error(
            "\(operation, privacy: .public) failed: \(reason, privacy: .public)"
        )
    }
}
