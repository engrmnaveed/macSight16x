// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The row of an app with an agent inside (M2-41).
extension ProgramRowTests {
    /// What an app's own agent connected to is among the app's places, and nothing tells which they are. An agent that
    /// runs inside an app has a row of its own, so of its host nothing is said here.
    @Test func `an app's own agent is said under its addresses, and an agent that runs in it is not`() throws {
        let (cursor, mail, agent) = try (Inside.registered("Cursor"), Actors.app("Mail"), LedgerWords.claudeCode())
        let day = try Ledgers.day(of: Sampled.addresses(4, by: cursor) + Sampled.addresses(1, by: mail)
            + Sampled.addresses(1, by: Actors.app("Slack")) + [Sampled.record(cursor, .notKept)])
        let inside = AgentsInside([Inside.session(agent, in: mail)])
        let rows = LedgerByProgram(day, agentsInside: inside).programs
            .map { ProgramRow($0, of: day, context: LedgerWords.context) }
        #expect(rows.map(\.name.text) == ["Cursor", "Mail", "Slack"])
        #expect(rows.map(\.hasAgentInside) == [true, true, false])
        #expect(rows.map(\.kind) == [.app, .app, .app])
        #expect(rows.map { $0.notes.map(\.text) } == [
            [
                "Sight couldn't keep the address of 1 connection.",
                "This may include what Cursor's own agent connected to.",
            ],
            [], [],
        ])
        #expect(rows.first?.title?.text == "4 addresses", "no address is said to be the agent's")
    }
}
