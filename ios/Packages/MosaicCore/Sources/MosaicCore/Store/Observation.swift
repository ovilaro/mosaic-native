import Foundation
import GRDB

/// Bridges GRDB's `ValueObservation` to SwiftUI's `AsyncThrowingStream` world
/// (docs/ios-plan.md §5.2, parity.md row 8).
///
/// Observation is scoped to one status bucket and one filter/sort combination. The
/// observed region is the `item` table, so a write anywhere re-runs the query; GRDB
/// drops unchanged values, so the UI is only handed a new array when the bucket
/// itself changed (a write in “Finished” never re-emits “Not Started”).
///
/// The stream yields the bucket immediately, then on every change. A database
/// failure finishes it with that error, so the view can show a failure instead of
/// keeping a frozen grid.
public enum ItemObservation {
    public static func stream(
        in reader: any DatabaseReader,
        status: ItemStatus,
        categories: Set<ItemCategory>,
        order: ItemOrder
    ) -> AsyncThrowingStream<[Item], any Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task {
                let observation = ValueObservation.tracking { db in
                    try AppDatabase.fetchItems(
                        db,
                        status: status,
                        categories: categories,
                        order: order
                    )
                }

                do {
                    for try await items in observation.values(in: reader) {
                        continuation.yield(items)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
