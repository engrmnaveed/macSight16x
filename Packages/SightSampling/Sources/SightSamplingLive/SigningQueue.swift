// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore
import SightSampling
import Synchronization

/// Reads signatures one at a time on a serial queue of its own, off the pass's actor and off the shared cooperative
/// pool, and keeps what it read in a `SigningBook` (architecture §16.9).
///
/// - A look hands it the processes it wants checked (`plan(_:)`). That replaces whatever was planned before and not
///   yet begun, so at most one look's plan waits, ordered by `SigningPriority` and cut to the budget.
/// - The pass never waits for it: each look takes the signatures read so far (`signatures()`), and one read between
///   two looks is reported at the next. So a check that never returns stops later checks and costs one thread, and
///   nothing else waits behind it; that is why it needs no deadline of its own, as the vitals reader's does.
/// - Its owner forgets the processes the provider's table lets go of (`forget(_:)`).
public final class SigningQueue: Sendable {
    /// Counts since the queue was made, for the provider's own measurements.
    public struct Counts: Sendable, Hashable {
        /// Checks run to an answer, a signature or a failure.
        public var checked = 0
        /// Checks that read a signature.
        public var signed = 0
        /// Checks that found the process gone, or its program changed while it was read.
        public var gone = 0
        /// Checks that were refused, or not supported.
        public var unreadable = 0
        /// Wanted checks that a plan's budget left for a later look, summed over plans.
        public var deferred = 0
    }

    private struct State {
        var book = SigningBook()
        var pending: [SigningRequest] = []
        var next = 0
        var running: SigningRequest?
        /// Whether the process of the check under way was forgotten while it ran: its result is then dropped.
        var runningForgotten = false
        var isDraining = false
        var counts = Counts()
    }

    private let reader: any SigningReader
    private let budget: SigningBudget
    private let queue: DispatchQueue
    private let state = Mutex(State())

    /// Makes a queue that reads through `reader`, with at most `budget` checks begun for each look.
    public init(reader: any SigningReader, budget: SigningBudget) {
        self.reader = reader
        self.budget = budget
        queue = DispatchQueue(label: SightProduct.bundleIdentifierPrefix + ".sampling.signing", qos: .utility)
    }

    /// Takes in what a look wants checked, in place of what was planned before and not yet begun, and returns the
    /// plan. A check already under way is not planned again.
    @discardableResult
    public func plan(_ requests: [SigningRequest]) -> SigningPlan {
        let (plan, start) = state.withLock { state -> (SigningPlan, Bool) in
            var plan = state.book.plan(requests, budget: budget)
            if let running = state.running {
                plan.checks.removeAll { $0.key == running.key && $0.path == running.path }
            }
            state.pending = plan.checks
            state.next = 0
            state.counts.deferred += plan.deferred
            let start = !state.isDraining && !plan.checks.isEmpty
            if start {
                state.isDraining = true
            }
            return (plan, start)
        }
        if start {
            queue.async { self.drain() }
        }
        return plan
    }

    /// Every signature read so far, by process, each with the path it was read for.
    public func signatures() -> [ProcessKey: SignatureReading] {
        state.withLock { $0.book.signatures }
    }

    /// Forgets processes nothing will ask about again, and drops any check still planned for them.
    public func forget(_ keys: [ProcessKey]) {
        let forgotten = Set(keys)
        state.withLock { state in
            state.book.forget(keys)
            state.pending = state.pending[state.next...].filter { !forgotten.contains($0.key) }
            state.next = 0
            if let running = state.running, forgotten.contains(running.key) {
                state.runningForgotten = true
            }
        }
    }

    /// The counts so far.
    public var counts: Counts {
        state.withLock { $0.counts }
    }

    /// Returns once every check planned so far has run. For tests and measurements.
    public func idle() async {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume() }
        }
    }

    /// Runs on the queue: reads each planned check in turn, outside the lock, until none is left.
    private func drain() {
        while let request = takeNext() {
            let result = reader.readSigning(of: request.key)
            state.withLock { state in
                state.running = nil
                if state.runningForgotten {
                    state.runningForgotten = false
                } else {
                    state.book.record(request, result)
                }
                state.counts.checked += 1
                switch result {
                case .success: state.counts.signed += 1
                case .failure(.gone): state.counts.gone += 1
                case .failure: state.counts.unreadable += 1
                }
            }
        }
    }

    /// The next planned check, marked as under way, or `nil` when none is left, which ends the drain.
    private func takeNext() -> SigningRequest? {
        state.withLock { state in
            guard state.next < state.pending.count else {
                state.pending = []
                state.next = 0
                state.isDraining = false
                return nil
            }
            let request = state.pending[state.next]
            state.next += 1
            state.running = request
            return request
        }
    }
}
