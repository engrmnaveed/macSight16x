// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

// Review ruling G1: the end rule cannot be misused. It leaves the root out of the members it is given and counts each
// process once, whatever the caller passes. A process that runs the agent is never shown as merely still running after
// the end.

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

    @Test func `a root listed among the members, running the agent, does not hold the session open`() {
        let entry = SessionFixture.member(100, .runsTheAgent, running: true)

        #expect(life(rootRunning: false, [entry]) == .ended(stillRunning: 0))
    }

    @Test func `a root listed among the members is shown as exited, never as still running after the end`() {
        let ended = SessionLife.ended(stillRunning: 0)

        for role in SessionMember.Role.allCases {
            let entry = SessionFixture.member(100, role, running: true)

            #expect(SessionEndRule.standing(of: entry, in: Self.root, life: ended) == .exited)
        }
    }

    @Test(arguments: [
        (SessionLife.running(heldOpenBy: .root), MemberStanding.inTheSession),
        (.running(heldOpenBy: .otherProcessesOfTheAgent), .exited),
        (.ended(stillRunning: 0), .exited),
        (.ended(stillRunning: 2), .exited),
    ])
    func `the root's own standing follows the life, whatever its entry says`(
        life: SessionLife,
        standing: MemberStanding
    ) {
        for running in [true, false] {
            for role in SessionMember.Role.allCases {
                let entry = SessionFixture.member(100, role, running: running)

                #expect(SessionEndRule.standing(of: entry, in: Self.root, life: life) == standing)
            }
        }
    }

    @Test func `a running process of the agent is never shown as still running after the end`() {
        let member = SessionFixture.member(102, .runsTheAgent, running: true)

        // The life that came from these members would not be ended. An entry that says otherwise is out of date.
        #expect(SessionEndRule.standing(of: member, in: Self.root, life: .ended(stillRunning: 0)) == .exited)
        #expect(SessionEndRule.standing(of: member, in: Self.root, life: .ended(stillRunning: 3)) == .exited)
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

    private static func reference(rootRunning: Bool, _ members: [SessionMember]) -> SessionLife {
        let others = members.filter { $0.process != root.process }
        if rootRunning {
            return .running(heldOpenBy: .root)
        }
        if others.contains(where: { $0.role == .runsTheAgent && $0.isRunning }) {
            return .running(heldOpenBy: .otherProcessesOfTheAgent)
        }
        return .ended(stillRunning: Set(others.filter(\.isRunning).map(\.process)).count)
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
                    if entry.role == .runsTheAgent || entry.process == Self.root.process {
                        #expect(standing != .stillRunningAfterTheEnd)
                    }
                }
                checked += 1
            }
        }

        #expect(checked == 3770)
    }
}
