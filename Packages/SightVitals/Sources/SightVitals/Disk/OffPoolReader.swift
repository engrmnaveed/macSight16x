// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore
import Synchronization

/// Runs blocking reads one at a time on a queue of its own, off the shared cooperative pool, so that a read that never
/// returns costs one thread and nothing more.
///
/// - A caller waits its turn behind the read in flight, so reads that only overlap all succeed.
/// - A read that has run longer than `patience` is overdue: every caller waiting behind it gets
///   `SampleFailure.readFailed` at once, and so does every new caller until the overdue read ends. Their reads never
///   run.
/// - A caller whose task is cancelled gets `SampleFailure.readFailed` at once, whether its read has begun or not.
/// - A read that has begun cannot be stopped: it finishes on the queue and, if its caller has gone, its result is
///   dropped.
///
/// It keeps time with the system's uptime clock (`DispatchTime`), only to tell when a read is overdue.
final class OffPoolReader: Sendable {
    /// How long a read may run before callers stop waiting behind it. A read of every local volume took 7 ms at the
    /// median and 33 ms at the longest under heavy load, so overlapping reads never come near it; a read still running
    /// after a second is stuck, or waiting on hardware such as a disk spinning up (docs/engineering/vitals/disk.md §3).
    static let standardPatience: Duration = .seconds(1)

    private let queue: DispatchQueue
    private let patience: Duration
    private let line = Mutex(Line())

    /// Makes a reader with a serial queue of its own, named `label`, that waits up to `patience` behind a read.
    init(label: String, patience: Duration = standardPatience) {
        queue = DispatchQueue(label: label, qos: .utility)
        self.patience = patience
    }

    /// Runs `work` on the queue after the reads ahead of it, and returns what it returned, or fails as the type
    /// describes.
    func run<Value: Sendable>(
        _ work: @escaping @Sendable () throws(SampleFailure) -> Value
    ) async throws(SampleFailure) -> Value {
        let handoff = Handoff<Value>()
        guard let ticket = line.withLock({ $0.join(giveUp: { handoff.giveUp() }) }) else {
            throw .readFailed
        }
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard handoff.wait(with: continuation) else {
                    line.withLock { $0.leave(ticket) }
                    return
                }
                queue.async {
                    self.begin(ticket, handoff: handoff, work: work)
                }
            }
        } onCancel: {
            handoff.cancel()
            line.withLock { $0.leave(ticket) }
        }
        return try result.get()
    }

    /// Runs on the queue when a caller's turn comes: runs its read, unless the caller has stopped waiting.
    private func begin<Value: Sendable>(
        _ ticket: UInt64,
        handoff: Handoff<Value>,
        work: @Sendable () throws(SampleFailure) -> Value
    ) {
        let begun = line.withLock { line in
            line.leave(ticket)
            guard handoff.begin() else { return false }
            line.start(ticket)
            return true
        }
        guard begun else { return }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + patience.dispatchInterval) {
            self.markOverdue(ticket)
        }
        let result = Result(catching: work)
        line.withLock { $0.end(ticket) }
        handoff.finish(result)
    }

    /// Marks a read overdue if it is still running, and lets go of every caller waiting behind it.
    private func markOverdue(_ ticket: UInt64) {
        let waiting = line.withLock { $0.markOverdue(ticket) }
        for giveUp in waiting {
            giveUp()
        }
    }

    /// Marks the read now running overdue, as if `patience` had passed. For tests.
    func expireCurrentRead() {
        if let ticket = line.withLock({ $0.current }) {
            markOverdue(ticket)
        }
    }

    /// How many callers are waiting for their read to begin. For tests.
    var waitingCallers: Int {
        line.withLock { $0.waiting.count }
    }

    /// Returns once every read begun so far has finished, including any whose caller stopped waiting. For tests.
    func drained() async {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume() }
        }
    }
}

