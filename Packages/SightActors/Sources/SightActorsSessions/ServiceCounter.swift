// SPDX-License-Identifier: Apache-2.0

/// A count the session service keeps of something it did, and the tasks waiting for it to reach a number: so that a
/// test waits for what the service did, never for time.
struct ServiceCounter {
    /// How many times it happened.
    private(set) var count = 0
    private var waiting: [UInt64: (target: Int, continuation: CheckedContinuation<Void, Never>)] = [:]

    /// How many tasks wait for it to reach a number.
    var waiters: Int {
        waiting.count
    }

    /// Counts one more, and returns the waiters it lets go on, to be resumed by the caller.
    mutating func increment() -> [CheckedContinuation<Void, Never>] {
        count += 1
        let reached = waiting.filter { $0.value.target <= count }
        for id in reached.keys {
            waiting[id] = nil
        }
        return reached.values.map(\.continuation)
    }

    /// Keeps the waiter `id` for the count to reach `target`, or returns it to be resumed now if it has.
    mutating func wait(
        for target: Int,
        as id: UInt64,
        _ continuation: CheckedContinuation<Void, Never>
    ) -> CheckedContinuation<Void, Never>? {
        guard count < target else { return continuation }
        waiting[id] = (target, continuation)
        return nil
    }

    /// Lets one waiter go on, as when its task is cancelled; `nil` if it has gone on already.
    mutating func release(_ id: UInt64) -> CheckedContinuation<Void, Never>? {
        waiting.removeValue(forKey: id)?.continuation
    }

    /// Lets every waiter go on, as when the service stops.
    mutating func releaseAll() -> [CheckedContinuation<Void, Never>] {
        let all = waiting.values.map(\.continuation)
        waiting = [:]
        return all
    }
}

/// What the session service counts of its own work, for tests to wait on.
struct ServiceCounters {
    /// Events taken from the provider.
    var taken = ServiceCounter()
    /// The quiet task's wakes.
    var quietWakes = ServiceCounter()
    /// The settles of a stream that went quiet.
    var settles = ServiceCounter()
    /// Rounds of sending attention that have ended.
    var attentionRounds = ServiceCounter()
    /// Times a reader's task began to wait for an event.
    var readerWaits = ServiceCounter()
    /// The number of the next task that waits on a count.
    var nextWaiter: UInt64 = 0

    /// How many tasks wait on one of the counts.
    var waiting: Int {
        taken.waiters + quietWakes.waiters + settles.waiters + attentionRounds.waiters + readerWaits.waiters
    }

    /// Lets every waiter go on, as when the service stops.
    mutating func releaseAll() -> [CheckedContinuation<Void, Never>] {
        taken.releaseAll() + quietWakes.releaseAll() + settles.releaseAll() + attentionRounds.releaseAll()
            + readerWaits.releaseAll()
    }
}
