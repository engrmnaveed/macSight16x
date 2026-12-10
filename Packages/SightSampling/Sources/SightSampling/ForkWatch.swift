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
/// The live watch (kqueue process events, M2-00's fifth part) works only for the person's own processes. Tests use
/// scripted watches.
public protocol ForkWatch: Sendable {
    /// Starts watching this very process, or says why it cannot be watched: `gone` when it has exited or its pid went
    /// to another process.
    func watch(_ process: ProcessKey) -> Result<Void, ReadFailure>

    /// Stops watching a process. Nothing happens if it was not watched.
    func stopWatching(_ process: ProcessKey)

    /// Takes the notices received since the last call.
    func takeNotices() -> ForkNotices
}
