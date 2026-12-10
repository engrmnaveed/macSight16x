// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// Rule 1 (decision #60 a): a session ends when its root has exited and no other process in it that runs the same agent
// is still running. There is no timeout, so no row here has a time in it.

@Suite("When a session ends")
struct SessionEndRuleTests {
    static let root = SessionFixture.root(pid: 100)

    /// One row: what the table says about the root and the other members, and what the rule answers.
    struct Row: CustomTestStringConvertible, Sendable {
        let name: String
        let rootIsRunning: Bool
        let members: [SessionMember]
        let life: SessionLife

        var testDescription: String {
            name
        }
    }

    static let rows: [Row] = [
        Row(name: "root running, nothing else", rootIsRunning: true, members: [], life: .running(heldOpenBy: .root)),
        Row(
            name: "root running, a process of the agent running",
            rootIsRunning: true,
            members: [SessionFixture.member(101, .runsTheAgent, running: true)],
            life: .running(heldOpenBy: .root)
        ),
        Row(
            name: "root running, only other programs running",
            rootIsRunning: true,
            members: [
                SessionFixture.member(101, .runsSomethingElse, running: true),
                SessionFixture.member(102, .runsSomethingElse, running: true),
            ],
            life: .running(heldOpenBy: .root)
        ),
        Row(
            name: "root exited, a process of the agent running",
            rootIsRunning: false,
            members: [SessionFixture.member(101, .runsTheAgent, running: true)],
            life: .running(heldOpenBy: .otherProcessesOfTheAgent)
        ),
        Row(
            name: "root exited, a process of the agent running among other programs",
            rootIsRunning: false,
            members: [
                SessionFixture.member(101, .runsSomethingElse, running: true),
                SessionFixture.member(102, .runsTheAgent, running: true),
                SessionFixture.member(103, .runsTheAgent, running: false),
            ],
            life: .running(heldOpenBy: .otherProcessesOfTheAgent)
        ),
        Row(
            name: "root exited, only other programs running",
            rootIsRunning: false,
            members: [
                SessionFixture.member(101, .runsSomethingElse, running: true),
                SessionFixture.member(102, .runsSomethingElse, running: true),
            ],
            life: .ended(stillRunning: 2)
        ),
        Row(name: "root exited, no other members", rootIsRunning: false, members: [], life: .ended(stillRunning: 0)),
        Row(
            name: "root exited, every other member exited too",
            rootIsRunning: false,
            members: [
                SessionFixture.member(101, .runsTheAgent, running: false),
                SessionFixture.member(102, .runsSomethingElse, running: false),
            ],
            life: .ended(stillRunning: 0)
        ),
        Row(
            name: "root exited, the agent's other processes exited, one other program still running",
            rootIsRunning: false,
            members: [
                SessionFixture.member(101, .runsTheAgent, running: false),
                SessionFixture.member(102, .runsSomethingElse, running: true),
                SessionFixture.member(103, .runsSomethingElse, running: false),
            ],
            life: .ended(stillRunning: 1)
        ),
        Row(
            name: "root running a program of another agent (it replaced its program in place)",
            rootIsRunning: true,
            members: [SessionFixture.member(100, .runsSomethingElse, running: true)],
            life: .running(heldOpenBy: .root)
        ),
        Row(
            name: "root exited, but still listed among the members as running the agent",
            rootIsRunning: false,
            members: [SessionFixture.member(100, .runsTheAgent, running: true)],
            life: .ended(stillRunning: 0)
        ),
    ]

    @Test(arguments: rows)
    func `the rule gives each row its life`(_ row: Row) {
        let life = SessionEndRule.life(of: Self.root, rootIsRunning: row.rootIsRunning, members: row.members)

        #expect(life == row.life)
    }

    @Test(arguments: rows)
    func `the order of the members does not matter`(_ row: Row) {
        let reversed = SessionEndRule.life(
            of: Self.root,
            rootIsRunning: row.rootIsRunning,
            members: row.members.reversed()
        )

        #expect(reversed == row.life)
    }

    @Test func `the same facts give the same answer on any day, since the rule has no clock`() {
        let members = [SessionFixture.member(101, .runsSomethingElse, running: true)]

        let first = SessionEndRule.life(of: Self.root, rootIsRunning: false, members: members)
        let later = SessionEndRule.life(of: Self.root, rootIsRunning: false, members: members)

        #expect(first == .ended(stillRunning: 1))
        #expect(later == first)
    }

    // What a member runs, from what the recognizer said about it.

    @Test(arguments: [
        (nil, SessionMember.Role.runsSomethingElse),
        (AgentMatch(agent: AgentKey(rawValue: "example-agent"), rule: .codeSignature), .runsTheAgent),
        // The same agent found by the other kind of rule is the same agent.
        (AgentMatch(agent: AgentKey(rawValue: "example-agent"), rule: .executablePath), .runsTheAgent),
        (AgentMatch(agent: AgentKey(rawValue: "other-agent"), rule: .codeSignature), .runsSomethingElse),
        (AgentMatch(agent: AgentKey(rawValue: "Example-Agent"), rule: .codeSignature), .runsSomethingElse),
    ])
    func `a member runs the agent exactly when the recognizer names the session's agent`(
        match: AgentMatch?,
        role: SessionMember.Role
    ) {
        #expect(SessionMember.Role(match: match, in: Self.root) == role)
    }

    // What a member is, once the session's life is known.

    @Test(arguments: [
        (true, SessionLife.running(heldOpenBy: .root), MemberStanding.inTheSession),
        (true, .running(heldOpenBy: .otherProcessesOfTheAgent), .inTheSession),
        (false, .running(heldOpenBy: .root), .exited),
        (true, .ended(stillRunning: 1), .stillRunningAfterTheEnd),
        (false, .ended(stillRunning: 0), .exited),
        (false, .ended(stillRunning: 2), .exited),
    ])
    func `a member that outlives its session is shown as still running, never as in it`(
        running: Bool,
        life: SessionLife,
        standing: MemberStanding
    ) {
        let member = SessionFixture.member(101, .runsSomethingElse, running: running)

        #expect(SessionEndRule.standing(of: member, in: Self.root, life: life) == standing)
    }

    @Test func `the life says whether the session is over`() {
        #expect(!SessionLife.running(heldOpenBy: .root).isEnded)
        #expect(!SessionLife.running(heldOpenBy: .otherProcessesOfTheAgent).isEnded)
        #expect(SessionLife.ended(stillRunning: 0).isEnded)
        #expect(SessionLife.ended(stillRunning: 3).isEnded)
    }
}
