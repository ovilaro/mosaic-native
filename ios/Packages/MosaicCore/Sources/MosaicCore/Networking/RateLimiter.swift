import Foundation

/// The pieces of time the rate limiter needs, injectable so tests never sleep
/// for real. A test clock records the waits and advances itself.
public protocol RateLimitClock: Sendable {
    func now() -> Date
    func sleep(until date: Date) async throws
}

public struct SystemRateLimitClock: RateLimitClock {
    public init() {}

    public func now() -> Date {
        Date()
    }

    public func sleep(until date: Date) async throws {
        let interval = date.timeIntervalSinceNow
        guard interval > 0 else { return }
        try await Task.sleep(for: .seconds(interval))
    }
}

/// Serialises callers into fixed time slots and **waits** for the next one.
///
/// The Flutter app dropped a request that arrived too soon (parity.md rows 1
/// and 21); this actor never drops — every `acquire()` either returns or throws
/// because its task was cancelled.
public actor RateLimiter {
    public let interval: TimeInterval
    private let clock: any RateLimitClock
    private var nextSlot: Date?

    public init(interval: TimeInterval, clock: any RateLimitClock = SystemRateLimitClock()) {
        self.interval = interval
        self.clock = clock
    }

    public func acquire() async throws {
        let current = clock.now()

        // Reserve the slot before awaiting: actor reentrancy would otherwise let
        // several callers compute the same slot and fire together.
        let slot = max(nextSlot ?? current, current)
        nextSlot = slot.addingTimeInterval(interval)

        guard slot > current else { return }
        try await clock.sleep(until: slot)
        try Task.checkCancellation()
    }
}
