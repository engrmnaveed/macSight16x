// SPDX-License-Identifier: Apache-2.0

import Foundation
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
