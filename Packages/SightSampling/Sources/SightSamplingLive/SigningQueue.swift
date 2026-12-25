// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore
import SightSampling
import Synchronization

/// Reads signatures one at a time on a serial queue of its own, off the pass's actor and off the shared cooperative
/// pool, and keeps what it read in a `SigningBook` (architecture §16.9).
///
/// - A look hands it the processes it wants checked, with the look's budget (`plan(_:budget:)`). That replaces
///   whatever was planned before and not yet begun, so at most one look's plan waits, ordered by `SigningPriority` and
///   cut to the budget.
/// - The pass never waits for it: each look takes what was found so far (`results()`), and a signature read between
///   two looks is reported at the next. So a check that never returns stops later checks and costs one thread, and
///   nothing else waits behind it; that is why it needs no deadline of its own, as the vitals reader's does.
/// - It does hold the first pass open for good (`FirstPass`), so it is noted in the log once `stuckAfter` looks have
///   planned while it ran, with the program's path private. So does a process that every check finds gone and every
///   look lists, and it is noted the same way once as many checks in a row have.
/// - Its owner forgets the processes the provider's table lets go of (`forget(_:)`).
public final class SigningQueue: SigningPlanner {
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
        /// Checks that had not come back `stuckAfter` plans after they began, whether or not they did later.
        public var stuck = 0
        /// Processes that `stuckAfter` checks in a row found gone, though a look had listed them before each.
        public var goneButListed = 0
    }

    /// How many plans may be made while one check is under way before it is noted as one that does not come back:
    /// twelve, a minute at five seconds and twelve seconds at one, where a check takes about a millisecond.
    public static let stuckAfter = 12

    private struct State {
        var book = SigningBook()
        var pending: [SigningRequest] = []
        var next = 0
        var running: SigningRequest?
        /// How many plans were made while the check under way ran.
        var plansWhileRunning = 0
        /// Whether the process of the check under way was forgotten while it ran: its result is then dropped.
        var runningForgotten = false
        var isDraining = false
        /// How many checks in a row found a process gone, of those not forgotten.
        var goneInARow: [ProcessKey: Int] = [:]
        var counts = Counts()

        /// Notes that a plan was made, and returns the check under way if it has not come back by now, once.
        mutating func stuckNow() -> SigningRequest? {
            guard let running else { return nil }
            plansWhileRunning += 1
            guard plansWhileRunning == SigningQueue.stuckAfter else { return nil }
            counts.stuck += 1
            return running
        }

        /// Counts what a check found, and returns whether it was the last of `stuckAfter` in a row that found the
        /// process gone.
        mutating func count(_ result: Result<SignatureReading, ReadFailure>, of key: ProcessKey) -> Bool {
            counts.checked += 1
            switch result {
            case .success: counts.signed += 1
            case .failure(.gone):
                counts.gone += 1
                goneInARow[key, default: 0] += 1
                guard goneInARow[key] == SigningQueue.stuckAfter else { return false }
                counts.goneButListed += 1
                return true
            case .failure: counts.unreadable += 1
            }
            goneInARow[key] = nil
            return false
        }
    }

    private static let log = SightLog(.sampling)

    private let reader: any SigningReader
    private let queue: DispatchQueue
    private let state = Mutex(State())

    /// Makes a queue that reads through `reader`.
    public init(reader: any SigningReader) {
        self.reader = reader
        queue = DispatchQueue(label: SightProduct.bundleIdentifierPrefix + ".sampling.signing", qos: .utility)
    }

    /// Takes in what a look wants checked, in place of what was planned before and not yet begun, with at most
    /// `budget` checks, and returns the plan. A check already under way is not planned again.
    @discardableResult
    public func plan(_ requests: [SigningRequest], budget: SigningBudget) -> SigningPlan {
        noteStuckCheck()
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

    /// Every signature read so far and every program whose signature could not be read, as of one moment.
    public func results() -> SigningResults {
        state.withLock { SigningResults($0.book) }
    }

    /// Forgets processes nothing will ask about again, and drops any check still planned for them.
    public func forget(_ keys: [ProcessKey]) {
        let forgotten = Set(keys)
        state.withLock { state in
            state.book.forget(keys)
            for key in keys {
                state.goneInARow[key] = nil
            }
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

    /// Notes in the log, once, that the check under way has not come back while `stuckAfter` plans were made.
    private func noteStuckCheck() {
        guard let stuck = state.withLock({ $0.stuckNow() }) else { return }
        Self.log.error("""
        A signature check has not come back in \(Self.stuckAfter, privacy: .public) looks, and no other signature is \
        read until it does. It reads the program at \(stuck.path)
        """)
    }

    /// Runs on the queue: reads each planned check in turn, outside the lock, until none is left.
    private func drain() {
        while let request = takeNext() {
            let result = reader.readSigning(of: request.key)
            let (plans, isGoneButListed) = state.withLock { state in
                state.running = nil
                let isGoneButListed = state.count(result, of: request.key)
                if state.runningForgotten {
                    state.runningForgotten = false
                    state.goneInARow[request.key] = nil
                } else {
                    state.book.record(request, result)
                }
                return (state.plansWhileRunning, isGoneButListed)
            }
            if plans >= Self.stuckAfter {
                Self.log.notice("The signature check came back after \(plans, privacy: .public) looks")
            }
            if isGoneButListed {
                Self.log.error("""
                \(Self.stuckAfter, privacy: .public) signature checks in a row found a process gone that the looks go \
                on listing, and none knows who signed it. It runs the program at \(request.path)
                """)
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
            state.plansWhileRunning = 0
            return request
        }
    }
}
