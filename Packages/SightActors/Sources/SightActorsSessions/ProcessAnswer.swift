// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// The resolver's latest answer for a process the session engine holds, and whether an answer of no session is in
/// doubt.
public struct ProcessAnswer: Sendable, Hashable {
    /// The answer when the process was last resolved. A process that exited is not resolved again when the registry
    /// file changes: its answer's chain then says it may be incomplete.
    public let attribution: Attribution

    /// Whether the answer names no session while the attribution memory may have lost one above the process: the
    /// process may have been in a session the memory dropped, or one a registry file used before missed, and the walk
    /// does not show otherwise (actors-and-agents §2, "When the doubt of a change ends"), so "no session" is not known
    /// to be true. The answer itself cannot carry this, so it travels beside it. Never set for an answer that names a
    /// session, whose chain says it instead.
    public let mayHaveLostSession: Bool
}
