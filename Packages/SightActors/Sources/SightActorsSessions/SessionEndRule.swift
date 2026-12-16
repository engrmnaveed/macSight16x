// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The rule for when a session ends (decision #60 a, actors-and-agents §4).
///
/// A session ends when its root has exited and no other process in it that runs the same agent is still running. The
/// root counts while it runs, whatever program it runs, so a root that replaced its program in place keeps the session
/// open. There is no timeout: no figure tells a long build from a forgotten daemon, so a process that runs something
/// else never holds a session open. It stays attributed, and is shown as still running after the end.
///
/// **What the engine passes.** Whether the root is running comes from the process table, and is passed on its own. The
/// members are the session's other processes as the table and the recognizer say. The rule does not trust them to be
/// tidy: it leaves the root out of them, and it counts each process once, so that an entry for the root, or the same
/// process twice, changes nothing. Where one process is listed twice with different answers it counts as running, and
/// as running the agent if either entry says so: the rule claims an end less. A running process of the agent is never
/// shown as merely still running after the end, and a process that is running is never shown as exited.
public enum SessionEndRule {
    /// The life of the session of `root`, from whether the root is running and from its other members.
    public static func life(
        of root: SessionRoot,
        rootIsRunning: Bool,
        members: some Sequence<SessionMember>
    ) -> SessionLife {
        if rootIsRunning {
            return .running(heldOpenBy: .root)
        }
        // Each process once: it is running if any entry of it says so, and runs the agent if any entry of it says so.
        var running: Set<ProcessKey> = []
        var runsTheAgent: Set<ProcessKey> = []
        for member in members where member.process != root.process {
            if member.isRunning {
                running.insert(member.process)
            }
            if member.role == .runsTheAgent {
                runsTheAgent.insert(member.process)
            }
        }
        return life(
            rootIsRunning: false,
            membersRunning: running.count,
            agentMembersRunning: running.intersection(runsTheAgent).count
        )
    }

    /// The same rule from the counts a caller keeps of a session's other members: how many run, root left out and each
    /// once, and how many of those run the agent. The session engine keeps them as members come and go, so that what a
    /// session's end costs does not grow with its members.
    static func life(rootIsRunning: Bool, membersRunning: Int, agentMembersRunning: Int) -> SessionLife {
        if rootIsRunning {
            return .running(heldOpenBy: .root)
        }
        if agentMembersRunning > 0 {
            return .running(heldOpenBy: .otherProcessesOfTheAgent)
        }
        return .ended(stillRunning: membersRunning)
    }

    /// What a member of the session of `session` is, given the session's `life`.
    ///
    /// The root is in the session while the life says it holds it open, whatever its own entry says. Otherwise an entry
    /// that says a process has exited reads as exited, and one that says it is running never does: it is in the session
    /// while the session goes on. After the end, a process of the agent, or the root whatever it runs, that is running
    /// reads as running after the end (`runsAfterTheEnd`), never as merely still running; any other reads as still
    /// running after the end.
    public static func standing(
        of member: SessionMember,
        in session: SessionRoot,
        life: SessionLife
    ) -> MemberStanding {
        let isRoot = member.process == session.process
        if isRoot, life == .running(heldOpenBy: .root) {
            return .inTheSession
        }
        guard member.isRunning else { return .exited }
        guard life.isEnded else { return .inTheSession }
        return isRoot || member.role == .runsTheAgent ? .runsAfterTheEnd : .stillRunningAfterTheEnd
    }
}
