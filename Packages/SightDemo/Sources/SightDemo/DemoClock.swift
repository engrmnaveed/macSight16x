// SPDX-License-Identifier: Apache-2.0

import Foundation
import Synchronization

/// Demo time, which moves only when its owner moves it. The demo providers report each change of the sample
/// day once this clock has reached it.
///
/// Nothing in demo mode reads the system clock. A test moves the clock step by step; the app moves it to the
/// scenario's "now" once its consumers are listening. It only moves forward, so the demo streams keep the provider
/// contract's rule that a stream's times never go back.
public final class DemoClock: Sendable {
    private struct Waiter {
        let time: Date
        let continuation: CheckedContinuation<Bool, Never>
    }

    private struct State {
        var now: Date
        var isFinished = false
        var nextToken = 0
        var waiters: [Int: Waiter] = [:]
    }

    private let state: Mutex<State>

    /// Makes a clock that reads `start` until it is moved.
    public init(start: Date) {
        state = Mutex(State(now: start))
    }

    /// The demo time now.
    public var now: Date {
        state.withLock { $0.now }
    }

    /// Whether the demo has ended: demo time stays where it is, and streams finish once they have reported it.
    public var isFinished: Bool {
        state.withLock { $0.isFinished }
    }

    /// Moves demo time forward to `time`. An earlier time, or a finished clock, changes nothing.
    public func advance(to time: Date) {
        let due = state.withLock { state -> [CheckedContinuation<Bool, Never>] in
            guard !state.isFinished, time > state.now else { return [] }
            state.now = time
            let ready = state.waiters.filter { $0.value.time <= time }
            for token in ready.keys {
                state.waiters[token] = nil
            }
            return ready.values.map(\.continuation)
        }
        for continuation in due {
            continuation.resume(returning: true)
        }
    }

    /// Ends the demo. Every stream reports what happened up to `now`, then finishes.
    public func finish() {
        let waiting = state.withLock { state -> [CheckedContinuation<Bool, Never>] in
            state.isFinished = true
            defer { state.waiters = [:] }
            return state.waiters.values.map(\.continuation)
        }
        for continuation in waiting {
            continuation.resume(returning: false)
        }
    }

    /// Returns `true` once demo time has reached `time`, or `false` if the demo ends first or the task is
    /// cancelled.
    func wait(until time: Date) async -> Bool {
        let token = state.withLock { state -> Int in
            state.nextToken += 1
            return state.nextToken
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                // Registration and the cancellation handler take the same lock, and the task is marked
                // cancelled before its handler runs, so a wait is either resumed here or found by the handler.
                let answer = state.withLock { state -> Bool? in
                    if state.now >= time {
                        return true
                    }
                    if state.isFinished || Task.isCancelled {
                        return false
                    }
                    state.waiters[token] = Waiter(time: time, continuation: continuation)
                    return nil
                }
                if let answer {
                    continuation.resume(returning: answer)
                }
            }
        } onCancel: {
            let waiter = state.withLock { $0.waiters.removeValue(forKey: token) }
            waiter?.continuation.resume(returning: false)
        }
    }
}
