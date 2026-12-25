// SPDX-License-Identifier: Apache-2.0

import Synchronization

/// A clock that moves only when the test moves it. It begins at zero.
final class ScriptedClock: Sendable {
    /// A wait that ends at a moment of the clock.
    private struct Sleeper {
        let until: Duration
        /// Given whether the moment has come. It has not where the task was cancelled.
        let call: CheckedContinuation<Bool, Never>
    }

    private struct State {
        var now = Duration.zero
        var sleepers: [Int: Sleeper] = [:]
        var sleepersMade = 0
        var waitingForSleepers: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    /// The moment it stands at.
    var now: Duration {
        state.withLock { $0.now }
    }

    /// How many wait for it now.
    var sleeping: Int {
        state.withLock { $0.sleepers.count }
    }

    /// Moves it on, and ends each wait whose moment has come.
    func pass(_ time: Duration) {
        let due = state.withLock { state in
            state.now += time
            let due = state.sleepers.filter { $0.value.until <= state.now }
            for token in due.keys {
                state.sleepers[token] = nil
            }
            return due.values.map(\.call)
        }
        for call in due {
            call.resume(returning: true)
        }
    }

    /// Comes back once something waits for it, or where the test is cancelled, as one over its time limit is.
    func somethingSleeps() async {
        await withTaskCancellationHandler {
            await withCheckedContinuation { call in
                let isThere = state.withLock { state in
                    guard state.sleepers.isEmpty, !Task.isCancelled else { return true }
                    state.waitingForSleepers.append(call)
                    return false
                }
                if isThere {
                    call.resume()
                }
            }
        } onCancel: {
            let waiting = state.withLock { state in
                defer { state.waitingForSleepers = [] }
                return state.waitingForSleepers
            }
            for call in waiting {
                call.resume()
            }
        }
    }

    /// Waits until a moment, or throws where the task is cancelled before it.
    func sleep(until moment: Duration) async throws {
        let token = state.withLock { state in
            state.sleepersMade += 1
            return state.sleepersMade
        }
        let hasCome = await withTaskCancellationHandler {
            await withCheckedContinuation { fallAsleep(until: moment, token: token, call: $0) }
        } onCancel: {
            state.withLock { $0.sleepers.removeValue(forKey: token) }?.call.resume(returning: false)
        }
        guard hasCome else { throw CancellationError() }
    }

    private func fallAsleep(until moment: Duration, token: Int, call: CheckedContinuation<Bool, Never>) {
        // Read once: a task that is cancelled after this finds its sleeper there, and wakes it.
        let (isAsleep, waiting) = state.withLock { state in
            guard state.now < moment, !Task.isCancelled else { return (false, [CheckedContinuation<Void, Never>]()) }
            state.sleepers[token] = Sleeper(until: moment, call: call)
            defer { state.waitingForSleepers = [] }
            return (true, state.waitingForSleepers)
        }
        for waiter in waiting {
            waiter.resume()
        }
        if !isAsleep {
            call.resume(returning: !Task.isCancelled)
        }
    }
}
