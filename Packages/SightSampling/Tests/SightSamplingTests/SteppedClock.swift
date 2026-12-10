// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightSampling
import Synchronization

/// A clock the test moves by hand, whose sleepers wake when it reaches their deadline. With `wakesEarly`, the next
/// sleeper wakes at once, as a timer that fires before its time.
final class SteppedClock: SamplingClock {
    private struct Sleeper {
        let deadline: Duration
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var now: Duration
        var sleepers: [UInt64: Sleeper] = [:]
        var nextToken: UInt64 = 0
        var wakesEarly = false
        var asked: [Duration] = []
        var afterWaking: (@Sendable () async -> Void)?
    }

    private let state: Mutex<State>

    init(continuous: Duration) {
        state = Mutex(State(now: continuous))
    }

    func wallTime() -> Date {
        Fixture.start
    }

    func continuousTime() -> Duration {
        state.withLock(\.now)
    }

    func sleep(until deadline: Duration, tolerance _: Duration) async throws {
        let token = state.withLock { state -> UInt64 in
            state.nextToken += 1
            return state.nextToken
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                wait(token, until: deadline, continuation)
            }
        } onCancel: {
            let sleeper = state.withLock { $0.sleepers.removeValue(forKey: token) }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
        // A sleeper that has woken runs the hook, once, before it returns to the timer that slept.
        if let hook = state.withLock({ state in
            defer { state.afterWaking = nil }
            return state.afterWaking
        }) {
            await hook()
        }
    }

    /// Runs `hook` once, in the next sleeper that wakes, after it wakes and before it returns: for something that must
    /// happen between a timer firing and the look it starts.
    func afterNextWake(_ hook: @escaping @Sendable () async -> Void) {
        state.withLock { $0.afterWaking = hook }
    }

    /// Wakes the sleeper at once if its task is cancelled, its deadline has come, or the clock is to wake it early;
    /// otherwise keeps it until `advance(to:)` reaches its deadline.
    private func wait(_ token: UInt64, until deadline: Duration, _ continuation: CheckedContinuation<Void, any Error>) {
        if Task.isCancelled {
            continuation.resume(throwing: CancellationError())
            return
        }
        let wakeNow = state.withLock { state -> Bool in
            state.asked.append(deadline)
            if deadline <= state.now || state.wakesEarly {
                state.wakesEarly = false
                return true
            }
            state.sleepers[token] = Sleeper(deadline: deadline, continuation: continuation)
            return false
        }
        if wakeNow {
            continuation.resume()
        }
    }

    /// Moves the clock to `time` and wakes every sleeper whose deadline it reached.
    func advance(to time: Duration) {
        let woken = state.withLock { state -> [Sleeper] in
            state.now = max(state.now, time)
            let due = state.sleepers.filter { $0.value.deadline <= state.now }
            for token in due.keys {
                state.sleepers[token] = nil
            }
            return Array(due.values)
        }
        woken.forEach { $0.continuation.resume() }
    }

    /// Lets the next sleeper wake at once, before its deadline.
    func wakeNextEarly() {
        state.withLock { $0.wakesEarly = true }
    }

    /// The deadlines of the sleepers now waiting.
    var waiting: [Duration] {
        state.withLock { $0.sleepers.values.map(\.deadline).sorted() }
    }

    /// Every deadline asked for, in order.
    var asked: [Duration] {
        state.withLock(\.asked)
    }

    /// Waits until a sleeper waits for `deadline`, or a second has passed.
    func waitForSleeper(at deadline: Duration) async -> Bool {
        for _ in 0 ..< 1000 {
            if waiting.contains(deadline) {
                return true
            }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return false
    }
}
