// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightVitals
import Synchronization

/// A clock the test moves by hand, so a sampler's schedule can be checked to the exact instant.
///
/// Its dates start at a fixed day, so a test can name the date of any instant with `date(_:)`. A test can also set back
/// the Mac's clock, which gives the dates, while this one goes on (`setBackDates(by:)`).
final class ManualClock: VitalsClock, SleepTracking {
    struct Instant: InstantProtocol {
        var offset: Duration

        func advanced(by duration: Duration) -> Instant {
            Instant(offset: offset + duration)
        }

        func duration(to other: Instant) -> Duration {
            other.offset - offset
        }

        static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.offset < rhs.offset
        }
    }

    /// The date at offset zero.
    static let start = Date(timeIntervalSince1970: 1_796_342_400) // 4 December 2026, 00:00 UTC

    private struct Sleeper {
        let deadline: Instant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private enum SleepOutcome {
        case cancelled
        case due
        case sleeping(waiters: [CheckedContinuation<Void, Never>])
    }

    private struct Waiter {
        let id: Int
        let deadlines: [Duration]
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct State {
        var now = Instant(offset: .zero)
        var slept: Duration = .zero
        var betweenReads = false
        var pauses = 0
        var bracketing = false
        var holdingTimers = false
        /// How many seconds the Mac's clock has been set back.
        var setBack: TimeInterval = 0
        var nextID = 0
        /// How many times anything has slept on this clock.
        var sleeps = 0
        var sleepers: [Int: Sleeper] = [:]
        /// Sleepers and waiters whose task was cancelled before they were registered.
        var cancelledBeforeSleeping: Set<Int> = []
        var waiters: [Waiter] = []

        var deadlines: [Duration] {
            sleepers.values.map(\.deadline.offset).sorted()
        }

        /// Takes out the waiters whose deadlines are now exactly the sleepers' deadlines.
        mutating func satisfiedWaiters() -> [CheckedContinuation<Void, Never>] {
            let current = deadlines
            let satisfied = waiters.filter { $0.deadlines == current }.map(\.continuation)
            waiters.removeAll { $0.deadlines == current }
            return satisfied
        }
    }

    private let state = Mutex(State())

    var now: Instant {
        state.withLock { $0.now }
    }

    func sleepBetweenClockReads() {
        state.withLock { $0.betweenReads = true }
    }

    /// Preempt the sampler after it took continuous time but before the closing uptime read.
    func pauseBetweenClocks(_ times: Int) {
        state.withLock { $0.pauses = times }
    }

    var uptime: Duration {
        state.withLock { state in
            if state.pauses > 0 {
                state.bracketing.toggle()
                if !state.bracketing {
                    state.pauses -= 1
                    state.now.offset += .milliseconds(4500)
                }
            }
            let value = state.now.offset - state.slept
            if state.betweenReads {
                state.betweenReads = false
                state.slept += .seconds(60)
                state.now.offset += .seconds(60)
            }
            return value
        }
    }

    var minimumResolution: Duration {
        .zero
    }

    /// How many times anything has slept on this clock, including sleeps extended after an early answer.
    var sleeps: Int {
        state.withLock { $0.sleeps }
    }

    func sleep(until deadline: Instant, tolerance _: Duration?) async throws {
        let id = state.withLock { state in
            state.sleeps += 1
            state.nextID += 1
            return state.nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let outcome = state.withLock { state -> SleepOutcome in
                    if state.cancelledBeforeSleeping.remove(id) != nil {
                        return .cancelled
                    }
                    if !state.holdingTimers, deadline <= state.now {
                        return .due
                    }
                    state.sleepers[id] = Sleeper(deadline: deadline, continuation: continuation)
                    return .sleeping(waiters: state.satisfiedWaiters())
                }
                switch outcome {
                case .cancelled: continuation.resume(throwing: CancellationError())
                case .due: continuation.resume()
                case let .sleeping(waiters): waiters.forEach { $0.resume() }
                }
            }
        } onCancel: {
            let (sleeper, waiters) = state.withLock { state in
                guard let sleeper = state.sleepers.removeValue(forKey: id) else {
                    state.cancelledBeforeSleeping.insert(id)
                    return (Sleeper?.none, [CheckedContinuation<Void, Never>]())
                }
                return (sleeper, state.satisfiedWaiters())
            }
            sleeper?.continuation.resume(throwing: CancellationError())
            waiters.forEach { $0.resume() }
        }
    }

    func date(at instant: Instant) -> Date {
        Self.start.addingTimeInterval(Self.seconds(instant.offset) - state.withLock { $0.setBack })
    }

    /// The date of the instant this many seconds after offset zero, while the Mac's clock has not been set back.
    func date(_ seconds: Double) -> Date {
        Self.start.addingTimeInterval(seconds)
    }

    /// Sets the Mac's clock back: every date from now on, of any instant, is this many seconds earlier.
    func setBackDates(by seconds: TimeInterval) {
        state.withLock { $0.setBack += seconds }
    }

    /// Moves the clock and normally wakes every sleeper due. Hold them to deliver an answer before its timer.
    func advance(to seconds: Double, waking: Bool = true, asleep: Bool = false) {
        let (due, waiters) = state.withLock { state in
            let before = state.now
            state.holdingTimers = !waking
            state.now = Instant(offset: .milliseconds(Int64((seconds * 1000).rounded())))
            if asleep {
                state.slept += before.duration(to: state.now)
            }
            let now = state.now
            let due = state.sleepers.filter { waking && $0.value.deadline <= now }
            for id in due.keys {
                state.sleepers.removeValue(forKey: id)
            }
            return (due.values.sorted { $0.deadline < $1.deadline }, state.satisfiedWaiters())
        }
        due.forEach { $0.continuation.resume() }
        waiters.forEach { $0.resume() }
    }

    /// Returns once the tasks sleeping on this clock are exactly those waiting until these times, in seconds, or when
    /// the test's task is cancelled, so a test that would wait forever fails at its time limit instead.
    func waitForSleepers(until seconds: [Double]) async {
        let deadlines = seconds.map { Duration.milliseconds(Int64(($0 * 1000).rounded())) }.sorted()
        let id = state.withLock { state in
            state.nextID += 1
            return state.nextID
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let ready = state.withLock { state in
                    if state.cancelledBeforeSleeping.remove(id) != nil || state.deadlines == deadlines {
                        return true
                    }
                    state.waiters.append(Waiter(id: id, deadlines: deadlines, continuation: continuation))
                    return false
                }
                if ready {
                    continuation.resume()
                }
            }
        } onCancel: {
            let waiter = state.withLock { state -> Waiter? in
                guard let index = state.waiters.firstIndex(where: { $0.id == id }) else {
                    state.cancelledBeforeSleeping.insert(id)
                    return nil
                }
                return state.waiters.remove(at: index)
            }
            waiter?.continuation.resume()
        }
    }

    private static func seconds(_ duration: Duration) -> Double {
        let (seconds, attoseconds) = duration.components
        return Double(seconds) + Double(attoseconds) / 1e18
    }
}
