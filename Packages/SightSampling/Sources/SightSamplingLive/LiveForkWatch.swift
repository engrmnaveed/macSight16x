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
/// - **Waking.** When a notice arrives while none waits to be taken, the watch calls the provider's wake, outside its
///   lock. Events are handled on one serial queue of the watch's own.
///
/// It reads nothing of a process but its key, and logs nothing.
public final class LiveForkWatch: ForkWatch {
    /// The most notices kept until taken.
    public static let noticeLimit = 4096

    /// How long a watch waits for the system to register its source.
    static let registrationWait: DispatchTimeInterval = .milliseconds(100)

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
        for source in state.withLock({ Array($0.sources.values) }) {
            source.cancel()
        }
    }

    /// How many processes are watched now.
    public var watchedCount: Int {
        state.withLock(\.sources.count)
    }

    public func watch(_ key: ProcessKey) -> Result<Void, ReadFailure> {
        if state.withLock({ $0.sources[key] != nil }) {
            return .success(())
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
        source.resume()
        guard registered.wait(timeout: .now() + Self.registrationWait) == .success else {
            source.cancel()
            return .failure(.notSupported)
        }
        // The source watches whatever process held the pid when it was registered: this one, if it holds it still.
        if case let .failure(failure) = process.confirm(key) {
            source.cancel()
            return .failure(failure)
        }
        state.withLock { $0.sources[key] = source }
        return .success(())
    }

    public func stopWatching(_ key: ProcessKey) {
        state.withLock { $0.sources.removeValue(forKey: key) }?.cancel()
    }

    public func takeNotices() -> ForkNotices {
        state.withLock { state in
            defer {
                state.pending = []
                state.queued = []
                state.dropped = 0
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
