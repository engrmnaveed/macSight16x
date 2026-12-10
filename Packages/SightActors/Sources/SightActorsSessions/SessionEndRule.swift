// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// The rule for when a session ends (decision #60 a, actors-and-agents §4).
///
/// A session ends when its root has exited and no other process in it that runs the same agent is still running. The
/// root counts while it runs, whatever program it runs, so a root that replaced its program in place keeps the session
/// open. There is no timeout: no figure tells a long build from a forgotten daemon, so a process that runs something
/// else never holds a session open. It stays attributed, and is shown as still running after the end.
public enum SessionEndRule {
    /// The life of the session of `root`, from whether the root is running and from its other members.
    ///
    /// List each other process of the session once. `members` may include the root; its entry is ignored, since
    /// `rootIsRunning` is what the table says of it.
    public static func life(
        of root: SessionRoot,
        rootIsRunning: Bool,
        members: some Sequence<SessionMember>
    ) -> SessionLife {
        var agentProcessRunning = false
        var otherProgramsRunning = 0
        for member in members where member.process != root.process && member.isRunning {
            switch member.role {
            case .runsTheAgent: agentProcessRunning = true
            case .runsSomethingElse: otherProgramsRunning += 1
            }
        }
        if rootIsRunning {
            return .running(heldOpenBy: .root)
        }
        if agentProcessRunning {
            return .running(heldOpenBy: .otherProcessesOfTheAgent)
        }
        return .ended(stillRunning: otherProgramsRunning)
    }

    /// What a member is, given the life of its session.
    public static func standing(of member: SessionMember, in life: SessionLife) -> MemberStanding {
        guard member.isRunning else { return .exited }
        return life.isEnded ? .stillRunningAfterTheEnd : .inTheSession
    }
}
