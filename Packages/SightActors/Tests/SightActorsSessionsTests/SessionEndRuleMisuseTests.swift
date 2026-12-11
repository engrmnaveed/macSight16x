// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// Review ruling G1: the end rule cannot be misused. It leaves the root out of the members it is given and counts each
// process once, whatever the caller passes. A process that runs the agent is never shown as merely still running after
// the end, and a process that is running is never shown as exited.

@Suite("The end rule given members it should not have been")
struct SessionEndRuleMisuseTests {
    static let root = SessionFixture.root(pid: 100)

    private func life(rootRunning: Bool, _ members: [SessionMember]) -> SessionLife {
        SessionEndRule.life(of: Self.root, rootIsRunning: rootRunning, members: members)
    }

    @Test func `a process listed twice is counted once`() {
        let twice = [
            SessionFixture.member(102, .runsSomethingElse, running: true),
            SessionFixture.member(102, .runsSomethingElse, running: true),
        ]

        #expect(life(rootRunning: false, twice) == .ended(stillRunning: 1))
    }

    @Test func `a process listed twice with two answers counts as running, which claims the end less`() {
        let gone = SessionFixture.member(102, .runsSomethingElse, running: false)
        let running = SessionFixture.member(102, .runsSomethingElse, running: true)

        #expect(life(rootRunning: false, [gone, running]) == .ended(stillRunning: 1))
        #expect(life(rootRunning: false, [running, gone]) == .ended(stillRunning: 1))
    }

    @Test func `a process listed twice with two roles still holds the session open if either runs the agent`() {
        let agent = SessionFixture.member(102, .runsTheAgent, running: true)
        let other = SessionFixture.member(102, .runsSomethingElse, running: true)

        #expect(life(rootRunning: false, [agent, other]) == .running(heldOpenBy: .otherProcessesOfTheAgent))
        #expect(life(rootRunning: false, [other, agent]) == .running(heldOpenBy: .otherProcessesOfTheAgent))
    }

    @Test func `a process listed twice holds the session open if one entry runs the agent and another is running`() {
        // Merged, the process is running (one entry says so) and runs the agent (the other says so).
        let agentGone = SessionFixture.member(102, .runsTheAgent, running: false)
        let otherRunning = SessionFixture.member(102, .runsSomethingElse, running: true)

        #expect(life(rootRunning: false, [agentGone, otherRunning]) == .running(heldOpenBy: .otherProcessesOfTheAgent))
        #expect(life(rootRunning: false, [otherRunning, agentGone]) == .running(heldOpenBy: .otherProcessesOfTheAgent))
    }

    @Test func `a process listed twice that no entry says is running does not hold the session open`() {
        let agentGone = SessionFixture.member(102, .runsTheAgent, running: false)
        let otherGone = SessionFixture.member(102, .runsSomethingElse, running: false)

        #expect(life(rootRunning: false, [agentGone, otherGone]) == .ended(stillRunning: 0))
        #expect(life(rootRunning: false, [otherGone, agentGone]) == .ended(stillRunning: 0))
    }

    @Test func `a root listed among the members, running the agent, does not hold the session open`() {
        let entry = SessionFixture.member(100, .runsTheAgent, running: true)

        #expect(life(rootRunning: false, [entry]) == .ended(stillRunning: 0))
    }

    @Test func `a root listed as running after the end is never shown as merely still running, nor as exited`() {
        let ended = SessionLife.ended(stillRunning: 0)

        for role in SessionMember.Role.allCases {
            let entry = SessionFixture.member(100, role, running: true)

            #expect(SessionEndRule.standing(of: entry, in: Self.root, life: ended) == .runsTheAgentAfterTheEnd)
        }
    }

