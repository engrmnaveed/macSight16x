// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// Clearing where an agent's session connected that turns out to be a browser's, found by the program on its row
/// (store.md §15.8 and §15.9).
struct FlowStoreBrowserSessionTests {
    /// A store in which each session's tool connected twice: to a place of its own, and to one that all of them reach.
    private static func each() async throws -> (fixture: FlowStoreFixture, own: [MadeRoot: MadeFlow]) {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        var own: [MadeRoot: MadeFlow] = [:]
        var changes: [FlowChange] = []
        for root in MadeRoot.allCases {
            let number = UInt8(root.rawValue + 1)
            let tool = try root.tool(5000 + Int32(number))
            let flow = try MadeFlow.seen(number, at: 5, to: number, tool)
            try changes.append(flow.opened(fixture.looks))
            try changes.append(MadeFlow.seen(100 + number, at: 9, to: 200, tool).opened(fixture.looks))
            own[root] = flow
        }
        try await fixture.store.write(FlowBatch(changes: changes))
        try await fixture.loseRoots()
        return (fixture, own)
    }

    private static func cleared(_ fixture: FlowStoreFixture) async throws -> Set<SessionRoot?> {
        try await Set(fixture.records().filter(\.facts.isFarEndNotKept).map(\.attribution.session))
    }

    private static let wanted = Set(MadeRoot.allCases.filter(\.isCleared).map { $0.session as SessionRoot? })

    // MARK: - Which sessions

    /// By signature and by place, and in doubt. Whose connections stay are the same to the last value, but for who was
    /// first at a place that a cleared one had reached before.
    @Test func `what the list says is a browser's or may be is cleared, and no other session`() async throws {
        let (fixture, own) = try await Self.each()
        let before = try await fixture.records()
        let result = try await fixture.store.scrubFarEnds(of: MadeRoot.browsers)
        #expect(result == FlowScrubResult(connections: 2 * Self.wanted.count, compaction: .done))
        #expect(try await Self.cleared(fixture) == Self.wanted)
        for record in try await fixture.records() {
            let was = try #require(before.first { $0.facts.connection == record.facts.connection })
            #expect(record.facts == (record.facts.isFarEndNotKept ? was.facts.farEndNotKept() : was.facts))
            #expect(record.attribution == was.attribution)
            #expect(record.facts.isFarEndNotKept == Self.wanted.contains(record.attribution.session))
        }
        for (root, flow) in own where !root.isCleared {
            let was = try #require(before.first { $0.facts.connection == flow.id })
            #expect(try await fixture.record(flow) == was, "\(root)")
        }
        let kept = MadeRoot.allCases.filter { !$0.isCleared }.count
        #expect(try await fixture.number("SELECT count(*) FROM destination WHERE id > 1") == kept + 1)
        // Of the two agents each has a contact at the place that all reached.
        #expect(try await fixture.number("SELECT count(*) FROM contact") == kept + 2)
    }

    /// The store is told that there are no browsers, and a session of whose program nothing is known is cleared all
    /// the same.
    @Test func `an empty list clears the sessions in doubt`() async throws {
        let (fixture, _) = try await Self.each()
        try await fixture.store.scrubFarEnds(of: [])
        let doubtful = [MadeRoot.unsigned, .notKnown].map { $0.session as SessionRoot? }
        #expect(try await Self.cleared(fixture) == Set(doubtful))
    }

    /// A later version may store a code that this one does not know. The writer keeps no far end in such a session, so
    /// one that is stored there is cleared.
    @Test func `a session whose program this version cannot read is cleared`() async throws {
        let (fixture, _) = try await Self.each()
        try await fixture.damage("UPDATE session SET root_validity = 99 WHERE root_validity IS NOT NULL")
        try await fixture.store.scrubFarEnds(of: MadeRoot.browsers)
        #expect(try await fixture.number("SELECT count(*) FROM flow WHERE destination IS NOT 1") == 0)
        #expect(try await fixture.number("SELECT count(*) FROM contact") == 0)
    }

