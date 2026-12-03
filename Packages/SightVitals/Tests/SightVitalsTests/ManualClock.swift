// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightVitals
import Synchronization

/// A clock the test moves by hand, so a sampler's schedule can be checked to the exact instant.
///
/// Its dates start at a fixed day, so a test can name the date of any instant with `date(_:)`.
final class ManualClock: VitalsClock {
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
        let deadlines: [Duration]
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct State {
        var now = Instant(offset: .zero)
        var nextID = 0
        var sleepers: [Int: Sleeper] = [:]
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

    var minimumResolution: Duration {
        .zero
    }

    func sleep(until deadline: Instant, tolerance _: Duration?) async throws {
        let id = state.withLock { state in
            state.nextID += 1
            return state.nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let outcome = state.withLock { state -> SleepOutcome in
                    if state.cancelledBeforeSleeping.remove(id) != nil {
                        return .cancelled
                    }
                    if deadline <= state.now {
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
        Self.start.addingTimeInterval(Self.seconds(instant.offset))
    }

    /// The date of the instant this many seconds after offset zero.
    func date(_ seconds: Double) -> Date {
        Self.start.addingTimeInterval(seconds)
    }

    /// Moves the clock to this many seconds after offset zero and wakes every sleeper that is due.
    func advance(to seconds: Double) {
        let (due, waiters) = state.withLock { state in
            state.now = Instant(offset: .milliseconds(Int64((seconds * 1000).rounded())))
            let now = state.now
            let due = state.sleepers.filter { $0.value.deadline <= now }
            for id in due.keys {
                state.sleepers.removeValue(forKey: id)
            }
            return (due.values.sorted { $0.deadline < $1.deadline }, state.satisfiedWaiters())
        }
        due.forEach { $0.continuation.resume() }
        waiters.forEach { $0.resume() }
    }

    /// Returns once the tasks sleeping on this clock are exactly those waiting until these times, in seconds.
    func waitForSleepers(until seconds: [Double]) async {
        let deadlines = seconds.map { Duration.milliseconds(Int64(($0 * 1000).rounded())) }.sorted()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let ready = state.withLock { state in
                if state.deadlines == deadlines {
                    return true
                }
                state.waiters.append(Waiter(deadlines: deadlines, continuation: continuation))
                return false
            }
            if ready {
                continuation.resume()
            }
        }
    }

    private static func seconds(_ duration: Duration) -> Double {
        let (seconds, attoseconds) = duration.components
        return Double(seconds) + Double(attoseconds) / 1e18
    }
}
