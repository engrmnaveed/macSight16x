// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightSampling
import Synchronization

/// A fork watch that hands out the notices a test puts in, watches only the processes the test says are alive, and
/// notes every start and stop.
final class ScriptedForkWatch: ForkWatch {
    private struct State {
        var alive: Set<ProcessKey>
        var watched: Set<ProcessKey> = []
        var started: [ProcessKey] = []
        var stopped: [ProcessKey] = []
        var notices: [ForkNotice] = []
        var dropped = 0
        var wake: (@Sendable () -> Void)?
        var wakes = 0
        var waits: [Duration] = []
    }

    private let state: Mutex<State>
    /// How long the system takes to register each watch: one that takes longer than allowed is not registered.
    private let registration: Duration

    init(alive: Set<ProcessKey> = [], registration: Duration = .zero) {
        state = Mutex(State(alive: alive))
        self.registration = registration
    }

    /// Lets the watch watch these processes too.
    func live(_ keys: ProcessKey...) {
        state.withLock { $0.alive.formUnion(keys) }
    }

    func watch(_ process: ProcessKey, waitingAtMost wait: Duration) -> WatchStart {
        state.withLock { state in
            state.waits.append(wait)
            guard registration <= wait else { return .failed(.notSupported, after: wait) }
            guard state.alive.contains(process) else { return .failed(.gone, after: registration) }
            state.watched.insert(process)
            state.started.append(process)
            return .watched(after: registration)
        }
    }

    /// The most each watch tried was allowed to wait, in order.
    var waits: [Duration] {
        state.withLock(\.waits)
    }

    func stopWatching(_ process: ProcessKey) {
        state.withLock { state in
            state.watched.remove(process)
            state.stopped.append(process)
        }
    }

    /// Posts a notice, and wakes the provider if none was waiting.
    func post(_ notices: ForkNotice..., dropped: Int = 0) {
        let wake = state.withLock { state -> (@Sendable () -> Void)? in
            let wasEmpty = state.notices.isEmpty && state.dropped == 0
            state.notices += notices
            state.dropped += dropped
            guard wasEmpty else { return nil }
            state.wakes += 1
            return state.wake
        }
        wake?()
    }

    /// Leaves a notice with the watch and wakes no one: the test runs what the wake would have started.
    func leave(_ notice: ForkNotice) {
        state.withLock { $0.notices.append(notice) }
    }

    func takeNotices() -> ForkNotices {
        state.withLock { state in
            defer {
                state.notices = []
                state.dropped = 0
            }
            return ForkNotices(notices: state.notices, dropped: state.dropped)
        }
    }

    func setWake(_ wake: @escaping @Sendable () -> Void) {
        state.withLock { $0.wake = wake }
    }

    var watched: Set<ProcessKey> {
        state.withLock(\.watched)
    }

    var started: [ProcessKey] {
        state.withLock(\.started)
    }

    var stopped: [ProcessKey] {
        state.withLock(\.stopped)
    }

    var waiting: Int {
        state.withLock(\.notices.count)
    }
}
