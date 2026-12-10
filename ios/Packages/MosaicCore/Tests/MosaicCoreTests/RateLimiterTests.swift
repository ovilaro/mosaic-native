import Foundation
import Testing

@testable import MosaicCore

/// A clock that advances by exactly the requested wait, so the limiter's slot
/// arithmetic is tested without real sleeping.
private final class RecordingRateClock: RateLimitClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    private var waits: [TimeInterval] = []

    init(now: Date = Date(timeIntervalSince1970: 1_000_000)) {
        current = now
    }

    func now() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func sleep(until date: Date) async throws {
        record(date)
    }

    private func record(_ date: Date) {
        lock.lock()
        defer { lock.unlock() }
        let interval = max(0, date.timeIntervalSince(current))
        waits.append(interval)
        current = max(current, date)
    }

    var recordedWaits: [TimeInterval] {
        lock.lock()
        defer { lock.unlock() }
        return waits
    }
}

@Suite("Rate limiter")
struct RateLimiterTests {
    @Test("back-to-back calls wait instead of being dropped")
    func sequentialWaits() async throws {
        let clock = RecordingRateClock()
        let limiter = RateLimiter(interval: 0.4, clock: clock)

        for _ in 0..<5 {
            try await limiter.acquire()
        }

        let waits = clock.recordedWaits
        #expect(waits.count == 4)
        #expect(waits.allSatisfy { abs($0 - 0.4) < 0.0001 })
    }

    @Test("concurrent callers each get a distinct slot")
    func concurrentSlots() async throws {
        let clock = RecordingRateClock()
        let limiter = RateLimiter(interval: 0.4, clock: clock)

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<5 {
                group.addTask {
                    try? await limiter.acquire()
                }
            }
        }

        let waits = clock.recordedWaits
        #expect(waits.count == 4)
        #expect(waits.allSatisfy { abs($0 - 0.4) < 0.0001 })
    }

    @Test("a cancelled wait does not hand out a free slot")
    func cancellationConsumesSlot() async throws {
        let clock = RecordingRateClock()
        let limiter = RateLimiter(interval: 0.4, clock: clock)

        try await limiter.acquire() // immediate, reserves the next slot

        let task = Task {
            try await limiter.acquire()
        }
        task.cancel()
        _ = try? await task.value

        // The cancelled caller consumed its slot; the next caller still waits.
        try await limiter.acquire()
        #expect(clock.recordedWaits.count == 2)
    }
}