    @Test(arguments: [
        (false, SessionLife.running(heldOpenBy: .root), MemberStanding.inTheSession),
        (false, .running(heldOpenBy: .otherProcessesOfTheAgent), .exited),
        (false, .ended(stillRunning: 0), .exited),
        (false, .ended(stillRunning: 2), .exited),
        (true, .running(heldOpenBy: .root), .inTheSession),
        (true, .running(heldOpenBy: .otherProcessesOfTheAgent), .inTheSession),
        (true, .ended(stillRunning: 0), .runsTheAgentAfterTheEnd),
        (true, .ended(stillRunning: 2), .runsTheAgentAfterTheEnd),
    ])
    func `the root's own standing follows the life, and a running root is never shown as exited`(
        running: Bool,
        life: SessionLife,
        standing: MemberStanding
    ) {
        for role in SessionMember.Role.allCases {
            let entry = SessionFixture.member(100, role, running: running)

            #expect(SessionEndRule.standing(of: entry, in: Self.root, life: life) == standing)
        }
    }

    @Test func `a running process of the agent is never shown as merely still running after the end, nor as exited`() {
        let member = SessionFixture.member(102, .runsTheAgent, running: true)

        // The life that came from these members would not be ended: an ended session the process came to later, which
        // the engine allows only when its memory could not tell that the session had ended.
        #expect(
            SessionEndRule
                .standing(of: member, in: Self.root, life: .ended(stillRunning: 0)) == .runsTheAgentAfterTheEnd
        )
        #expect(
            SessionEndRule
                .standing(of: member, in: Self.root, life: .ended(stillRunning: 3)) == .runsTheAgentAfterTheEnd
        )
        #expect(
            SessionEndRule.standing(of: member, in: Self.root, life: .running(heldOpenBy: .otherProcessesOfTheAgent))
                == .inTheSession
        )
    }

    // Every combination of up to three entries, among the root and two other processes, against a plain reference.

    private static func entries() -> [SessionMember] {
        [100, 101, 102].flatMap { pid in
            SessionMember.Role.allCases.flatMap { role in
                [true, false].map { SessionFixture.member(pid, role, running: $0) }
            }
        }
    }

    private static func combinations() -> [[SessionMember]] {
        let all = entries()
        var result: [[SessionMember]] = [[]]
        for length in 1 ... 3 {
            var current: [[SessionMember]] = [[]]
            for _ in 0 ..< length {
                current = current.flatMap { prefix in all.map { prefix + [$0] } }
            }
            result += current
        }
        return result
    }

    /// The plain reading of the rule: the root left out, each process once. A process is running if any entry of it
    /// says so, and runs the agent if any entry of it says so.
    private static func reference(rootRunning: Bool, _ members: [SessionMember]) -> SessionLife {
        if rootRunning {
            return .running(heldOpenBy: .root)
        }
        var running: [ProcessKey: Bool] = [:]
        var runsTheAgent: [ProcessKey: Bool] = [:]
        for member in members where member.process != root.process {
            running[member.process] = (running[member.process] ?? false) || member.isRunning
            runsTheAgent[member.process] = (runsTheAgent[member.process] ?? false) || member.role == .runsTheAgent
        }
        let live = running.filter(\.value).map(\.key)
        if live.contains(where: { runsTheAgent[$0] == true }) {
            return .running(heldOpenBy: .otherProcessesOfTheAgent)
        }
        return .ended(stillRunning: live.count)
    }

    @Test func `all 3,770 combinations of up to three entries agree with the reference`() {
        var checked = 0
        for members in Self.combinations() {
            for rootRunning in [true, false] {
                let expected = Self.reference(rootRunning: rootRunning, members)
                let life = life(rootRunning: rootRunning, members)

                #expect(life == expected)
                for entry in members {
                    let standing = SessionEndRule.standing(of: entry, in: Self.root, life: life)
                    let processRunsTheAgent = members
                        .contains { $0.process == entry.process && $0.role == .runsTheAgent }
                    if processRunsTheAgent || entry.process == Self.root.process {
                        #expect(standing != .stillRunningAfterTheEnd)
                    }
                    // Whatever the life says, an entry that says the process is running never reads as exited.
                    if entry.isRunning {
                        #expect(standing != .exited)
                    }
                }
                checked += 1
            }
        }

        #expect(checked == 3770)
    }
}
