// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// The resolver's latest answer for a process the session engine holds, and whether an answer of no session is in
/// doubt.
public struct ProcessAnswer: Sendable, Hashable {
    /// The answer when the process was last resolved. A process that exited is not resolved again when the registry
    /// file changes: its answer's chain then says it may be incomplete.
    public let attribution: Attribution

    /// Whether the answer names no session though there may have been one, so that "no session" is not known to be
    /// true: the memory dropped a process; or, after a change of registry file, a walk stopped before `launchd`, or a
    /// process on it left a program the file in use knows as an agent, or more than are kept (actors-and-agents §2, "An
    /// answer of no session has a rule of its own"). For a process that had exited at the change it is also set until
    /// the moment under way is resolved. The answer itself cannot carry this, so it travels beside it. Never set for an
    /// answer that names a session, whose chain says it instead.
    public let mayHaveLostSession: Bool

    /// The program the session the answer names was recognized by, or `nil` when the answer names no session. Where the
    /// engine could not tell the program it is `SessionRootProgram.notKnown`. Every answer about a session gives the
    /// one program or says that it is not known, whatever became of the session's root since.
    public let rootProgram: SessionRootProgram?

    /// Whether the answer is not final: a signature it rests on is still to be read, the process's own or that of a
    /// program above it that was not read when the answer was given. If it shows an agent, the process was in that
    /// agent's session all along. A signature that never comes keeps this set for as long as the program runs. An
    /// answer without it changes only by news of the process itself, or by a change of registry file.
    public internal(set) var awaitsSignature = false
}
