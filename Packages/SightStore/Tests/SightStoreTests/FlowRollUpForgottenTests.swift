// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Testing

/// A far end that is cleared leaves the roll-ups with the write that clears it, though the job had counted the
/// connection at its place (store.md §15.10). What the scrub folds is in `FlowStoreScrubRollUpTests`.
struct FlowRollUpForgottenTests {
    /// The job may have run while the connection was still taken for a helper's. Nothing then waits for the next one,
    /// whether the connection is open or has ended.
    @Test(arguments: [false, true])
    func `a revision to a browser takes its place out of the roll-ups at once`(isOver: Bool) async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow.exact(1, Made.app(named: "Helper", 4242, .provisional))
        let other = try Made.app(named: "Other", 5000)
        try await fixture.write(
            flow.opened(fixture.exact), MadeFlow.seen(2, at: 9, to: 8, other).opened(fixture.looks)
        )
        if isOver {
            try await fixture.write(flow.ended(at: 10).updated())
        }
        try await fixture.flows.pool.write { connection in
            try connection.execute(
                sql: "UPDATE destination SET key = ? WHERE id = 2",
                arguments: [Data(MadeServices.key(MadeServices.ownHost).bytes)]
            )
        }
        try await fixture.roll()
        let over = isOver ? "1" : "0"
        #expect(try await fixture.rows(RolledRows.hours) == [
            ["0", "Helper", "2", MadeServices.service, "1", over], ["0", "Other", "0", "NULL", "1", "0"],
        ])
        try await fixture.write(flow.revised(Made.app(named: "Browser", 4242, .revised), keepsFarEnd: false))
        #expect(try await fixture.rows(RolledRows.minutes) == [
            ["0", "Browser", "1", "1", over], ["0", "Other", "3", "1", "0"],
        ])
        #expect(try await fixture.rows(RolledRows.hours) == [
            ["0", "Browser", "3", "NULL", "1", over], ["0", "Other", "0", "NULL", "1", "0"],
        ])
        #expect(try await fixture.rows(RolledRows.destinations) == [["1"], ["3"]])
    }

    /// A browser's helper leaves many in one minute. Made again for each, an hour would hold the writer for long.
    @Test func `a batch that clears many far ends makes their minute and their hour again once`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let helper = try Made.app(named: "Helper", 4242, .provisional)
        let flows = try (UInt8(1) ... 20).map { try MadeFlow.seen($0, at: 5, to: $0, helper) }
        try await fixture.store.write(FlowBatch(changes: flows.map { try $0.opened(fixture.looks) }))
        try await fixture.roll()
        try await fixture.noteWrites()
        let browser = try Made.app(named: "Browser", 4242, .revised)
        try await fixture.store.write(FlowBatch(changes: flows.map { try $0.revised(browser, keepsFarEnd: false) }))
        #expect(try await fixture.rows(RolledRows.written) == [
            ["DELETE flow_hour", "1"], ["DELETE flow_minute", "20"], ["INSERT flow_hour", "1"],
            ["INSERT flow_minute", "1"],
        ])
        #expect(try await fixture.rows(RolledRows.minutes) == [["0", "Browser", "1", "20", "0"]])
        #expect(try await fixture.rows(RolledRows.destinations) == [["1"]])
    }

    /// Everything a batch clears is settled together at its end, but for a place that something else reaches first.
    @Test func `a connection to a place the same batch let go of is the first there`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        let flow = try MadeFlow.exact(1, Made.app(named: "Helper", 4242, .provisional))
        try await fixture.write(flow.opened(fixture.exact))
        try await fixture.roll()
        let next = try MadeFlow.seen(2, at: 20, Made.app(named: "Other", 5000))
        try await fixture.write(
            flow.revised(Made.app(named: "Browser", 4242, .revised), keepsFarEnd: false), next.opened(fixture.looks)
        )
        let record = try await fixture.record(next)
        #expect(record.firstContact.forMac == .known(true) && record.firstContact.forActor == .known(true))
        #expect(try await fixture.rows("SELECT first_seen - \(Made.time(0).stored) FROM destination WHERE id > 1") == [
            ["20.0"],
        ])
    }

    /// Nothing tells which row of such a minute counted the connection, so where any of them went is let go.
    @Test func `in a minute that lost connections it takes every place out`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow.exact(1, Made.app(named: "Helper", 4242, .provisional))
        let other = try Made.app(named: "Other", 5000)
        try await fixture.write(
            flow.opened(fixture.exact), MadeFlow.seen(2, at: 9, to: 8, other).opened(fixture.looks),
            MadeFlow.seen(3, at: 9, to: 9, other).opened(fixture.looks),
            MadeFlow.seen(4, at: 61, to: 9, other).opened(fixture.looks)
        )
        try await fixture.roll()
        try await fixture.flows.pool.write { try $0.execute(sql: "DELETE FROM flow WHERE destination = 3") }
        try await fixture.write(flow.revised(Made.app(named: "Browser", 4242, .revised), keepsFarEnd: false))
        #expect(try await fixture.rows(RolledRows.minutes) == [
            ["0", "Helper", "1", "1", "0"], ["0", "Other", "1", "2", "0"], ["1", "Other", "4", "1", "0"],
        ])
        #expect(try await fixture.rows(RolledRows.hours) == [
            ["0", "Helper", "3", "NULL", "1", "0"], ["0", "Other", "3", "NULL", "3", "0"],
        ])
    }

    /// A connection was counted as a helper's, then revised to an app that is only now named as a browser.
    @Test func `a scrub finds a connection the roll-ups still count under the actor it had before`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow.exact(1, Made.app(named: "Helper", 4242, .provisional))
        try await fixture.write(flow.opened(fixture.exact))
        try await fixture.roll()
        try await fixture.write(flow.revised(Made.app(named: "Browser", 4242, .revised)))
        let counted = try await fixture.rows(RolledRows.minutes)
        #expect(counted == [["0", "Helper", "2", "1", "0"]], "the job has yet to run")
        try await fixture.store.scrubFarEnds(of: [Made.appKey("/Applications/Browser.app")])
        #expect(try await fixture.rows(RolledRows.minutes) == [["0", "Browser", "1", "1", "0"]])
        #expect(try await fixture.rows(RolledRows.destinations) == [["1"]])
    }

    /// A minute loses a connection to its age. Then another one in it turns out to be an app's, and that app is named
    /// as a browser only later, when nothing would tell which row had counted it. Whether that connection is still
    /// there by then makes no difference.
    @Test(arguments: [false, true])
    func `a minute that lost connections names no place of one revised since`(isGone: Bool) async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow.exact(1, Made.app(named: "Helper", 4242, .provisional))
        let other = try Made.app(named: "Other", 5000)
        try await fixture.write(
            flow.opened(fixture.exact), MadeFlow.seen(2, at: 9, to: 8, other).opened(fixture.looks),
            MadeFlow.seen(3, at: 9, to: 9, other).opened(fixture.looks),
            MadeFlow.seen(4, at: 61, to: 9, other).opened(fixture.looks)
        )
        try await fixture.roll()
        try await fixture.flows.pool.write { connection in
            // What was deleted is older than the time ages are measured from, as it always is.
            try connection.execute(sql: """
            DELETE FROM flow WHERE destination = 3;
            UPDATE flow_progress SET retention_reference = \(Made.time(900).stored)
            """)
        }
        try await fixture.write(flow.revised(Made.app(named: "Browser", 4242, .revised)))
        try await fixture.roll(2)
        if isGone {
            try await fixture.flows.pool.write { try $0.execute(sql: "DELETE FROM flow WHERE destination = 2") }
        }
        try await fixture.store.scrubFarEnds(of: [Made.appKey("/Applications/Browser.app")])
        #expect(try await fixture.rows(RolledRows.minutes) == [
            ["0", "Helper", "1", "1", "0"], ["0", "Other", "1", "2", "0"], ["1", "Other", "4", "1", "0"],
        ])
        #expect(try await fixture.rows(RolledRows.hours) == [
            ["0", "Helper", "3", "NULL", "1", "0"], ["0", "Other", "3", "NULL", "3", "0"],
        ])
        #expect(try await fixture.rows("SELECT 1 FROM destination WHERE id = 2").isEmpty)
    }

    /// Most minutes lost nothing: the job makes them again, and until it does they stay as they are.
    @Test func `a minute that is whole keeps its places when one of it is revised`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow.exact(1, Made.app(named: "Helper", 4242, .provisional))
        try await fixture.write(
            flow.opened(fixture.exact), MadeFlow.seen(2, at: 9, to: 8).opened(fixture.looks)
        )
        try await fixture.roll()
        try await fixture.flows.pool.write { connection in
            try connection.execute(
                sql: "UPDATE flow_progress SET retention_reference = ?", arguments: [Made.time(900).stored]
            )
        }
        try await fixture.noteWrites()
        try await fixture.write(flow.revised(Made.app(named: "Mail", 4242, .revised)))
        #expect(try await fixture.rows(RolledRows.written).isEmpty)
        try await fixture.roll(2)
        #expect(try await fixture.rows(RolledRows.minutes) == [
            ["0", "Example", "3", "1", "0"], ["0", "Mail", "2", "1", "0"],
        ])
    }

    /// The files are searched, as `FlowStoreScrubFileTests` does, for what the roll-ups may have kept alive.
    @Test func `with the job run in between, revisions to a browser still leave nothing in the files`() async throws {
        let fixture = try await FlowStoreFixture.make(clock: HandClock())
        for (turn, batch) in try LongDay(fixture, .revised).batches(3000).enumerated() {
            try await fixture.store.write(batch)
            try await fixture.roll(turn + 1)
        }
        #expect(await fixture.store.compactIfOwed() == .done)
        let copies = try LongDay.copies(in: fixture)
        #expect(copies.file == .none)
        #expect(copies.log == .none)
        #expect(try await fixture.rows("SELECT count(*) FROM destination") == [["601"]], "the other app's stay")
        #expect(try await fixture.rows("SELECT sum(connections) FROM flow_minute") == [["3000"]])
    }
}
