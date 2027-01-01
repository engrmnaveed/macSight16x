// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore
import Synchronization

/// Runs blocking reads one at a time on a queue of its own, off the shared cooperative pool, so that a read that never
/// returns costs one thread and nothing more. Every vitals source whose read can wait on a device or on another
/// process reads through one (docs/engineering/vitals/README.md, rule 10).
///
/// - A caller waits its turn behind the read in flight, so reads that only overlap all succeed.
/// - A read that has run longer than `patience` is overdue: every caller waiting behind it gets
///   `SampleFailure.readFailed` at once, and so does every new caller until the overdue read ends. Their reads never
///   run. The limit applies to each read in turn, so a caller behind several healthy reads can wait up to `patience`
///   for each of them.
/// - A caller whose task is cancelled gets `SampleFailure.readFailed` at once, whether its read has begun or not.
/// - A read that has begun cannot be stopped: it finishes on the queue and, if its caller has gone, its result is
///   dropped.
///
/// The caller whose own read is stuck returns when its task is cancelled. The sampler cancels a sample or
/// capabilities request at its deadline and cancels all calls when it stops. Whoever starts a read outside the
/// sampler's schedule gives it a limit of its own by cancelling it, as the network source does.
///
/// Sources that ask the same service share one reader, as the battery and power sources do. A stuck call then holds
/// one thread for all of them, and none waits behind another for longer than `patience`.
///
/// A read with nobody waiting behind it sets no timer, so reads that do not overlap wake the process for nothing.
/// The reader times a read only while someone waits behind it, with one timer that it cancels as soon as the read
/// ends or the last caller stops waiting, and checks the read's age whenever a caller joins. It keeps time with the
/// system's uptime clock (`DispatchTime`), only to tell when a read is overdue.
final class OffPoolReader: Sendable {
    /// How long a read may run before callers stop waiting behind it. The slowest read made through a reader, the
    /// space on every local volume, took 6.8 ms at the median and 33 ms at the longest under heavy load; the power
    /// sources took 0.14 ms and System Configuration's list of ports 1.4 to 8 ms. Reads that only overlap never come
    /// near a second, so a read still running after one is stuck, or waiting on hardware such as a disk spinning up
    /// (docs/engineering/vitals/disk.md §3).
    static let standardPatience: Duration = .seconds(1)

    private let queue: DispatchQueue
    private let patience: DispatchTimeInterval
    private let leeway: DispatchTimeInterval
    private let line = Mutex(Line())

    /// Makes a reader with a serial queue of its own, named `label`, that waits up to `patience` behind a read.
    init(label: String, patience: Duration = standardPatience) {
        queue = DispatchQueue(label: label, qos: .utility)
        self.patience = patience.dispatchInterval
        // A tenth of the patience, so the system can fire the timer together with other work.
        leeway = (patience / 10).dispatchInterval
    }

    /// Runs `work` on the queue after the reads ahead of it, and returns what it returned, or fails as the type
    /// describes.
    func run<Value: Sendable>(
        _ work: @escaping @Sendable () throws(SampleFailure) -> Value
    ) async throws(SampleFailure) -> Value {
        let handoff = Handoff<Value>()
        let joined = line.withLock { line in
            join(&line, giveUp: { handoff.giveUp() })
        }
        guard case let .joined(ticket) = joined else {
            if case let .refused(waiting) = joined {
                waiting.forEach { $0() }
            }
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
            // Out of line first, so that by the time the caller sees its failure, no timer is left for nobody.
            line.withLock { $0.leave(ticket) }
            handoff.cancel()
        }
        return try result.get()
    }

    private enum Joined {
        /// In line, under this ticket.
        case joined(UInt64)
        /// Refused because the read running is overdue; the callers that were waiting behind it, now to be let go.
        case refused([@Sendable () -> Void])
    }

