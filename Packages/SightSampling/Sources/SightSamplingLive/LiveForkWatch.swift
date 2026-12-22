// SPDX-License-Identifier: Apache-2.0

import Darwin
import Dispatch
import SightCore
import SightSampling
import Synchronization

/// The fork watch on this Mac: the kqueue process filter (`EVFILT_PROC` with `NOTE_FORK`, `NOTE_EXEC` and `NOTE_EXIT`,
/// `<sys/event.h>`, kqueue(2)), through Dispatch's process source, for the person's own processes. No privilege, and
/// documented interfaces only.
///
/// - **Watching one very process.** A source watches whatever process holds the pid when the system registers it, so
///   the watch waits for the registration and then confirms that the pid is still this process's (its key, read again
///   by the process reader's rules); otherwise it cancels the source and says the process is gone. A process that has
///   already exited is registered all the same, and its exit comes as a notice at once (seen on the development Mac,
///   for a process exited and not yet reaped, and for one reaped).
/// - **Notices** are kept in the order they come, each once until taken, at most `noticeLimit`; past that they are
///   counted as dropped. The system merges events that come while one waits to be handled, two forks into one, or a
///   fork and an exec into one (seen on the development Mac), so a notice carries neither a number nor an order. An
///   exit ends the process's source.
/// - **One event a process until its notices are taken.** Once a source has given an event, it is suspended until
///   the notices are taken: the system merges what the process does meanwhile into the source's next event, so a
///   process that forks a thousand times while the provider's budget is spent costs the watch one event, not a
///   thousand.
/// - **Waking.** When a notice arrives while none waits to be taken, the watch calls the provider's wake, outside its
///   lock. Events are handled on one serial queue of the watch's own.
///
/// It reads nothing of a process but its key, and logs nothing.
public final class LiveForkWatch: ForkWatch {
    /// The most notices kept until taken.
    public static let noticeLimit = 4096

    /// The most one watch waits for the system to register its source, whatever it is allowed.
    static let registrationWait: Duration = .milliseconds(100)

    /// The events watched, as the kqueue filter's flags.
    static var events: DispatchSource.ProcessEvent {
        DispatchSource.ProcessEvent(rawValue: flag(NOTE_FORK) | flag(NOTE_EXEC) | flag(NOTE_EXIT))
    }

    private struct State {
        var sources: [ProcessKey: any DispatchSourceProcess] = [:]
        var pending: [ForkNotice] = []
        var queued: Set<ForkNotice> = []
        var dropped = 0
        var wake: (@Sendable () -> Void)?
        var events = 0
        /// The processes whose sources are suspended until their notices are taken.
        var suspended: Set<ProcessKey> = []
    }

    private let state = Mutex(State())
    /// A child lives tens of milliseconds: its notices are handled at the default priority, above the looks' utility,
    /// and not above the person's own work.
    let queue = DispatchQueue(
        label: SightProduct.bundleIdentifierPrefix + ".sampling.forks",
        qos: .default
    )
    private let process: ProcessRead<LiveProcessCalls>

    /// Makes a watch for the person whose processes run as `personUserID`.
    public init(personUserID: UInt32) {
        process = ProcessRead(calls: LiveProcessCalls(), personUserID: personUserID)
    }

    deinit {
        state.withLock { state in
            for (key, source) in state.sources {
                source.cancel()
                // A source must not be let go while it is suspended.
                if state.suspended.contains(key) {
                    source.resume()
                }
            }
            state.sources = [:]
            state.suspended = []
        }
    }

    /// How many processes are watched now.
    public var watchedCount: Int {
        state.withLock(\.sources.count)
    }

    /// How many events the system has handed the watch's handler since it was made, each one or several notices.
    public var eventsHandled: Int {
        state.withLock(\.events)
    }

    public func watch(_ key: ProcessKey, waitingAtMost wait: Duration) -> WatchStart {
        watch(key, waitingAtMost: wait) { registered, began, allowed in
            registered.wait(timeout: began + allowed)
        }
    }

    /// How a watch waits for its registration: on the semaphore the registration signals, from the moment the watch
    /// began, for no longer than it is allowed.
    typealias RegistrationWait = (DispatchSemaphore, DispatchTime, DispatchTimeInterval) -> DispatchTimeoutResult

