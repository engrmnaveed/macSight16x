// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Testing

/// What clearing some of an agent's sessions leaves of its others, when some of the connections are gone (store.md
/// §15.8). A contact is the agent's, whichever of its sessions made it; a minute and an hour are one session's.
struct FlowStoreBrowserSessionRestTests {
    private static let day = FlowStoreFixture.day

    /// Each contact by the last byte of its place, with the day it was first and last seen.
    private static let contacts = """
    SELECT substr(hex(destination.key), -2), CAST((contact.first_seen - \(FlowRows.start)) / 86400 AS INTEGER),
      CAST((contact.last_seen - \(FlowRows.start)) / 86400 AS INTEGER)
    FROM contact JOIN destination ON destination.id = contact.destination ORDER BY 1
    """

    /// Each minute or hour that says where, with its session.
    private static func saysWhere(_ tier: RollUpTier) -> String {
        switch tier {
        case .minute: """
            SELECT root_pid, substr(hex(destination.key), -2), connections
            FROM flow_minute JOIN session ON session.id = session JOIN destination ON destination.id = destination
            WHERE destination > 1 ORDER BY 1, 2
            """
        case .hour: "SELECT root_pid, class, connections FROM flow_hour JOIN session ON session.id = session "
            + "WHERE class <> 3 ORDER BY 1"
        }
    }

    private static func pid(_ root: MadeRoot) -> String {
        "\(root.session.process.pid)"
    }

