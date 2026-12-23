// SPDX-License-Identifier: Apache-2.0

import Synchronization

/// What a fixture keeps, and the tasks that wait for it to come to something, each let go by the change that brings it
/// about: a test waits for what happened, never for time. (`SightActors`' session tests keep one like it; a test
/// target cannot use another package's.)
///
/// **Every wait answers cancellation.** It returns at once when its task is cancelled, whatever it waited for, and so
/// does every wait that task makes afterwards. That is how a suite's time limit ends a hung test: it records the
/// failure and cancels the test's task, which then runs to its end without waiting for anything.
final class WatchedState<State: Sendable>: Sendable {
    private struct Waiter {
        let isMet: @Sendable (State) -> Bool
        let continuation: CheckedContinuation<Bool, Never>
    }

    private struct Kept {
        var state: State
        var waiters: [Int: Waiter] = [:]
        var nextWaiter = 0
    }

    private let kept: Mutex<Kept>

    init(_ state: State) {
        kept = Mutex(Kept(state: state))
    }

    /// The state now.
    var now: State {
        kept.withLock { $0.state }
    }

    /// Changes the state, and lets go every task whose condition the change meets.
    @discardableResult
    func update<Result: Sendable>(_ change: @Sendable (inout State) -> Result) -> Result {
        let (result, met) = kept.withLock { kept in
            let result = change(&kept.state)
            let met = kept.waiters.filter { $0.value.isMet(kept.state) }
            for id in met.keys {
                kept.waiters[id] = nil
            }
            return (result, met.values.map(\.continuation))
        }
        met.forEach { $0.resume(returning: true) }
        return result
    }

    /// Waits until the state meets a condition, and says that it did; `false` when the waiting task was cancelled
    /// first.
    func wait(until isMet: @escaping @Sendable (State) -> Bool) async -> Bool {
        let id = kept.withLock { kept in
            kept.nextWaiter += 1
            return kept.nextWaiter
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // A cancellation before this finds no waiter to let go, so it is asked for here, under the same lock.
                let answer = kept.withLock { kept -> Bool? in
                    if isMet(kept.state) {
                        return true
                    }
                    if Task.isCancelled {
                        return false
                    }
                    kept.waiters[id] = Waiter(isMet: isMet, continuation: continuation)
                    return nil
                }
                if let answer {
                    continuation.resume(returning: answer)
                }
            }
        } onCancel: {
            kept.withLock { $0.waiters.removeValue(forKey: id) }?.continuation.resume(returning: false)
        }
    }
}

/// The value a task gives, or `nil` when the task that waits for it is cancelled first. `Task.value` does not answer
/// cancellation, so a test never waits on it alone: the task may be the very thing that is broken.
func value<Success: Sendable>(of task: Task<Success, Never>) async -> Success? {
    let given = WatchedState<Success?>(nil)
    let relay = Task {
        let value = await task.value
        given.update { $0 = value }
    }
    defer { relay.cancel() }
    return await given.wait { $0 != nil } ? given.now : nil
}