    /// Takes a place in line, unless the read running is overdue. Checks the read's age first, since no timer runs
    /// while nobody waits, and sets the timer when this caller is the first to wait behind it.
    private func join(_ line: inout Line, giveUp: @escaping @Sendable () -> Void) -> Joined {
        if let started = line.currentStart, !line.isOverdue, DispatchTime.now() >= started + patience {
            return .refused(line.markOverdue())
        }
        guard !line.isOverdue else { return .refused([]) }
        let ticket = line.join(giveUp: giveUp)
        if let current = line.current, let started = line.currentStart, line.timer == nil {
            line.timer = overdueTimer(for: current, at: started + patience)
        }
        return .joined(ticket)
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
            let now = DispatchTime.now()
            line.start(ticket, at: now)
            if line.hasWaiting {
                line.timer = overdueTimer(for: ticket, at: now + patience)
            }
            return true
        }
        guard begun else { return }
        let result = Result(catching: work)
        line.withLock { $0.end(ticket) }
        handoff.finish(result)
    }

    /// A timer that marks a read overdue at a deadline. The line keeps it, and cancels it when it is no longer needed.
    private func overdueTimer(for ticket: UInt64, at deadline: DispatchTime) -> any DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: deadline, leeway: leeway)
        timer.setEventHandler { [weak self] in
            self?.timerFired(for: ticket)
        }
        timer.resume()
        return timer
    }

    /// Marks a read overdue if it is still the one running, and lets go of every caller waiting behind it.
    private func timerFired(for ticket: UInt64) {
        let waiting = line.withLock { line in
            line.current == ticket ? line.markOverdue() : []
        }
        waiting.forEach { $0() }
    }

    /// Marks the read now running overdue, as if `patience` had passed. For tests.
    func expireCurrentRead() {
        if let ticket = line.withLock({ $0.current }) {
            timerFired(for: ticket)
        }
    }

    /// How many callers are waiting for their read to begin. For tests.
    var waitingCallers: Int {
        line.withLock { $0.waitingCount }
    }

    /// Whether a timer is set for the read running. For tests.
    var isTimerSet: Bool {
        line.withLock { $0.timer != nil }
    }

    /// Returns once every read begun so far has finished, including any whose caller stopped waiting. For tests.
    func drained() async {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume() }
        }
    }
}

/// The reader's queue as callers see it: who is waiting, which read is running since when, whether it is overdue, and
/// the timer set for it while anyone waits.
private struct Line {
    private var nextTicket: UInt64 = 0
    /// The read now running.
    private(set) var current: UInt64?
    /// When the read now running began.
    private(set) var currentStart: DispatchTime?
    private(set) var isOverdue = false
    /// For each caller whose read has not begun, how to let it go.
    private var waiting: [UInt64: @Sendable () -> Void] = [:]
    /// The timer that marks the read running overdue. Set only while someone waits behind it.
    var timer: (any DispatchSourceTimer)? {
        didSet { oldValue?.cancel() }
    }

    var hasWaiting: Bool {
        !waiting.isEmpty
    }

    var waitingCount: Int {
        waiting.count
    }

    /// Takes a place in line.
    mutating func join(giveUp: @escaping @Sendable () -> Void) -> UInt64 {
        defer { nextTicket += 1 }
        waiting[nextTicket] = giveUp
        return nextTicket
    }

    /// Leaves the line, if still in it. With nobody left waiting, the timer is not needed.
    mutating func leave(_ ticket: UInt64) {
        waiting[ticket] = nil
        if waiting.isEmpty {
            timer = nil
        }
    }

    mutating func start(_ ticket: UInt64, at time: DispatchTime) {
        current = ticket
        currentStart = time
        isOverdue = false
        timer = nil
    }

    mutating func end(_ ticket: UInt64) {
        guard current == ticket else { return }
        current = nil
        currentStart = nil
        isOverdue = false
        timer = nil
    }

    /// Marks the read running overdue, and hands back every waiting caller, now out of line.
    mutating func markOverdue() -> [@Sendable () -> Void] {
        isOverdue = true
        timer = nil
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
