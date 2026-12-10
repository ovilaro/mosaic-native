import Foundation
import MosaicCore
import Observation
import os

/// Store diagnostics: error kinds only, never item content.
private let collectionLogger = Logger(
    subsystem: "app.mosaic-native.ios",
    category: "collection"
)

/// What the shelf should render for the current store state and filters. A value,
/// so the view only switches on it and the mapping stays testable.
enum CollectionContent: Equatable {
    case loading
    case failed
    case empty
    case filteredEmpty
    case grid([Item])
}

/// One status bucket's observation (docs/ios-plan.md §5.2, parity.md row 8).
///
/// The model knows its status and its repository; SwiftUI restarts observation
/// when the sort order or the category filter changes. A store failure ends the
/// stream and shows a retry state instead of a frozen grid (parity.md row 11).
@MainActor
@Observable
final class CollectionViewModel {
    enum State: Equatable {
        case loading
        case loaded([Item])
        case failed
    }

    let status: ItemStatus
    private let repository: any ItemRepository
    private(set) var state: State = .loading

    init(status: ItemStatus, repository: any ItemRepository) {
        self.status = status
        self.repository = repository
    }

    /// Runs for as long as the enclosing `.task(id:)` lives. A new sort order or
    /// filter set cancels it and starts another; the previous bucket stays on
    /// screen until the first value of the new observation arrives.
    func observe(order: ItemOrder, categories: Set<ItemCategory>) async {
        do {
            for try await items in repository.observe(
                status: status,
                categories: categories,
                order: order
            ) {
                guard !Task.isCancelled else { return }
                state = .loaded(items)
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            let failure = error as NSError
            let domain = failure.domain
            let code = failure.code
            collectionLogger.error(
                "Bucket observation failed: \(domain, privacy: .public) \(code, privacy: .public)"
            )
            state = .failed
        }
    }

    /// Filtered-to-zero is a different empty state: something may be hidden, so the
    /// user gets "Clear Filters" instead of "Add Item" (docs/ios-plan.md §9.4).
    func content(isFiltering: Bool) -> CollectionContent {
        switch state {
        case .loading:
            return .loading
        case .failed:
            return .failed
        case .loaded(let items):
            if !items.isEmpty { return .grid(items) }
            return isFiltering ? .filteredEmpty : .empty
        }
    }
}
