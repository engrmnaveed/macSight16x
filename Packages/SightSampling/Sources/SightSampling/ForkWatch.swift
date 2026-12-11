// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One thing the fork watch saw a watched process do.
public enum ForkNotice: Sendable, Hashable {
    /// The process started a child. The notice does not say which: list the process's children to find it.
    case forked(ProcessKey)
    /// The process replaced its program.
    case execed(ProcessKey)
    /// The process exited.
    case exited(ProcessKey)
}

/// The notices a fork watch received since they were last taken, and how many it had to drop.
public struct ForkNotices: Sendable, Hashable {
    /// The notices, oldest first.
    public var notices: [ForkNotice]

    /// How many notices it received but could not keep since they were last taken.
    public var dropped: Int

    /// Makes a batch of notices.
    public init(notices: [ForkNotice], dropped: Int) {
        self.notices = notices
        self.dropped = dropped
    }
}

/// The seam behind which the sampling provider watches the focus processes for children, to catch the ones that
/// connect and exit between two looks.
///
/// The live watch (`LiveForkWatch`: the kqueue process filter through Dispatch's process source) works only for the
/// person's own processes. Tests use scripted watches. A notice says only that something happened, never which child:
/// the provider lists the process's children and reads them itself (`WatchRoundReading`). The system may merge notices
/// that come close together, two forks into one, or a fork and an exec into one, so their number and order carry
/// nothing.
public protocol ForkWatch: Sendable {
    /// Starts watching this very process, waiting at most `wait` for the system to register the watch, or says why it
    /// cannot be watched: `gone` when it has exited or its pid went to another process, `notSupported` when the
    /// system did not register it in time. Says too how long it waited. Watching a process already watched changes
    /// nothing.
    func watch(_ process: ProcessKey, waitingAtMost wait: Duration) -> WatchStart

    /// Stops watching a process. Nothing happens if it was not watched.
    func stopWatching(_ process: ProcessKey)

    /// Takes the notices received since the last call.
    func takeNotices() -> ForkNotices

    /// Sets what to call, from any thread, when a notice arrives while none waits to be taken: the provider then takes
    /// the notices as soon as no look is under way.
    func setWake(_ wake: @escaping @Sendable () -> Void)

    /// Whether this watch can watch anything: a provider whose watch cannot runs no rounds at all.
    var isAvailable: Bool { get }
}

public extension ForkWatch {
    /// A watch can watch, unless it says otherwise.
    var isAvailable: Bool {
        true
    }
}

/// What came of starting to watch one process.
public struct WatchStart: Sendable, Hashable {
    /// Why the process is not watched, or `nil` when it is.
    public var failure: ReadFailure?

    /// How long the watch waited for the system to register it.
    public var waited: Duration

    /// Says what came of it.
    public init(failure: ReadFailure?, waited: Duration) {
        self.failure = failure
        self.waited = waited
    }

    /// The process is watched.
    public static func watched(after waited: Duration = .zero) -> WatchStart {
        WatchStart(failure: nil, waited: waited)
    }

    /// The process is not watched, for that reason.
    public static func failed(_ failure: ReadFailure, after waited: Duration = .zero) -> WatchStart {
        WatchStart(failure: failure, waited: waited)
    }
}

/// A fork watch that watches nothing: for a provider without one.
public struct NoForkWatch: ForkWatch {
    /// Makes a watch that watches nothing.
    public init() {}

    public func watch(_: ProcessKey, waitingAtMost _: Duration) -> WatchStart {
        .failed(.notSupported)
    }

    public func stopWatching(_: ProcessKey) {}

    public func takeNotices() -> ForkNotices {
        ForkNotices(notices: [], dropped: 0)
    }

    public func setWake(_: @escaping @Sendable () -> Void) {}

    /// It watches nothing: the provider runs no rounds and counts no failures.
    public var isAvailable: Bool {
        false
    }
}
