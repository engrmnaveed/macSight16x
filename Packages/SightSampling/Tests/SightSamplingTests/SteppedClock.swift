// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightSampling

/// A clock the test moves by hand, whose sleepers wake when it reaches their deadline. With `wakesEarly`, the next
/// sleeper wakes at once, as a timer that fires before its time. It knows who sleeps and whether it was read, so a test
/// waits for what the provider did with it, never for time (`WatchedState`).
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
        /// How often the time was read since the test last moved the clock.
        var readsSinceMoved = 0
    }

    private let state: WatchedState<State>

    init(continuous: Duration) {
        state = WatchedState(State(now: continuous))
    }

    func wallTime() -> Date {
        Fixture.start
    }

    func continuousTime() -> Duration {
        state.update { state in
            state.readsSinceMoved += 1
            return state.now
        }
    }

    func sleep(until deadline: Duration, tolerance _: Duration) async throws {
        let token = state.update { state -> UInt64 in
            state.nextToken += 1
            return state.nextToken
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                wait(token, until: deadline, continuation)
            }
        } onCancel: {
            let sleeper = state.update { $0.sleepers.removeValue(forKey: token) }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
        // A sleeper that has woken runs the hook, once, before it returns to the timer that slept.
        if let hook = state.update({ state in
            defer { state.afterWaking = nil }
            return state.afterWaking
        }) {
            await hook()
        }
    }

    /// Runs `hook` once, in the next sleeper that wakes, after it wakes and before it returns: for something that must
    /// happen between a timer firing and the look it starts.
    func afterNextWake(_ hook: @escaping @Sendable () async -> Void) {
        state.update { $0.afterWaking = hook }
    }

    /// Wakes the sleeper at once if its task is cancelled, its deadline has come, or the clock is to wake it early;
    /// otherwise keeps it until `advance(to:)` reaches its deadline. Whether the task is cancelled is asked under the
    /// lock: a cancellation before that finds no sleeper to let go.
    private func wait(_ token: UInt64, until deadline: Duration, _ continuation: CheckedContinuation<Void, any Error>) {
        let answer = state.update { state -> Result<Void, any Error>? in
            if Task.isCancelled {
                return .failure(CancellationError())
            }
            state.asked.append(deadline)
            if deadline <= state.now || state.wakesEarly {
                state.wakesEarly = false
                return .success(())
            }
            state.sleepers[token] = Sleeper(deadline: deadline, continuation: continuation)
            return nil
        }
        if let answer {
            continuation.resume(with: answer)
        }
    }

    /// Moves the clock to `time` and wakes every sleeper whose deadline it reached.
    func advance(to time: Duration) {
        let woken = state.update { state -> [Sleeper] in
            state.now = max(state.now, time)
            state.readsSinceMoved = 0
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
        state.update { $0.wakesEarly = true }
    }

    /// The deadlines of the sleepers now waiting.
    var waiting: [Duration] {
        state.now.sleepers.values.map(\.deadline).sorted()
    }

    /// Every deadline asked for, in order.
    var asked: [Duration] {
        state.now.asked
    }

    /// How often the time was read since the test last moved the clock.
    var readsSinceMoved: Int {
        state.now.readsSinceMoved
    }

    /// Waits until a sleeper waits for `deadline`; `false` when the test is cancelled first, as its time limit does.
    func waitForSleeper(at deadline: Duration) async -> Bool {
        await state.wait { $0.sleepers.values.contains { $0.deadline == deadline } }
    }

    /// Waits until `count` sleeps were asked for in all, answered or not; `false` when the test is cancelled first.
    func waitForSleeps(_ count: Int) async -> Bool {
        await state.wait { $0.asked.count >= count }
    }

    /// Waits until the time was read since the test last moved the clock; `false` when the test is cancelled first.
    /// The provider reads it on its actor, so what the reading is part of is done once the actor answers again.
    func waitUntilRead() async -> Bool {
        await state.wait { $0.readsSinceMoved > 0 }
    }
}
