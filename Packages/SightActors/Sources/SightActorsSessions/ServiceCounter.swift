// SPDX-License-Identifier: Apache-2.0

/// A count the session service keeps of something it did, and the tasks waiting for it to reach a number: so that a
/// test waits for what the service did, never for time.
struct ServiceCounter {
    /// How many times it happened.
    private(set) var count = 0
    private var waiting: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    /// Counts one more, and returns the waiters it lets go on, to be resumed by the caller.
    mutating func increment() -> [CheckedContinuation<Void, Never>] {
        count += 1
        let reached = waiting.filter { $0.count <= count }.map(\.continuation)
        waiting.removeAll { $0.count <= count }
        return reached
    }

    /// Keeps a waiter for the count to reach `target`, or returns it to be resumed now if it has.
    mutating func wait(
        for target: Int,
        _ continuation: CheckedContinuation<Void, Never>
    ) -> CheckedContinuation<Void, Never>? {
        guard count < target else { return continuation }
        waiting.append((target, continuation))
        return nil
    }

    /// Lets every waiter go on, as when the service stops.
    mutating func releaseAll() -> [CheckedContinuation<Void, Never>] {
        let all = waiting.map(\.continuation)
        waiting = []
        return all
    }
}