    /// A place that the agent's sessions reached on some days, and what is left of its contact.
    struct Reached: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let visits: [(root: MadeRoot, day: Double)]
        /// The first and the last day of the contact, before the clearing and after it.
        let before: [Int]
        let after: [Int]?
        /// Whether the oldest connection that is left is then the agent's first there.
        var isFirst = false
    }

    /// One browser's session went on from the fifth day to the twenty-fifth, and one was there on the second day for a
    /// moment. All is looked at on the fortieth, when every connection from before the tenth has gone by its age.
    static let reached = [
        Reached(
            testDescription: "the honest alone, before the long one began",
            visits: [(.addedHonest, 1), (.addedHonest, 20)], before: [1, 20], after: [1, 20]
        ),
        Reached(
            testDescription: "the honest first, and a browser's later",
            visits: [(.addedHonest, 1), (.addedHonest, 20), (.added, 25)], before: [1, 25], after: [1, 20]
        ),
        Reached(
            testDescription: "a browser's in the middle",
            visits: [(.addedHonest, 1), (.added, 12), (.addedAgain, 35)], before: [1, 35], after: [1, 35]
        ),
        Reached(
            testDescription: "a browser's first",
            visits: [(.added, 5), (.addedHonest, 20)], before: [5, 20], after: [20, 20], isFirst: true
        ),
        Reached(
            testDescription: "browsers' alone",
            visits: [(.addedSigned, 2), (.added, 5), (.added, 20)], before: [2, 20], after: nil
        ),
        Reached(
            testDescription: "the honest alone, once it is known between the two browsers'",
            visits: [(.addedHonest, 3), (.addedHonest, 20)], before: [3, 20], after: [3, 20]
        ),
        Reached(
            testDescription: "the honest once, long ago, and a browser's since",
            visits: [(.addedHonest, 1), (.added, 25)], before: [1, 25], after: [1, 1]
        ),
        Reached(
            testDescription: "the honest alone, after both",
            visits: [(.addedHonest, 28), (.addedAgain, 39)], before: [28, 39], after: [28, 39], isFirst: true
        ),
    ]

    /// The long session's row says that it was first seen two hours after its first connection, which is gone by now:
    /// only the hour that counted it still tells of it.
    private static func stored(_ reached: [Reached]) async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        try await fixture.store.write(FlowBatch(sessions: [
            MadeSession(
                root: MadeRoot.added.session, program: MadeRoot.added.program, firstSeen: 5 * day + 7200
            ).session(),
        ]))
        var flows: [MadeFlow] = []
        for (index, place) in reached.enumerated() {
            for visit in place.visits {
                let number = UInt8(flows.count + 1)
                try flows.append(MadeFlow.seen(
                    number, at: visit.day * day, to: UInt8(index + 1), visit.root.tool(5000 + Int32(number))
                ).ended(at: visit.day * day + 60))
            }
        }
        try await fixture.open(flows.sorted { $0.firstSeen < $1.firstSeen })
        try await fixture.runDay(at: 40 * day)
        let old = "SELECT count(*) FROM flow WHERE first_seen < \(Made.time(10 * day).stored)"
        #expect(try await fixture.number(old) == 0)
        return fixture
    }

    /// Whether the oldest connection that is left at each place is the agent's first there.
    private static let firsts = """
    SELECT substr(hex(destination.key), -2), ifnull(new_for_actor, -1), min(flow.first_seen)
    FROM flow JOIN destination ON destination.id = flow.destination WHERE destination.id > 1 GROUP BY 1 ORDER BY 1
    """

    /// A contact goes on for as long as the agent comes back, so it can be older than every connection of the honest
    /// sessions that is left. What the browser's cannot have made of it stays.
    @Test func `an honest session's old contact survives the clearing of another`() async throws {
        let fixture = try await Self.stored(Self.reached)
        func rows(_ days: (Reached) -> [Int]?) -> [[String]] {
            Self.reached.enumerated().compactMap { index, place in
                days(place).map { [String(format: "%02X", index + 1)] + $0.map(String.init) }
            }
        }
        #expect(try await fixture.rows(Self.contacts) == rows(\.before))
        try await fixture.store.scrubFarEnds(of: MadeRoot.browsers)
        #expect(try await fixture.rows(Self.contacts) == rows(\.after))
        let firsts = try await fixture.rows(Self.firsts).map { Array($0.prefix(2)) }
        let wanted = Self.reached.enumerated().filter { _, place in
            place.visits.contains { !$0.root.isCleared && $0.day > 10 }
        }.map { index, place in [String(format: "%02X", index + 1), place.isFirst ? "1" : "0"] }
        #expect(firsts == wanted)
        // The one of which nothing honest was seen for a month goes with the next day's work, as it would have.
        try await fixture.runDay(at: 41 * Self.day)
        #expect(try await fixture.rows(Self.contacts) == rows { $0.after == [1, 1] ? nil : $0.after })
    }

    /// The browser's session was first seen as an hour began, and connected once, half an hour later. That connection
    /// is gone by its age, and only the hour still tells of it. It could have been at any moment to the hour's end, so
    /// the contact it made is not taken for the honest session's, which came to the place two weeks later.
    @Test func `a contact made late in a cleared session's last hour begins with the honest one`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        let (browsers, honest) = (MadeRoot.added, MadeRoot.addedHonest)
        try await fixture.store.write(FlowBatch(sessions: [
            MadeSession(root: browsers.session, program: browsers.program, firstSeen: 5 * Self.day).session(),
        ]))
        try await fixture.open([
            MadeFlow.seen(1, at: 5 * Self.day + 1800, to: 1, browsers.tool(5001)).ended(at: 5 * Self.day + 1860),
            MadeFlow.seen(2, at: 20 * Self.day, to: 1, honest.tool(5002)).ended(at: 20 * Self.day + 60),
        ])
        try await fixture.runDay(at: 40 * Self.day)
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 1)
        #expect(try await fixture.rows(Self.contacts) == [["01", "5", "20"]])
        try await fixture.store.scrubFarEnds(of: MadeRoot.browsers)
        #expect(try await fixture.rows(Self.contacts) == [["01", "20", "20"]])
    }

    /// Two sessions of one agent in one minute, of which a connection of each is gone. Nothing could make the minute or
    /// its hour again. Each row counts for one session, so those of the other go on saying where.
    @Test func `a minute that lost connections keeps the places of the other session`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let (browsers, honest) = (MadeRoot.added, MadeRoot.addedHonest)
        try await fixture.open([
            MadeFlow.seen(1, at: 5, to: 1, browsers.tool(5001)), MadeFlow.seen(2, at: 6, to: 2, browsers.tool(5001)),
            MadeFlow.seen(3, at: 7, to: 1, honest.tool(5002)), MadeFlow.seen(4, at: 8, to: 3, honest.tool(5002)),
        ])
        try await fixture.rollOnly()
        try await fixture.flows.pool.write { try $0.execute(sql: "DELETE FROM flow WHERE id IN (2, 4)") }
        try await fixture.store.scrubFarEnds(of: MadeRoot.browsers)
        for isRolled in [false, true] {
            if isRolled {
                try await fixture.rollOnly()
            }
            #expect(try await fixture.rows(Self.saysWhere(.minute)) == [
                [Self.pid(honest), "01", "1"], [Self.pid(honest), "03", "1"],
            ], "rolled again: \(isRolled)")
            #expect(try await fixture.rows(Self.saysWhere(.hour)) == [[Self.pid(honest), "0", "2"]])
            #expect(try await fixture.rows("""
            SELECT connections FROM flow_minute JOIN session ON session.id = session
            WHERE destination = 1 AND root_pid = \(Self.pid(browsers))
            """) == [["2"]], "the counts stay")
        }
    }

    /// The roll-ups count it under the session it had, until the job runs again.
    @Test(arguments: [false, true])
    func `one that came from another session leaves that session's rows`(isRolled: Bool) async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow.seen(1, at: 5, to: 1, MadeRoot.addedHonest.tool(5001, joinFlags: .provisional))
        try await fixture.open([flow, MadeFlow.seen(2, at: 6, to: 2, MadeRoot.addedHonest.tool(5002))])
        try await fixture.rollOnly()
        try await fixture.write(flow.revised(MadeRoot.added.tool(5001, joinFlags: .revised)))
        if isRolled {
            try await fixture.rollOnly()
        }
        try await fixture.store.scrubFarEnds(of: MadeRoot.browsers)
        #expect(try await fixture.rows(Self.saysWhere(.minute)) == [[Self.pid(.addedHonest), "02", "1"]])
        #expect(try await fixture.rows(Self.saysWhere(.hour)) == [[Self.pid(.addedHonest), "0", "1"]])
        #expect(try await fixture.number("SELECT count(*) FROM destination WHERE id > 1") == 1)
    }

    /// It changed its session after its minute had lost a connection. The minute goes on counting it under the session
    /// it had, which is an honest one's, and nothing would tell later that it names a browser's place.
    @Test(arguments: [false, true])
    func `a minute that lost connections names no place of one that changed its session`(isGone: Bool) async throws {
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow.seen(1, at: 5, to: 1, MadeRoot.addedHonest.tool(5001, joinFlags: .provisional))
        try await fixture.open([
            flow, MadeFlow.seen(2, at: 6, to: 2, MadeRoot.addedHonest.tool(5002)),
            MadeFlow.seen(3, at: 7, to: 3, MadeRoot.addedHonest.tool(5002)),
        ])
        try await fixture.rollOnly()
        try await fixture.flows.pool.write { connection in
            // What was deleted is older than the time ages are measured from, as it always is.
            try connection.execute(sql: """
            DELETE FROM flow WHERE id = 3;
            UPDATE flow_progress SET retention_reference = \(Made.time(900).stored)
            """)
        }
        try await fixture.write(flow.revised(MadeRoot.added.tool(5001, joinFlags: .revised)))
        try await fixture.rollOnly()
        if isGone {
            try await fixture.flows.pool.write { try $0.execute(sql: "DELETE FROM flow WHERE id = 1") }
        }
        try await fixture.store.scrubFarEnds(of: MadeRoot.browsers)
        #expect(try await fixture.rows(Self.saysWhere(.minute)).isEmpty)
        #expect(try await fixture.rows(Self.saysWhere(.hour)).isEmpty)
        #expect(try await fixture.rows("SELECT sum(connections) FROM flow_minute") == [["3"]])
        // Where it is gone, its contact is as old, and the same day's work takes that and the place.
        guard !isGone else { return }
        #expect(try await fixture.number("SELECT count(*) FROM destination WHERE hex(key) LIKE '%01'") == 0)
    }
}
