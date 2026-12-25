// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The row of an agent with a session that Sight treats as a browser. Sight could keep where such a session was
/// connected, and does not: the row says so, as the Agents list does, and never that the agent is a browser.
extension ProgramRowTests {
    static let treated = "Sight treats Claude Code as a browser and doesn't keep what it's connected to."

    static let ofSessions = [
        NotKept(testDescription: "a session", ofBrowser: 3, title: "Not kept", notes: [treated]),
        NotKept(
            testDescription: "a session, and another not told in time", ofBrowser: 1, notKept: 1,
            title: "Not kept", notes: [treated, "Sight couldn't keep the address of 1 connection."]
        ),
        // Of the agent as a whole that sentence would not be true.
        NotKept(
            testDescription: "one connection, beside another session's address", addresses: 1, ofBrowser: 1,
            title: nil, notes: ["Sight doesn't keep the address of 1 connection it treats as a browser's."]
        ),
        NotKept(
            testDescription: "three connections, beside another session's addresses", addresses: 2, ofBrowser: 3,
            notKept: 2, title: "2 addresses", notes: [
                "Sight doesn't keep the addresses of 3 connections it treats as a browser's.",
                "Sight couldn't keep the addresses of 2 connections.",
            ]
        ),
    ]

    @Test(arguments: ofSessions)
    func `an agent with a session treated as a browser says that Sight doesn't keep its places`(
        _ row: NotKept
    ) throws {
        let actor = ActorID()
        let (session, other) = try (
            Actors.agent(actor, session: SessionID()), Actors.agent(actor, session: SessionID())
        )
        let records = try Sampled.addresses(row.addresses, by: other)
            + (0 ..< row.ofBrowser).map { _ in Sampled.record(session, .ofBrowsersSession) }
            + (0 ..< row.notKept).map { _ in Sampled.record(other, .notKept) }
        let words = try Self.only(records)
        #expect(words.title?.text == row.title)
        #expect(words.notes.map(\.text) == row.notes)
        #expect(words.lines.count == row.addresses)
        #expect(words.kind == .agent)
    }
}
