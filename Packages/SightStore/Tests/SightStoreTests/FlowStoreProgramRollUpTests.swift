// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightFlows
@testable import SightStore
import Testing

/// What clearing by program does to the roll-ups and the contacts of an actor that has other programs too, some of
/// whose connections are gone (store.md §15.8, §15.10).
struct FlowStoreProgramRollUpTests {
    private static let who = "CASE actor.key_kind WHEN 3 THEN 'macOS' ELSE actor.name END"

    /// A place by the last byte of its key, and the place not kept.
    private static let place = "CASE destination.id WHEN 1 THEN 'not kept' ELSE substr(hex(destination.key), -2) END"

    /// Each minute with who, where and how many.
    private static let minutes = """
    SELECT (minute - \(FlowRows.minute)) / 60, \(who), \(place), connections
    FROM flow_minute JOIN actor ON actor.id = flow_minute.actor
      JOIN destination ON destination.id = flow_minute.destination ORDER BY 1, 2, 3
    """

    /// Each hour with who, the class of where, and how many. 0 is the class of a bare address, 3 the one not kept.
    private static let hours = """
    SELECT (hour - \(FlowRows.hour)) / 3600, \(who), class, connections
    FROM flow_hour JOIN actor ON actor.id = flow_hour.actor ORDER BY 1, 2, 3
    """

    /// Each contact with who, where and its two times.
    private static let contacts = """
    SELECT \(who), \(place), contact.first_seen, contact.last_seen
    FROM contact JOIN actor ON actor.id = contact.actor
      JOIN destination ON destination.id = contact.destination ORDER BY 1, 2
    """

    private static let places = "SELECT \(place) FROM destination WHERE id > 1 ORDER BY key"

