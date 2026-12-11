// SPDX-License-Identifier: Apache-2.0

/// Whether a session is going on, and what keeps it so. It follows from the processes alone: there is no timeout.
///
/// A session is one run of an agent, which may last as long as the app that keeps the agent's process alive, so it is
/// not one task. A session that is `running` is not necessarily busy: that is what idleness says (`IdleRule`).
public enum SessionLife: Sendable, Hashable, Codable {
    /// What holds a running session open.
    public enum Holder: String, Sendable, Hashable, Codable, CaseIterable {
        /// The session's root is running, whatever program it runs now.
        case root
        /// The root has exited, and another process of the session that runs the same agent has not.
        case otherProcessesOfTheAgent
    }

    /// The session is going on.
    case running(heldOpenBy: Holder)

    /// The session is over. `stillRunning` counts its members that run something else and have outlived it. They stay
    /// attributed to the session, but only as still running after it ended, never as the agent acting.
    case ended(stillRunning: Int)

    /// Whether the session is over.
    public var isEnded: Bool {
        switch self {
        case .running: false
        case .ended: true
        }
    }
}

/// What a member is, once its session's life is known.
public enum MemberStanding: String, Sendable, Hashable, Codable, CaseIterable {
    /// Running, in a session that is going on.
    case inTheSession
    /// Running after its session ended. It runs something else than the agent. Never shown as the agent acting.
    case stillRunningAfterTheEnd
    /// Running after its session ended, as a process that would have held the session open: either a member that runs
    /// the session's agent, or the session's root, whatever program the root runs now, the agent or another. The engine
    /// puts no member that runs the agent in an ended session, and a root that runs keeps its session going, so this is
    /// seen only when the engine's memory could not tell that the session had ended (it had let go of what it knew of
    /// it), when the life given is older than the entry, or for a root the table brings back after an exit it only
    /// inferred. Never shown as the session going on, nor as merely still running, nor as the agent acting.
    case runsAfterTheEnd
    /// Gone.
    case exited
}
