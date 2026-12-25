// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightPolicy
import Testing

/// Whose connections one line stands for (`ConnectionTimeline.sharing`): one program's, as the line names it.
extension ConnectionSharingTests {
    @Test func `a line is one program's, in one session, one account and by one tool`() throws {
        let agent = try Subjects.registered("Claude Code")
        let other = try Subject(
            id: agent.id, session: SessionID(), kind: agent.kind, name: agent.name, basis: agent.basis
        )
        let elsewhere = try Subject(
            id: agent.id, session: agent.session, kind: agent.kind, name: agent.name, basis: agent.basis,
            account: .another
        )
        let bursts = try [
            Self.seen(1, by: agent, at: 0, to: Self.place(1)),
            Self.seen(2, by: agent, at: 1, to: Self.place(2), tools: ["npm"]),
            Self.seen(3, by: other, at: 2, to: Self.place(3)),
            Self.seen(4, by: elsewhere, at: 3, to: Self.place(4)),
            Self.seen(5, by: agent, at: 4, to: Self.place(5)),
            Self.seen(6, by: agent, at: 5, to: Self.place(6), tools: ["npm"]),
            Self.seen(7, by: agent, at: 6, to: Self.place(7), tools: ["curl"]),
            // Two tools in one burst are no one tool's, so the line names none.
            Self.seen(8, by: agent, at: 7, to: Self.place(8), tools: ["curl", "npm"]),
            Self.seen(9, by: elsewhere, at: 8, to: Self.place(9), tools: ["npm"]),
        ]
        #expect(try Self.read(bursts) == [
            "6 A tool Claude Code ran (curl) was connected to \(Self.phrase(Self.place(7))).",
            "3 Claude Code, in another account on this Mac, was connected to 2 addresses.",
            "2 Claude Code was connected to \(Self.phrase(Self.place(3))).",
            "1 A tool Claude Code ran (npm) was connected to 2 addresses.",
            "0 Claude Code was connected to 3 addresses.",
        ])
    }

    /// An open line names no tool an agent ran, as "is talking to" names none, so what tools have open is the agent's.
    @Test func `what an agent's tools have open is counted with its own`() throws {
        let agent = try Subjects.registered("Claude Code")
        #expect(try Self.read([
            Self.seen(1, by: agent, at: 0, to: Self.place(1), open: true),
            Self.seen(2, by: agent, at: 1, to: Self.place(2), open: true, tools: ["npm"]),
        ]) == ["1 Claude Code is connected to 2 addresses."])
    }

    /// How sure Sight is of a process is in no word of a line. A server that an agent started in the background can
    /// outlive its shell and rest on a remembered link, beside the agent's own connections; an app's helper can lose
    /// the process that started it.
    @Test func `one program has one line, however sure Sight is of each of its processes`() throws {
        let agent = try Actors.agent(ActorID(), session: SessionID())
        let app = try Subjects.observed("Slack")
        let byPath = try Actors.agent(agent.id, session: agent.session, rule: .executablePath)
        let weaker = AttributionStrength.allCases.filter { $0 != .observed }
        let pairs = [(agent, byPath)] + [agent, app].flatMap { subject in
            weaker.map { (subject, subject.with(strength: $0, sessionRootRunning: nil)) }
        }
        for (one, other) in pairs {
            let name = one == app ? "Slack" : "Claude Code"
            let open = try [
                Self.seen(1, by: one, at: 0, to: Self.place(1), open: true),
                Self.seen(2, by: other, at: 1, to: Self.place(2), open: true),
                Self.seen(3, by: other, at: 2, to: Self.place(3), open: true),
                Self.seen(4, by: one, at: 3, to: Self.place(4), open: true),
            ]
            #expect(Self.read(open) == ["3 \(name) is connected to 4 addresses."])
            let over = try [one, other, one].enumerated().map { place, subject in
                try Self.seen(UInt64(place + 1), by: subject, at: Double(place), to: Self.place(UInt8(place + 1)))
            }
            #expect(Self.read(over) == ["0 \(name) was connected to 3 addresses."])
        }
    }

    /// The person can say in the middle of a day what a program is. A line of an agent has the agent's mark, so only
    /// two that share a mark share a line.
    @Test func `a program that is said to be no agent keeps its line, and one said to be an agent begins one`() throws {
        let possible = try Subjects.observed("tool", kind: .possibleAgent)
        for (kind, lines) in [(Subject.Kind.program, 1), (.app, 1), (.agent, 2), (.bot, 2)] {
            let said = try Subject(
                id: possible.id, session: nil, kind: kind, name: possible.name, basis: possible.basis
            )
            let bursts = try [
                Self.seen(1, by: possible, at: 0, to: Self.place(1)), Self.seen(2, by: said, at: 1, to: Self.place(2)),
            ]
            #expect(Self.lines(bursts).count == lines, "\(kind)")
        }
    }

    /// macOS is named only on strong ground, so what only looks like a part of it is on another line, as is what
    /// nothing is known about. All that only looks like it has one identifier, so the line's words claim no number.
    @Test func `what is said to be macOS and what only looks like it are never one line`() throws {
        let system = try Subjects.system()
        let bursts = try [
            Self.seen(1, by: system, at: 0, to: Self.place(1)),
            Self.seen(2, by: system.with(strength: .incomplete, sessionRootRunning: nil), at: 1, to: Self.place(2)),
            Self.seen(3, by: system.with(strength: .remembered, sessionRootRunning: nil), at: 2, to: Self.place(3)),
            Self.seen(4, by: system, at: 3, to: Self.place(4)),
        ]
        #expect(Self.read(bursts) == [
            "1 Software that looks like part of macOS was connected to 2 addresses.",
            "0 macOS was connected to 2 addresses.",
        ])
    }

    /// Two bursts of each subject, by turns, a second apart, each to a place of its own.
    static func turns(_ one: Subject, _ other: Subject) throws -> [Burst] {
        try [one, other, one, other].enumerated().map { place, subject in
            try seen(UInt64(place + 1), by: subject, at: Double(place), to: Self.place(UInt8(place + 1)))
        }
    }

    /// A line's words say whether the session's agent is known to have gone, so what was seen before Sight knew and
    /// what was seen after are two lines, though a program has both and the mark beside them is one.
    @Test func `a program left over from a session and one that is from it are two lines`() throws {
        let agent = try Subjects.registered("Claude Code")
        let left = agent.with(strength: .observed, sessionRootRunning: .known(false))
        let from = agent.with(strength: .observed, sessionRootRunning: .unknown(.notCovered))
        #expect(left.shownKind == .program && from.shownKind == .program)
        #expect(!left.isNamed(like: from))
        #expect(try Self.read(Self.turns(left, from)) == [
            "1 A program from Claude Code's session was connected to 2 addresses.",
            "0 A program left over from Claude Code's session was connected to 2 addresses.",
        ])
    }

    /// A program's name can change while it runs, as when an app is updated. No line counts under one name what was
    /// seen under another.
    @Test func `one program under two names has a line for each`() throws {
        let slack = try Subjects.observed("Slack")
        let renamed = try Subject(
            id: slack.id, session: slack.session, kind: slack.kind, name: Subjects.observed("Zed").name,
            basis: slack.basis
        )
        #expect(!slack.isNamed(like: renamed) && slack.isNamed(like: slack))
        #expect(try Self.read(Self.turns(slack, renamed)) == [
            "1 Zed was connected to 2 addresses.", "0 Slack was connected to 2 addresses.",
        ])
    }

    /// Bursts of one actor and session that name it differently, or carry another tool in brackets, are never counted
    /// under one name.
    @Test func `a line never counts under one name what was another's`() throws {
        let agent = try Subjects.registered("Claude Code")
        let left = try Subject(
            id: agent.id, session: agent.session, kind: agent.kind, name: agent.name,
            basis: Subject.Basis(strength: .observed, rule: .codeSignature, sessionRootRunning: .known(false))
        )
        let bursts = try [
            Self.seen(1, by: agent, at: 0, to: Self.place(1)),
            Self.seen(2, by: left, at: 1, to: Self.place(2), tools: ["node"]),
            Self.seen(3, by: agent, at: 2, to: Self.place(3)),
            Self.seen(4, by: left, at: 3, to: Self.place(4), tools: ["curl"]),
            Self.seen(5, by: left, at: 4, to: Self.place(5), tools: ["node"]),
            Self.seen(6, by: left, at: 5, to: Self.place(6)),
        ]
        #expect(try Self.read(bursts) == [
            "5 A program left over from Claude Code's session was connected to \(Self.phrase(Self.place(6))).",
            "3 A program left over from Claude Code's session (curl) was connected to \(Self.phrase(Self.place(4))).",
            "1 A program left over from Claude Code's session (node) was connected to 2 addresses.",
            "0 Claude Code was connected to 2 addresses.",
        ])
    }
}