    /// Some connections, all of them rolled up, and then some of them gone as if by their age.
    private static func made(_ flows: [MadeFlow], gone: [MadeFlow] = []) async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        try await fixture.open(flows)
        try await fixture.rollOnly()
        try await fixture.forget(gone)
        return fixture
    }

    /// The browser's place is in one minute with another program's, and that one is told apart again by the job.
    @Test func `an actor's minutes and hours are made again without the browser's where all is stored`() async throws {
        let fixture = try await Self.made([
            MadeFlow.seen(1, at: 5, to: 1, MadeProgram.helper.forSystem(5001)),
            MadeFlow.seen(2, at: 6, to: 2, MadeProgram.tool.forSystem(5002)),
            MadeFlow.seen(3, at: 7, to: 1, Made.app(named: "Other", 6000)),
            MadeFlow.seen(4, at: 7300, to: 3, MadeProgram.tool.forSystem(5002)),
        ])
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        #expect(try await fixture.rows(Self.minutes) == [
            ["0", "Other", "01", "1"], ["0", "macOS", "not kept", "2"], ["121", "macOS", "03", "1"],
        ], "the first minute waits for the job")
        #expect(try await fixture.rows(Self.hours) == [
            ["0", "Other", "0", "1"], ["0", "macOS", "3", "2"], ["2", "macOS", "0", "1"],
        ])
        try await fixture.rollOnly()
        #expect(try await fixture.rows(Self.minutes) == [
            ["0", "Other", "01", "1"], ["0", "macOS", "02", "1"], ["0", "macOS", "not kept", "1"],
            ["121", "macOS", "03", "1"],
        ])
        #expect(try await fixture.rows(Self.hours) == [
            ["0", "Other", "0", "1"], ["0", "macOS", "0", "1"], ["0", "macOS", "3", "1"], ["2", "macOS", "0", "1"],
        ])
    }

    /// Nothing tells which program made a connection that is gone. Where a row still counts one, the row stops saying
    /// where, and a contact that only such a one made goes.
    @Test func `an actor's rows and contacts of a connection that is gone say where no longer`() async throws {
        let gone = try [
            MadeFlow.seen(1, at: 5, to: 1, MadeProgram.helper.forSystem(5001)),
            MadeFlow.seen(2, at: 7300, to: 2, MadeProgram.tool.forSystem(5002)),
            MadeFlow.seen(3, at: 7310, to: 3, Made.app(named: "Other", 6000)),
        ]
        let left = try [
            MadeFlow.seen(4, at: 14500, to: 5, MadeProgram.tool.forSystem(5002)),
            MadeFlow.seen(5, at: 21700, to: 6, MadeProgram.helper.forSystem(5001)),
        ]
        let fixture = try await Self.made(gone + left, gone: gone)
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        for isRolled in [false, true] {
            if isRolled {
                try await fixture.rollOnly()
            }
            #expect(try await fixture.rows(Self.minutes) == [
                ["0", "macOS", "not kept", "1"], ["121", "Other", "03", "1"], ["121", "macOS", "not kept", "1"],
                ["241", "macOS", "05", "1"], ["361", "macOS", "not kept", "1"],
            ], "rolled again: \(isRolled)")
            #expect(try await fixture.rows(Self.hours) == [
                ["0", "macOS", "3", "1"], ["2", "Other", "0", "1"], ["2", "macOS", "3", "1"],
                ["4", "macOS", "0", "1"], ["6", "macOS", "3", "1"],
            ], "rolled again: \(isRolled)")
        }
        #expect(try await fixture.rows(Self.contacts) == [
            ["Other", "03", "7310.0", "7310.0"], ["macOS", "05", "14500.0", "14500.0"],
        ])
        #expect(try await fixture.rows(Self.places) == [["03"], ["05"]])
    }

    /// The older sighting may have been the browser's. The connection that is left is then the first anyone knows of.
    @Test func `a contact older than an actor's stored connections begins with the first of them`() async throws {
        let older = try MadeFlow.seen(1, at: 5, to: 1, MadeProgram.tool.forSystem(5002))
        let later = try MadeFlow.seen(2, at: 7300, to: 1, MadeProgram.tool.forSystem(5002))
        let helper = try MadeFlow.seen(3, at: 7400, to: 2, MadeProgram.helper.forSystem(5001))
        let fixture = try await Self.made([older, later, helper], gone: [older])
        #expect(try await fixture.record(later).firstContact.forActor == .known(false))
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        #expect(try await fixture.rows(Self.contacts) == [["macOS", "01", "7300.0", "7300.0"]])
        #expect(try await fixture.rows("SELECT first_seen FROM destination WHERE id > 1") == [["7300.0"]])
        let contact = try await fixture.record(later).firstContact
        #expect(contact.forActor == .known(true) && contact.forMac == .known(true))
    }

    /// Neither a connection nor a contact names it any more. Nothing else would take it away before the minute goes.
    @Test func `a place only a minute still names goes when that minute stops saying where`() async throws {
        let gone = try MadeFlow.seen(1, at: 5, to: 1, MadeProgram.helper.forSystem(5001))
        let left = try MadeFlow.seen(2, at: 7300, to: 2, MadeProgram.helper.forSystem(5001))
        let fixture = try await Self.made([gone, left], gone: [gone])
        try await fixture.flows.pool.write { connection in
            try connection.execute(
                sql: "DELETE FROM contact WHERE first_seen = ?",
                arguments: [Made.time(5).stored]
            )
            #expect(connection.changesCount == 1)
        }
        #expect(try await fixture.rows(Self.places) == [["01"], ["02"]])
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        #expect(try await fixture.rows(Self.places).isEmpty)
    }

    /// The writer that settled it was not told that the program is a browser's, and the job had not run since. The
    /// minute still counts the connection under the actor it had at first.
    @Test func `a place the browser had under another actor leaves that actor's rows`() async throws {
        let process = try MadeProgram.helper.process(5001)
        let mail = try Made.app("/Applications/Mail.app", process: process, joinFlags: .provisional)
        let flow = try MadeFlow.seen(1, at: 5, to: 1, mail)
        let fixture = try await Self.made([flow])
        try await fixture.write(flow.revised(MadeProgram.helper.forSystem(5001, joinFlags: .revised)))
        #expect(try await fixture.rows(Self.minutes) == [["0", "Mail", "01", "1"]])
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        #expect(try await fixture.rows(Self.minutes) == [["0", "macOS", "not kept", "1"]])
        #expect(try await fixture.rows(Self.hours) == [["0", "macOS", "3", "1"]])
        #expect(try await fixture.rows(Self.places).isEmpty)
    }

    /// A later version may store a code that this one does not know. Such a signature counts as not read, and does not
    /// keep the rest from being cleared.
    @Test func `a signature this version cannot read says nothing of its program`() async throws {
        let (copy, tool) = (MadeProgram.successor, MadeProgram.tool)
        let fixture = try await Self.made([
            MadeFlow.seen(1, at: 5, to: 1, MadeProgram.copy.forSystem(5001)),
            MadeFlow.seen(2, at: 6, to: 2, copy.forSystem(5002)), MadeFlow.seen(3, at: 7, to: 3, tool.forSystem(5003)),
        ])
        try await fixture.flows.pool.writeWithoutTransaction { connection in
            try connection.execute(sql: "PRAGMA ignore_check_constraints = ON")
            try connection.execute(sql: "UPDATE process SET validity = 99 WHERE pid IN (5002, 5003)")
            try connection.execute(sql: "PRAGMA ignore_check_constraints = OFF")
        }
        #expect(try await fixture.store.scrubFarEnds(of: MadeProgram.browsers).connections == 2)
        #expect(try await fixture.rows(Self.places) == [["03"]])
    }
}

extension FlowStoreFixture {
    /// Takes connections out of the store and leaves what was made of them, as the retention does.
    func forget(_ gone: [MadeFlow]) async throws {
        let ids = gone.map(\.number)
        try await flows.pool.write { connection in
            for number in ids {
                try connection.execute(
                    sql: "DELETE FROM flow WHERE substr(hex(connection), -2) = ?",
                    arguments: [String(format: "%02X", number)]
                )
            }
        }
    }
}