/// The reader's queue as callers see it: who is waiting, which read is running, and whether it is overdue.
private struct Line {
    private var nextTicket: UInt64 = 0
    /// The read now running.
    private(set) var current: UInt64?
    private var isOverdue = false
    /// For each caller whose read has not begun, how to let it go.
    private(set) var waiting: [UInt64: @Sendable () -> Void] = [:]

    /// Takes a place in line, or `nil` when the read running is overdue.
    mutating func join(giveUp: @escaping @Sendable () -> Void) -> UInt64? {
        guard !isOverdue else { return nil }
        defer { nextTicket += 1 }
        waiting[nextTicket] = giveUp
        return nextTicket
    }

    mutating func leave(_ ticket: UInt64) {
        waiting[ticket] = nil
    }

    mutating func start(_ ticket: UInt64) {
        current = ticket
        isOverdue = false
    }

    mutating func end(_ ticket: UInt64) {
        guard current == ticket else { return }
        current = nil
        isOverdue = false
    }

    /// Marks the read overdue if it is the one running, and hands back every waiting caller, now out of line.
    mutating func markOverdue(_ ticket: UInt64) -> [@Sendable () -> Void] {
        guard current == ticket else { return [] }
        isOverdue = true
        defer { waiting = [:] }
        return Array(waiting.values)
    }
}

/// Hands one read's result to the caller waiting for it, or a failure if the caller is let go first. Whichever comes
/// first resumes the caller, exactly once; the other is dropped.
private final class Handoff<Value: Sendable>: Sendable {
    typealias Waiter = CheckedContinuation<Result<Value, SampleFailure>, Never>

    private enum State {
        /// The caller has not started waiting yet.
        case starting
        /// The caller is waiting for its read to begin.
        case waiting(Waiter)
        /// The caller's read is running.
        case running(Waiter)
        /// The caller was let go before it started waiting.
        case letGo
        /// The caller has been resumed.
        case done
    }

    private let state = Mutex(State.starting)

    /// Records the waiting caller. Returns false, having already resumed it with a failure, when it was let go first.
    func wait(with waiter: Waiter) -> Bool {
        let wasLetGo = state.withLock { state in
            if case .letGo = state {
                state = .done
                return true
            }
            state = .waiting(waiter)
            return false
        }
        if wasLetGo {
            waiter.resume(returning: .failure(.readFailed))
        }
        return !wasLetGo
    }

    /// The caller's turn has come. Returns false when it has stopped waiting, so its read must not run.
    func begin() -> Bool {
        state.withLock { state in
            guard case let .waiting(waiter) = state else { return false }
            state = .running(waiter)
            return true
        }
    }

    /// The read ahead is overdue: let the caller go, unless its own read has begun.
    func giveUp() {
        letGo(alsoWhileRunning: false)
    }

    /// The caller's task was cancelled: let it go, whether its read has begun or not.
    func cancel() {
        letGo(alsoWhileRunning: true)
    }

    /// The read returned: resume the caller with its result, unless it was let go.
    func finish(_ result: Result<Value, SampleFailure>) {
        let waiter = state.withLock { state -> Waiter? in
            guard case let .running(waiter) = state else { return nil }
            state = .done
            return waiter
        }
        waiter?.resume(returning: result)
    }

    private func letGo(alsoWhileRunning: Bool) {
        let waiter = state.withLock { state -> Waiter? in
            switch state {
            case .starting:
                state = .letGo
                return nil
            case let .waiting(waiter):
                state = .done
                return waiter
            case let .running(waiter) where alsoWhileRunning:
                state = .done
                return waiter
            case .running, .letGo, .done:
                return nil
            }
        }
        waiter?.resume(returning: .failure(.readFailed))
    }
}

private extension Duration {
    /// This duration for a dispatch deadline, from zero to a billion seconds, so the conversion cannot overflow.
    var dispatchInterval: DispatchTimeInterval {
        let (seconds, attoseconds) = components
        guard seconds >= 0 else { return .nanoseconds(0) }
        let whole = Int(min(seconds, 1_000_000_000))
        return .nanoseconds(whole * 1_000_000_000 + Int(attoseconds / 1_000_000_000))
    }
}
