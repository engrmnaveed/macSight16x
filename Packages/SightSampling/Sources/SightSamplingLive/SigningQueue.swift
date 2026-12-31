// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore
import SightSampling
import Synchronization

/// Reads signatures in order through `SignatureChecks`, off the pass's actor and off the shared cooperative pool,
/// and keeps what it read in a `SigningBook` (architecture §16.9).
///
/// - A look hands it the processes it wants checked, with the look's budget (`plan(_:budget:)`). That replaces
///   whatever was planned before and not yet begun, so at most one look's plan waits, ordered by `SigningPriority` and
///   cut to the budget.
/// - The pass never waits for it: each look takes what was found so far (`results()`), and a signature read between
///   two looks is reported at the next. A check left behind counts as unreadable. Its thread can return to use,
///   but nothing it read is used. While every thread is held, only the latest plan waits for one.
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
        /// Checks that were refused, unsupported or timed out.
        public var unreadable = 0
        /// Of those, checks that ran out of time.
        public var timedOut = 0
        /// Of those that timed out, answers that came back too late to use.
        public var returnedLate = 0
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

        /// One path can hold only one thread, however many processes run it. Give each its own failure and wait.
        mutating func timeOut(_ request: SigningRequest) {
            _ = count(.failure(.timedOut), of: request.key)
            book.record(request, .failure(.timedOut))
        }

        /// These were planned before the alarm rang. Answer them even if the alarm took the last free place.
        mutating func timeOutPending(at path: ObservedString) {
            let remaining = pending[next...]
            for request in remaining where request.path == path {
                timeOut(request)
            }
            pending = remaining.filter { $0.path != path }
            next = 0
        }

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
            case let .failure(failure):
                counts.unreadable += 1
                if failure == .timedOut {
                    counts.timedOut += 1
                }
            }
            goneInARow[key] = nil
            return false
        }
    }

    private static let log = SightLog(.sampling)

    private let reader: any SigningReader
    private let checks: SignatureChecks
    private let draining = DispatchGroup()
    private let state = Mutex(State())

    /// Makes a queue that reads through `reader`.
    public convenience init(reader: any SigningReader) {
        self.init(reader: reader, checks: .shared)
    }

    init(reader: any SigningReader, checks: SignatureChecks) {
        self.reader = reader
        self.checks = checks
    }

    /// Takes in what a look wants checked, in place of what was planned before and not yet begun, with at most
    /// `budget` checks, and returns the plan. A check already under way is not planned again.
    @discardableResult
    public func plan(_ requests: [SigningRequest], budget: SigningBudget) -> SigningPlan {
        noteStuckCheck()
        let (plan, start) = state.withLock { state -> (SigningPlan, Bool) in
            let out = checks.leftBehind
            let running = state.running
            var blocked: [SigningRequest] = []
            var plan = state.book.plan(requests, budget: budget) { request in
                guard !out.isEmpty, out.contains(.process(request.path)) else { return false }
                // The alarm may still be giving the running check its own answer.
                if running?.key != request.key || running?.path != request.path {
                    blocked.append(request)
                }
                return true
            }
            for request in blocked {
                state.timeOut(request)
            }
            if let running {
                plan.checks.removeAll { $0.key == running.key && $0.path == running.path }
            }
            state.pending = plan.checks
            state.next = 0
            state.counts.deferred += plan.deferred
            let start = !state.isDraining && !plan.checks.isEmpty
            if start {
                state.isDraining = true
                draining.enter()
            }
            return (plan, start)
        }
        if start {
            scheduleNext()
        }
        return plan
    }

    /// Every signature read so far and every program whose signature could not be read, as of one moment.
    public func results() -> SigningResults {
        state.withLock {
            var results = SigningResults($0.book)
            results.isPaused = checks.leftBehind.count == SignatureChecks.capacity
            return results
        }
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
            draining.notify(queue: .global(qos: .utility)) { continuation.resume() }
        }
    }

    /// Notes in the log, once, that the check under way has not come back while `stuckAfter` plans were made.
    private func noteStuckCheck() {
        guard let stuck = state.withLock({ $0.stuckNow() }) else { return }
        Self.log.error("""
        A signature check has not come back in \(Self.stuckAfter, privacy: .public) looks. It reads \(stuck.path)
        """)
    }

    private func scheduleNext() {
        checks.schedule { [weak self] () -> SignatureChecks.Read<Result<SignatureReading, ReadFailure>>? in
            guard let self, let request = takeNext() else { return nil }
            return SignatureChecks.Read(
                program: .process(request.path),
                work: { [reader] in reader.readSigning(of: request.key) },
                answer: { [weak self] in self?.finish(request, $0 ?? .failure(.timedOut)) },
                returnedLate: { [weak self] in self?.state.withLock { $0.counts.returnedLate += 1 } }
            )
        }
    }

    /// Only the first answer, including a timeout, can change the book or start the next check.
    private func finish(_ request: SigningRequest, _ result: Result<SignatureReading, ReadFailure>) {
        let (plans, isGoneButListed, more) = state.withLock { state in
            state.running = nil
            let noted = state.count(result, of: request.key)
            if state.runningForgotten {
                state.runningForgotten = false
                state.goneInARow[request.key] = nil
            } else {
                state.book.record(request, result)
            }
            if result == .failure(.timedOut), checks.leftBehind.contains(.process(request.path)) {
                state.timeOutPending(at: request.path)
            }
            state.isDraining = state.next < state.pending.count
            if !state.isDraining {
                state.pending = []
                state.next = 0
            }
            return (state.plansWhileRunning, noted, state.isDraining)
        }
        if result == .failure(.timedOut) {
            Self.log.error("A signature check ran out of time for the program at \(request.path)")
        } else if plans >= Self.stuckAfter {
            Self.log.notice("The signature check came back after \(plans, privacy: .public) looks")
        }
        if isGoneButListed {
            Self.log.error("""
            \(Self.stuckAfter, privacy: .public) signature checks in a row found a process gone that the looks go \
            on listing, and none knows who signed it. It runs the program at \(request.path)
            """)
        }
        if more {
            scheduleNext()
        } else {
            draining.leave()
        }
    }

    /// The next planned check, marked as under way, or `nil` when none is left, which ends the drain.
    private func takeNext() -> SigningRequest? {
        state.withLock { state in
            guard state.next < state.pending.count else {
                state.pending = []
                state.next = 0
                state.isDraining = false
                draining.leave()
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