    /// Nothing of the session's own program is stored but its row.
    @Test(arguments: [MadeRoot.signed, .added])
    func `it is found though only its children connected, and though those are gone`(root: MadeRoot) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open([
            MadeFlow.seen(1, at: 5, to: 1, root.tool(5001)), MadeFlow.seen(2, at: 4000, to: 2, root.tool(5002)),
        ])
        try await fixture.rollOnly()
        try await fixture.flows.pool.write { try $0.execute(sql: "DELETE FROM flow WHERE id = 1") }
        #expect(try await fixture.store.scrubFarEnds(of: MadeRoot.browsers).connections == 1)
        #expect(try await fixture.rows(RolledRows.minutes) == [
            ["0", "NULL", "1", "1", "0"], ["66", "NULL", "1", "1", "0"],
        ])
        #expect(try await fixture.number("SELECT count(*) FROM flow_hour WHERE class = 3 AND connections = 1") == 2)
        #expect(try await fixture.number("SELECT count(*) FROM flow_hour") == 2)
        #expect(try await fixture.number("SELECT count(*) FROM contact") == 0)
        #expect(try await fixture.rows(RolledRows.destinations) == [["1"]])
    }

    /// The minutes are kept for a day longer than the connections and the contacts.
    @Test func `a minute that is all there is left of it names no place any more`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open([MadeFlow.seen(1, at: 5, to: 1, MadeRoot.added.tool(5001)).ended(at: 9)])
        try await fixture.runDay(at: 30.5 * 86400)
        #expect(try await fixture.number("SELECT (SELECT count(*) FROM flow) + (SELECT count(*) FROM contact)") == 0)
        #expect(try await fixture.number("SELECT count(*) FROM flow_minute WHERE destination <> 1") == 1)
        #expect(try await fixture.store.scrubFarEnds(of: MadeRoot.browsers)
            == FlowScrubResult(connections: 0, compaction: .done))
        #expect(try await fixture.rows(RolledRows.minutes) == [["0", "NULL", "1", "1", "1"]])
        #expect(try await fixture.rows(RolledRows.destinations) == [["1"]])
    }

    /// The hours say no place, but which service was used.
    @Test func `an hour that is all there is left of it says no service any more`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open([MadeFlow.seen(1, at: 5, to: 1, MadeRoot.added.tool(5001))])
        try await fixture.rollOnly()
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: "DELETE FROM flow; DELETE FROM flow_minute; DELETE FROM contact")
        }
        #expect(try await fixture.store.scrubFarEnds(of: MadeRoot.browsers)
            == FlowScrubResult(connections: 0, compaction: .done))
        #expect(try await fixture.rows("SELECT class, connections FROM flow_hour") == [["3", "1"]])
    }

    /// The last row that names its place: a contact, where the day's work was cut off before it came to those, and a
    /// minute, where its hour says no service any more and the connection and the contact went by their age. The place
    /// has a host's name, and would keep it until the day's work.
    @Test(arguments: [
        (last: "contact", gone: "DELETE FROM flow; DELETE FROM flow_minute"),
        (last: "minute", gone: """
        DELETE FROM flow; DELETE FROM contact; UPDATE flow_hour SET class = 3, service_key = NULL
        """),
    ])
    func `the last row that names its place goes with the place`(last: String, gone: String) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open([MadeFlow.seen(1, at: 5, to: 1, MadeRoot.added.tool(5001)).ended(at: 9)])
        try await fixture.rollOnly()
        try await fixture.flows.pool.write { try $0.execute(sql: gone) }
        let naming = "SELECT (SELECT count(*) FROM contact) + (SELECT count(*) FROM flow_minute WHERE destination <> 1)"
        #expect(try await fixture.number(naming) == 1)
        try await fixture.store.scrubFarEnds(of: MadeRoot.browsers)
        #expect(try await fixture.number(naming) == 0, "\(last)")
        #expect(try await fixture.rows(RolledRows.destinations) == [["1"]], "\(last)")
    }

    // MARK: - What is not touched

    /// An honest agent may run a browser, and a browser's session may be inside another. Who is around a session, or
    /// what runs in it, says nothing of the program it was recognized by.
    @Test func `an agent that ran a browser keeps it, and so does the session around a browser's`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        let (outer, inner) = (MadeRoot.honest, MadeRoot.signed)
        try await fixture.store.write(FlowBatch(sessions: [
            MadeSession(root: outer.session, program: outer.program).session(),
            MadeSession(root: inner.session, program: inner.program, outer: outer.session).session(),
        ]))
        let helper = PipelineProgram.helper(5001)
        let browser = try FlowProcess(
            key: helper.key, path: .known(ObservedString(helper.path)), name: .unknown(.notReported),
            signing: .known(Made.signing(helper.identifier)), parent: .unknown(.notReported), account: .known(.person)
        )
        let kept = try [
            MadeFlow.seen(1, at: 5, to: 1, outer.attribution(of: browser)),
            MadeFlow.seen(2, at: 6, to: 2, outer.tool(5002)),
        ]
        let gone = try MadeFlow.seen(3, at: 7, to: 3, inner.tool(5003))
        try await fixture.open(kept + [gone])
        try await fixture.rollOnly()
        let before = try await fixture.contents()
        try await fixture.store.scrubFarEnds(of: MadeRoot.browsers)
        #expect(try await fixture.records().map(\.facts.isFarEndNotKept) == [false, false, true])
        let after = try await fixture.contents()
        for table in FlowRows.tables {
            let (was, now) = try (#require(before[table]), #require(after[table]))
            let same = was.filter(now.contains).count
            let changed: Int? = switch table {
            // The connection, its contact, its place, its minute and its hour.
            case "flow", "contact", "destination", "flow_minute", "flow_hour": 1
            // The next revision.
            case "flow_progress": 1
            default: 0
            }
            #expect(was.count - same == changed, "\(table)")
        }
    }

    // MARK: - Again

    @Test func `cleared again nothing changes, and the day's search writes nothing`() async throws {
        let (fixture, _) = try await Self.each()
        try await fixture.rollOnly()
        try await fixture.store.scrubFarEnds(of: MadeRoot.browsers)
        let once = try await fixture.contents()
        #expect(try await fixture.store.scrubFarEnds(of: MadeRoot.browsers)
            == FlowScrubResult(connections: 0, compaction: .notOwed))
        #expect(try await fixture.store.clearPrograms() == nil)
        #expect(try await fixture.contents() == once)
    }

    /// What an honest agent did stays for as long as anything of it is kept, also once the store let go of where its
    /// program was: of a session whose path went by its age only the signature is asked about.
    @Test func `a session whose path went by its age is still cleared by its signature, and else stays`() async throws {
        let day = FlowStoreFixture.day
        let fixture = try await FlowStoreFixture.make()
        let roots = [MadeRoot.addedSigned, .added, .addedHonest]
        try await fixture.store.write(FlowBatch(sessions: roots.map {
            try MadeSession(root: $0.session, program: $0.program, end: (98, 99)).session()
        }))
        try await fixture.open(roots.map { root in
            let number = UInt8(root.rawValue + 1)
            return try MadeFlow.seen(number, at: 50, to: number, root.tool(5000 + Int32(number))).ended(at: 60)
        })
        try await fixture.runDay(at: 32 * day)
        #expect(try await fixture.rows("SELECT count(*), count(root_path) FROM session") == [["3", "0"]])
        #expect(try await fixture.rows("SELECT count(*) FROM flow_hour WHERE class <> 3") == [["3"]])
        let hours = "SELECT root_pid FROM flow_hour JOIN session ON session.id = session WHERE class <> 3 ORDER BY 1"
        let left = [MadeRoot.added, .addedHonest].map { ["\($0.session.process.pid)"] }

        try await fixture.store.scrubFarEnds(of: MadeRoot.browsers)
        #expect(try await fixture.rows(hours) == left)
        let before = try await fixture.contents()
        try await fixture.runDay(at: 33 * day)
        for table in FlowRows.tables where table != "flow_progress" {
            #expect(try await fixture.contents()[table] == before[table], "\(table)")
        }
    }

    // MARK: - Later records

    /// Whoever writes was not told that the store cleared it, and goes on giving its far end.
    @Test func `nothing brings back where a cleared session connected`() async throws {
        let fixture = try await FlowStoreFixture.make()
        var flow = try MadeFlow.exact(1, MadeRoot.added.tool(5001))
        let provisional = try MadeFlow(2, MadeRoot.added.tool(5002, joinFlags: .provisional))
        try await fixture.write(flow.opened(fixture.exact), provisional.opened(fixture.looks))
        try await fixture.store.scrubFarEnds(of: MadeRoot.browsers)
        flow.lastSeen = 80
        flow.bytes = .known(ByteCounts(sent: 300, received: 4000))
        try await fixture.write(
            flow.updated(), provisional.revised(MadeRoot.added.tool(5002, joinFlags: .revised), keepsFarEnd: false)
        )
        #expect(try await fixture.records().map(\.facts.isFarEndNotKept) == [true, true])
        #expect(try await fixture.record(flow).facts == flow.facts().farEndNotKept())
        #expect(try await fixture.number("SELECT count(*) FROM contact") == 0)
        #expect(try await fixture.number("SELECT count(*) FROM destination") == 1)
    }
}