    /// Starts watching a process, waiting for its registration through `awaiting`: a test stands in for the wait to see
    /// how long it is allowed, or to wait however long a busy Mac takes, since no test decides on the wall clock.
    func watch(_ key: ProcessKey, waitingAtMost wait: Duration, awaiting: RegistrationWait) -> WatchStart {
        if state.withLock({ $0.sources[key] != nil }) {
            return .watched()
        }
        let source = DispatchSource.makeProcessSource(identifier: key.pid, eventMask: Self.events, queue: queue)
        let registered = DispatchSemaphore(value: 0)
        source.setRegistrationHandler {
            registered.signal()
        }
        source.setEventHandler { [weak self, weak source] in
            guard let self, let source else { return }
            received(source.data.rawValue, for: key)
        }
        let allowed = max(.zero, min(wait, Self.registrationWait)).components
        let allowedNanoseconds = allowed.seconds * 1_000_000_000 + allowed.attoseconds / 1_000_000_000
        let began = DispatchTime.now()
        source.resume()
        let outcome = awaiting(registered, began, .nanoseconds(Int(allowedNanoseconds)))
        let waited = Duration.nanoseconds(Int64(clamping: DispatchTime.now().uptimeNanoseconds
                - began.uptimeNanoseconds))
        guard outcome == .success else {
            source.cancel()
            return .failed(.notSupported, after: waited)
        }
        // The source watches whatever process held the pid when it was registered: this one, if it holds it still.
        if case let .failure(failure) = process.confirm(key) {
            source.cancel()
            return .failed(failure, after: waited)
        }
        state.withLock { $0.sources[key] = source }
        return .watched(after: waited)
    }

    public func stopWatching(_ key: ProcessKey) {
        state.withLock { state in
            guard let source = state.sources.removeValue(forKey: key) else { return }
            source.cancel()
            // A source must not be let go while it is suspended.
            if state.suspended.remove(key) != nil {
                source.resume()
            }
        }
    }

    /// Takes the notices received since the last call, and lets the sources that gave them deliver again: what they
    /// saw meanwhile comes merged into one event each.
    public func takeNotices() -> ForkNotices {
        state.withLock { state in
            defer {
                state.pending = []
                state.queued = []
                state.dropped = 0
                for key in state.suspended {
                    state.sources[key]?.resume()
                }
                state.suspended = []
            }
            return ForkNotices(notices: state.pending, dropped: state.dropped)
        }
    }

    public func setWake(_ wake: @escaping @Sendable () -> Void) {
        state.withLock { $0.wake = wake }
    }

    /// Takes in one event of a watched process, whose flags may be several merged.
    private func received(_ flags: UInt, for key: ProcessKey) {
        var notices: [ForkNotice] = []
        if flags & Self.flag(NOTE_EXEC) != 0 {
            notices.append(.execed(key))
        }
        if flags & Self.flag(NOTE_FORK) != 0 {
            notices.append(.forked(key))
        }
        let exited = flags & Self.flag(NOTE_EXIT) != 0
        if exited {
            notices.append(.exited(key))
        }
        let (wake, ended) = state.withLock { state -> ((@Sendable () -> Void)?, (any DispatchSourceProcess)?) in
            state.events += 1
            let wasEmpty = state.pending.isEmpty && state.dropped == 0
            for notice in notices where !state.queued.contains(notice) {
                if state.pending.count < Self.noticeLimit {
                    state.pending.append(notice)
                    state.queued.insert(notice)
                } else {
                    state.dropped += 1
                }
            }
            let ended = exited ? state.sources.removeValue(forKey: key) : nil
            if !exited, let source = state.sources[key], state.suspended.insert(key).inserted {
                // Its notices wait to be taken: until they are, the system merges what the process does into the
                // source's next event, and does not hand the watch an event for each fork.
                source.suspend()
            }
            let hasNews = !state.pending.isEmpty || state.dropped > 0
            return (wasEmpty && hasNews ? state.wake : nil, ended)
        }
        ended?.cancel()
        wake?()
    }

    /// One of the kqueue filter's flags as Dispatch's mask holds it, whichever integer type the header gives it.
    static func flag(_ value: some BinaryInteger) -> UInt {
        UInt(UInt32(truncatingIfNeeded: value))
    }
}
