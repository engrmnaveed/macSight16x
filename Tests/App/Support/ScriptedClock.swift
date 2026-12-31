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

    /// A test that waits until so many wait for the clock.
    private struct Watcher {
        let count: Int
        let call: CheckedContinuation<Void, Never>
    }

    private struct State {
        var now = Duration.zero
        var sleepers: [Int: Sleeper] = [:]
        var sleepersMade = 0
        var watchers: [Watcher] = []
        var isGivenUp = false
    }

    private let state = Mutex(State())

    /// The moment it stands at.
    var now: Duration {
        state.withLock { $0.now }
    }

    func isWaiting(until moment: Duration) -> Bool {
        state.withLock { $0.sleepers.values.contains { $0.until == moment } }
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

    /// Comes back once something waits for it, or so many do at the same time.
    func somethingSleeps(times count: Int = 1) async {
        await withCheckedContinuation { call in
            let isThere = state.withLock { state in
                guard !state.isGivenUp, state.sleepers.count < count else { return true }
                state.watchers.append(Watcher(count: count, call: call))
                return false
            }
            if isThere {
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
        let (isAsleep, seen) = state.withLock { state in
            guard state.now < moment, !state.isGivenUp, !Task.isCancelled else { return (false, [Watcher]()) }
            state.sleepers[token] = Sleeper(until: moment, call: call)
            let count = state.sleepers.count
            defer { state.watchers.removeAll { $0.count <= count } }
            return (true, state.watchers.filter { $0.count <= count })
        }
        for watcher in seen {
            watcher.call.resume()
        }
        if !isAsleep {
            call.resume(returning: !Task.isCancelled)
        }
    }

    /// The test has run out its time. The moment of every wait has come now, and of every later one at once.
    func giveUp() {
        let (sleepers, watchers) = state.withLock { state in
            state.isGivenUp = true
            defer { (state.sleepers, state.watchers) = ([:], []) }
            return (state.sleepers.values.map(\.call), state.watchers.map(\.call))
        }
        for call in sleepers {
            call.resume(returning: true)
        }
        for call in watchers {
            call.resume()
        }
    }
}
