// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightCore
import SightFlows
@testable import SightStore
import Testing

/// What each step of the retention deletes, and what it leaves (store.md §15.11).
struct FlowRetentionTests {
    private static let day = FlowStoreFixture.day

    // MARK: - By age

    @Test func `a connection goes thirty days after its end, and never while it is open`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let cut = 10 * Self.day
        try await fixture.open([
            MadeFlow.seen(1, at: cut - 100).ended(at: cut - 1), MadeFlow.seen(2, at: cut - 100).ended(at: cut),
            MadeFlow.seen(3, at: cut - 100), MadeFlow.seen(4, at: cut - 100).ended(at: cut + 5),
            MadeFlow.seen(5, at: cut + 5),
        ])
        try await fixture.runDay(at: cut + 30 * Self.day)
        #expect(try await fixture.rows("SELECT rev FROM flow ORDER BY rev") == [["2"], ["3"], ["4"], ["5"]])
        #expect(try await fixture.rows("SELECT sum(connections), sum(ended) FROM flow_hour") == [["5", "3"]])
        let hour = Made.time(cut - 3600) ..< Made.time(cut)
        #expect(try await fixture.store.missingConnections(in: hour) == [Made.minute + Int64(cut) - 3600: 1])
    }

    /// A connection may come late, or change, between the last roll-up and the deletion. What is beside it in its
    /// minute is then gone, so nothing could count it any more.
    @Test func `what the roll-ups have yet to count is counted before anything beside it goes`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open([MadeFlow.seen(1, at: 100).ended(at: 101)])
        try await fixture.rollOnly()
        try await fixture.open([MadeFlow.seen(2, at: 110).ended(at: 111), MadeFlow.seen(3, at: 3000).ended(at: 3001)])
        try await fixture.measureAges(from: 31 * Self.day - 7200)
        let counted = "SELECT minute, sum(connections) FROM flow_minute GROUP BY minute ORDER BY minute"
        let first = FlowRows.minute + 60
        #expect(try await fixture.retention { try !$0.expire(.connections) } == false)
        #expect(try await fixture.rows("SELECT rev FROM flow ORDER BY rev") == [["2"], ["3"]], "it was not counted")
        #expect(try await fixture.rows(counted) == [["\(first)", "2"], ["\(first + 2940)", "1"]])
        #expect(try await fixture.rows("SELECT sum(connections) FROM flow_hour") == [["3"]])
        try await fixture.rollOnly()
        try await fixture.retention { _ = try $0.expire(.connections) }
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 0)
        #expect(try await fixture.rows(counted) == [["\(first)", "2"], ["\(first + 2940)", "1"]])
    }

    /// The cut falls in an hour whose first connections are counted and whose later ones are not.
    @Test func `what changed in the cut's own hour is counted before what is beside it goes`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open([MadeFlow.seen(1, at: 100).ended(at: 101)])
        try await fixture.rollOnly()
        try await fixture.open([MadeFlow.seen(2, at: 110).ended(at: 111)])
        try await fixture.measureAges(from: 30 * Self.day + 200)
        try await fixture.retention { _ = try $0.expire(.connections) }
        #expect(try await fixture.rows("SELECT rev FROM flow") == [["2"]])
        try await fixture.rollOnly()
        #expect(try await fixture.rows("SELECT sum(connections) FROM flow_minute") == [["2"]])
        #expect(try await fixture.rows("SELECT sum(connections) FROM flow_hour") == [["2"]])
    }

    /// A connection found gone by a look ends after it was last seen.
    @Test func `one last seen before the cut that ended after it stays`() async throws {
        let fixture = try await FlowStoreFixture.make()
        var flow = try MadeFlow.seen(1, at: 100)
        flow.end = try FlowEnd(time: Made.time(300), isExact: false, isInsideGap: false)
        try await fixture.open([flow])
        try await fixture.rollOnly()
        try await fixture.measureAges(from: 30 * Self.day + 200)
        try await fixture.retention { _ = try $0.expire(.connections) }
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 1)
    }

    @Test func `connections go some at a time, the oldest first`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let count = FlowRetention.connectionsAtOnce + 100
        try await fixture.open((1 ... count).map { number in
            var flow = try MadeFlow.seen(1, at: Double(number)).ended(at: Double(number))
            flow.identifier = Made.id(number)
            return flow
        }.reversed())
        try await fixture.rollOnly()
        try await fixture.measureAges(from: 40 * Self.day)
        #expect(try await fixture.retention { try $0.expire(.connections) } == false)
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 100)
        #expect(try await fixture.number("SELECT min(first_seen) FROM flow") == FlowRows.minute + count - 99)
        #expect(try await fixture.retention { try $0.expire(.connections) })
        #expect(try await fixture.number("SELECT count(*) FROM flow") == 0)
        #expect(try await fixture.number("SELECT sum(connections) FROM flow_minute") == count)
    }

    /// Half a minute would read as a minute in which less happened.
    @Test(arguments: [RollUpTier.minute, .hour])
    func `minutes and hours go whole, those past their time and no other`(tier: RollUpTier) async throws {
        let fixture = try await FlowStoreFixture.make()
        // The third is larger than all one transaction deletes otherwise.
        let sizes = [3000, 3000, FlowRetention.rowsAtOnce + 1, 10, 10]
        try await fixture.plantRollUps(tier, sizes: sizes)
        let cut = Double(tier.seconds) * 4
        try await fixture.measureAges(from: Double(tier.kept) + cut)
        var left: [[Int]] = []
        var isOver = false
        while !isOver, left.count < 10 {
            isOver = try await fixture.retention { try $0.expire(tier == .minute ? .minutes : .hours) }
            try await left.append(fixture.sizesOfRollUps(tier))
        }
        #expect(left == [Array(sizes[1...]), Array(sizes[2...]), Array(sizes[3...]), Array(sizes[4...])])
    }

    @Test func `a minute of coverage goes after a year, whether its run is over or not`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let count = Int64(FlowRetention.rowsAtOnce) + 10
        try await fixture.observe(minutes: 0 ..< count)
        try await fixture.measureAges(from: 365 * Self.day + Double(count - 3) * 60)
        #expect(try await fixture.retention { try $0.expire(.coverage) } == false)
        #expect(try await fixture.number("SELECT count(*) FROM flow_coverage") == 10)
        #expect(try await fixture.retention { try $0.expire(.coverage) })
        #expect(try await fixture.rows("SELECT (minute - \(Made.minute)) / 60 FROM flow_coverage") == [
            ["\(count - 3)"], ["\(count - 2)"], ["\(count - 1)"],
        ])
    }

    @Test func `a gap goes a year after its end`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.flows.pool.write { connection in
            for (start, finish) in [(0.0, 99.0), (0.5, 100), (1, 5000)] {
                try FlowRows.write("flow_gap", FlowRows.gap.merging(FlowRows.columns([
                    "start": FlowRows.start + start, "finish": FlowRows.start + finish,
                ])) { $1 }, in: connection)
            }
        }
        try await fixture.measureAges(from: 365 * Self.day + 100)
        #expect(try await fixture.retention { try $0.expire(.gaps) })
        #expect(try await fixture.rows("SELECT finish - \(FlowRows.start) FROM flow_gap ORDER BY finish") == [
            ["100.0"], ["5000.0"],
        ])
    }

    /// The session itself is kept as long as the hours that name it.
    @Test func `where a session worked and what started it go thirty days after its end`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let id = ProjectID(rawValue: UUID(uuid: (7, 7, 7, 7, 7, 7, 0x40, 7, 0x80, 7, 7, 7, 7, 7, 7, 7)))
        let path = "/Users/example/example"
        let both = try FlowProject(id: id, path: ObservedString(path))
        let onlyPath = try FlowProject(id: nil, path: ObservedString(path))
        let host = FlowSessionFact.known(ObservedString("Terminal"))
        let sessions = [
            MadeSession(root: Made.root(4001), project: .known(both), hostName: host, end: (50, 99)),
            MadeSession(root: Made.root(4002), project: .known(onlyPath), hostName: .absent, end: (50, 99)),
            MadeSession(root: Made.root(4003), project: .unknown(.notReported), hostName: host, end: (50, 99)),
            MadeSession(root: Made.root(4004), end: (50, 99)),
            MadeSession(root: Made.root(4005), project: .known(both), hostName: host, end: (50, 100)),
            MadeSession(root: Made.root(4006), project: .known(both), hostName: host),
        ]
        try await fixture.store.write(FlowBatch(sessions: sessions.map { try $0.session() }))
        try await fixture.measureAges(from: 30 * Self.day + 100)
        #expect(try await fixture.retention { try $0.expire(.sessionDetails) })
        #expect(try await fixture.rows("""
        SELECT root_pid, project_uuid IS NOT NULL, project_path, project_none, project_unknown, host_name, host_none,
          host_unknown FROM session ORDER BY root_pid
        """) == [
            ["4001", "1", "NULL", "0", "NULL", "NULL", "0", "3"], ["4002", "0", "NULL", "0", "3", "NULL", "1", "NULL"],
            ["4003", "0", "NULL", "0", "2", "NULL", "0", "3"], ["4004", "0", "NULL", "1", "NULL", "NULL", "1", "NULL"],
            ["4005", "1", path, "0", "NULL", "Terminal", "0", "NULL"],
            ["4006", "1", path, "0", "NULL", "Terminal", "0", "NULL"],
        ])
    }

    // MARK: - What nothing names

    @Test func `a contact goes thirty days after its last sighting, unless a stored connection backs it`(
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        let other = try Made.app(named: "Other", 5000)
        try await fixture.open([
            MadeFlow.seen(1, at: 5, to: 1).ended(at: 99), MadeFlow.seen(2, at: 5, to: 2),
            MadeFlow.seen(3, at: 5, to: 3).ended(at: 100), MadeFlow.seen(4, at: 5, to: 2, other).ended(at: 9),
        ])
        try await fixture.runDay(at: 30 * Self.day + 100)
        #expect(try await fixture.rows("""
        SELECT hex(destination.key), actor.name FROM contact JOIN destination ON destination.id = contact.destination
        JOIN actor ON actor.id = contact.actor ORDER BY 1
        """) == [["01CB007102", "Example"], ["01CB007103", "Example"]])
    }

    /// Minutes are kept for a day longer than connections, and go on naming where those went.
    @Test func `a process goes with its last connection, a destination with the last that names it`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let other = try Made.app(named: "Other", 5000)
        let processes = "SELECT pid FROM process ORDER BY pid"
        let places = "SELECT substr(hex(key), 9) FROM destination ORDER BY 1"
        try await fixture.open([
            MadeFlow.seen(1, at: 5, to: 1).ended(at: 6), MadeFlow.seen(2, at: 5, to: 2, other),
        ])
        try await fixture.runDay(at: 30 * Self.day + 5)
        #expect(try await fixture.rows(processes) == [["4242"], ["5000"]])
        try await fixture.runDay(at: 31 * Self.day - 60)
        #expect(try await fixture.rows(processes) == [["4242"], ["5000"]], "the day's work was done")
        try await fixture.runDay(at: 31 * Self.day)
        #expect(try await fixture.rows(processes) == [["5000"]])
        #expect(try await fixture.rows(places) == [[""], ["01"], ["02"]], "its minute names it")
        try await fixture.runDay(at: 32 * Self.day)
        #expect(try await fixture.rows(places) == [[""], ["02"]], "the one that is not kept stays")
        #expect(try await fixture.number("SELECT count(*) FROM flow_minute") == 0)
        #expect(try await fixture.number("SELECT sum(connections) FROM flow_hour") == 2)
    }

    /// The search runs while the writer is free, so what it found may be named again before it is deleted.
    @Test func `what was named again since it was found is left`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let (other, third) = try (Made.app(named: "Other", 5000), Made.app(named: "Third", 6000))
        try await fixture.open([
            MadeFlow.seen(1, at: 5, to: 1).ended(at: 6), MadeFlow.seen(2, at: 5, to: 2, other).ended(at: 6),
            MadeFlow.seen(5, at: 5, to: 3, third).ended(at: 6),
        ])
        try await fixture.flows.pool.write { try $0.execute(sql: "DELETE FROM flow") }
        try await fixture.measureAges(from: 60 * Self.day)
        var found: [FlowRetention.Unnamed: [FlowRetention.Key]] = [:]
        found[.contacts] = try await fixture.find(.contacts)
        found[.processes] = try await fixture.find(.processes)
        #expect(found.values.map(\.count) == [3, 3])
        #expect(try await fixture.find(.destinations).isEmpty, "the contacts name them")
        // One is seen now. The other says it was seen long ago, as one written late does, so its contact stays old.
        try await fixture.open([MadeFlow.seen(3, at: 60 * Self.day, to: 1), MadeFlow.seen(6, at: 7, to: 3, third)])
        for kind in [FlowRetention.Unnamed.contacts, .processes] {
            let keys = try #require(found[kind])
            try await fixture.retention { try $0.delete(kind, keys) }
        }
        #expect(try await fixture.rows("SELECT pid FROM process ORDER BY pid") == [["4242"], ["6000"]])
        #expect(try await fixture.rows("SELECT destination FROM contact ORDER BY 1") == [["2"], ["4"]])
        found[.destinations] = try await fixture.find(.destinations)
        #expect(found[.destinations] == [FlowRetention.Key(id: 3)])
        try await fixture.open([MadeFlow.seen(4, at: 60 * Self.day, to: 2)])
        try await fixture.retention { [keys = found[.destinations] ?? []] in try $0.delete(.destinations, keys) }
        #expect(try await fixture.number("SELECT count(*) FROM destination") == 4)
    }

    /// More than one search finds: the next goes on after the last found, and not from the start.
    @Test func `however many nothing names, all of them go`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let count = FlowRetention.unnamedAtOnce * 2 + 1
        try await fixture.plantDestinations(count)
        #expect(try await fixture.find(.destinations).count == FlowRetention.unnamedAtOnce)
        try await fixture.runDay(at: 900)
        #expect(try await fixture.rows("SELECT id FROM destination") == [["1"]])
    }

    // MARK: - From when ages are measured

    /// A clock that is wrong for a while must not delete a month in a day.
    @Test func `the time ages are measured from moves by two days a day at the most, and never back`() async throws {
        let fixture = try await FlowStoreFixture.make()
        func reference() async throws -> Double {
            try await Double(fixture.number("SELECT retention_reference FROM flow_progress")) - FlowRows.start
        }
        let days: [(day: Double, reference: Double)] = [
            (0, 0), (1, 1), (4, 3), (100, 5), (101, 7), (6, 7), (7, 7), (8, 8), (9.5, 9.5),
        ]
        for (day, wanted) in days {
            try await fixture.runDay(at: day * Self.day)
            #expect(try await reference() == wanted * Self.day, "day \(day)")
            let done = try await fixture.number("SELECT retained_on FROM flow_progress")
            #expect(done == FlowRows.minute + Int(day) * 86400)
        }
    }
}

private extension FlowStoreFixture {
    /// What a search finds at first.
    func find(_ kind: FlowRetention.Unnamed) async throws -> [FlowRetention.Key] {
        try await flows.pool.read { connection in
            try FlowRetention(connection, classifier: MadeServices.classifier).find(kind, after: FlowRetention.Key())
        }
    }

    /// Makes destinations that nothing names, from id 10 on.
    func plantDestinations(_ count: Int) async throws {
        try await flows.pool.write { connection in
            try connection.execute(sql: """
            WITH RECURSIVE number (id) AS (VALUES (10) UNION ALL SELECT id + 1 FROM number WHERE id < 9 + \(count))
            INSERT INTO destination (id, key, first_seen, last_seen)
            SELECT id, unhex(printf('01CB%06X', id)), \(FlowRows.start), \(FlowRows.start) FROM number
            """)
        }
    }

    /// Makes minutes or hours with so many rows each, one after another from the hour on.
    func plantRollUps(_ tier: RollUpTier, sizes: [Int]) async throws {
        try await plantDestinations(sizes.max() ?? 0)
        try await open([MadeFlow.seen(1, at: 0)])
        try await flows.pool.write { connection in
            for (index, size) in sizes.enumerated() {
                let start = FlowRows.minute + index * Int(tier.seconds)
                try connection.execute(sql: tier == .minute ? """
                INSERT INTO flow_minute (minute, source, actor, destination, connections, exact_starts, ended,
                  bytes_known, bytes_unknown)
                SELECT \(start), 0, 1, id, 1, 0, 0, 0, 1 FROM destination WHERE id > 9 LIMIT \(size)
                """ : """
                INSERT INTO flow_hour (hour, source, actor, class, service_key, connections, exact_starts, ended,
                  bytes_known, bytes_unknown)
                SELECT \(start), 0, 1, 2, 'example-' || id, 1, 0, 0, 0, 1 FROM destination WHERE id > 9 LIMIT \(size)
                """)
            }
        }
    }

    func sizesOfRollUps(_ tier: RollUpTier) async throws -> [Int] {
        let sql = tier == .minute
            ? "SELECT count(*) FROM flow_minute GROUP BY minute ORDER BY minute"
            : "SELECT count(*) FROM flow_hour GROUP BY hour ORDER BY hour"
        return try await flows.pool.read { try Int.fetchAll($0, sql: sql) }
    }
}
