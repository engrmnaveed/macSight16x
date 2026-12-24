// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightCore
@testable import SightFlows
@testable import SightStore
import Testing

/// A clearing by the list has three parts, each in a transaction of its own: the apps and programs it holds, browsers'
/// programs under other actors, and agents' sessions. Nothing is read until all are done (store.md §15.8).
@Suite(.timeLimit(.minutes(10)))
struct FlowClearingStagesTests {
    /// What each part clears here, in their order: one connection each, to a place of its own.
    enum Part: UInt8, CaseIterable {
        case app = 1, program, session

        var attribution: FlowAttribution {
            get throws {
                switch self {
                case .app: try Made.app("/Applications/Browser.app", process: Made.process(4242))
                case .program: try MadeProgram.copy.forSystem(5001)
                case .session: try MadeRoot.added.tool(5002)
                }
            }
        }

        /// Has the change fail that clears a connection of this part, and no other's.
        var failure: String {
            let who = switch self {
            case .app: "NEW.actor = (SELECT id FROM actor WHERE name = 'Browser')"
            case .program: "NEW.session IS NULL AND NEW.actor <> (SELECT id FROM actor WHERE name = 'Browser')"
            case .session: "NEW.session IS NOT NULL"
            }
            return """
            CREATE TRIGGER made_up BEFORE UPDATE ON flow WHEN NEW.destination = 1 AND \(who)
            BEGIN SELECT RAISE(ABORT, 'made up'); END
            """
        }
    }

    private static let list = MadeProgram.browsers

    /// A store with a connection for each part and one of an app that is no browser's, all rolled up.
    private static func stored(room: DiskRoom? = nil) async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make(room: room)
        try await fixture.open(Part.allCases.map {
            try MadeFlow.seen($0.rawValue, at: 5, to: $0.rawValue, $0.attribution)
        } + [MadeFlow.seen(4, at: 5, to: 4, Made.app(named: "Other", 6000))])
        try await fixture.rollOnly()
        return fixture
    }

    /// The parts whose connection still says where it went.
    private static func left(_ fixture: FlowStoreFixture) async throws -> [Part] {
        try await fixture.rows("""
        SELECT substr(hex(connection), 31) FROM flow WHERE destination IS NOT 1 ORDER BY 1
        """).compactMap { UInt8($0[0], radix: 16).flatMap(Part.init) }
    }

    private static func execute(_ sql: String, in fixture: FlowStoreFixture) async throws {
        try await fixture.flows.pool.write { try $0.execute(sql: sql) }
    }

    // MARK: - By the list

    @Test(arguments: Part.allCases)
    func `where one part fails nothing is read until all three are done`(part: Part) async throws {
        let fixture = try await Self.stored()
        #expect(await FarEndRead.places(in: fixture.store).count == FarEndRead.allCases.count)
        try await Self.execute(part.failure, in: fixture)
        await #expect(throws: FlowSinkError.self) { try await fixture.store.scrubFarEnds(of: Self.list) }
        #expect(try await Self.left(fixture) == Part.allCases.filter { $0.rawValue >= part.rawValue })
        #expect(fixture.store.clearing == .failed(.databaseFailed))
        #expect(await FarEndRead.places(in: fixture.store).isEmpty)

        try await Self.execute("DROP TRIGGER made_up", in: fixture)
        try await fixture.store.scrubFarEnds(of: Self.list)
        #expect(try await Self.left(fixture).isEmpty)
        #expect(fixture.store.clearing == nil)
        #expect(try await FarEndRead.changes.places(in: fixture.store) == 1)
        #expect(try await fixture.rows("SELECT hex(key) FROM destination WHERE id > 1") == [["01CB007104"]])
    }

    /// A read sees the database as it was before a transaction that is under way.
    @Test func `none is read while the sessions are being cleared`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.open([MadeFlow.seen(3, at: 5, to: 3, Part.session.attribution)])
        let part = HeldWork()
        try await fixture.beforeEachChange(part.hold)
        async let result = fixture.store.scrubFarEnds(of: Self.list)
        await part.arrival()
        let places = await FarEndRead.places(in: fixture.store)
        part.letGo()
        #expect(places.isEmpty)
        #expect(try await result.connections == 1)
    }

    /// The search for sessions comes last, and what was cleared before it is not to stay in the log.
    @Test func `a search for sessions that fails is said, and leaves nothing in the log`() async throws {
        let fixture = try await Self.stored()
        let address = try await fixture.flows.pool.read { connection in
            try #require(try Data.fetchOne(connection, sql: "SELECT remote_address FROM flow WHERE id = 1"))
        }
        try await Self.execute("DROP INDEX flow_session_first_seen", in: fixture)
        await #expect(throws: FlowSinkError.self) { try await fixture.store.scrubFarEnds(of: Self.list) }
        #expect(try await Self.left(fixture) == [.session])
        #expect(fixture.store.clearing == .failed(.databaseFailed))
        let log = URL(filePath: fixture.flows.database.url.path(percentEncoded: false) + "-wal")
        #expect(try Data(contentsOf: log).range(of: address) == nil)
    }

    /// Cuts the log at many points of the three parts, and opens each copy as the next start does.
    @Test func `a clearing cut off leaves whole parts, and the next start ends it`() async throws {
        let fixture = try await Self.stored()
        let url = fixture.flows.database.url
        _ = try await fixture.flows.pool.writeWithoutTransaction { connection in
            try connection.execute(sql: "PRAGMA wal_autocheckpoint = 0")
            return try connection.checkpoint(.truncate)
        }
        let clears: [@Sendable (inout FlowScrub) throws -> Int] = [
            { try $0.run(Self.list) }, { try $0.runPrograms(Self.list) }, { try $0.runSessions(Self.list) },
        ]
        for clear in clears {
            let cleared = try await fixture.flows.pool.write { connection in
                var scrub = try FlowScrub(connection, classifier: MadeServices.classifier, room: DiskRoom { nil })
                return try clear(&scrub)
            }
            #expect(cleared == 1)
        }
        let whole = try await fixture.contents()
        let end = try CrashTests.walSize(url)

        let copies = try TemporaryFolder()
        var met: Set<Int> = []
        for part in 0 ... 40 {
            let copy = try CrashTests.copy(url, walLength: end * part / 40, to: copies, name: "cut-\(part).sqlite")
            let database = try await SightDatabase.open(at: copy)
            let again = FlowStoreFixture(
                flows: fixture.flows, store: FlowStore(database: database), looks: fixture.looks, exact: fixture.exact
            )
            let done = "SELECT 1 FROM flow WHERE destination = 1"
            let cleared = try await FlowStoreFixture.rows(done, in: database).count
            met.insert(cleared)
            #expect(await FarEndRead.places(in: again.store).isEmpty)
            #expect(try await again.store.scrubFarEnds(of: Self.list).connections == 3 - cleared)
            #expect(again.store.clearing == nil)
            // The compaction that was owed is done in the copy.
            for table in FlowRows.tables where table != "flow_progress" {
                let rows = try await FlowStoreFixture.rows("SELECT * FROM \(table)", in: database)
                #expect(rows == whole[table], "\(table), cut \(part)")
            }
            database.close()
        }
        #expect(met == [0, 1, 2, 3], "each part was cut into")
    }

    // MARK: - By the day

    /// The list is known, and what the store has of a program and of a session is learned only later.
    private static func learned(room: DiskRoom? = nil) async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make(room: room)
        try await fixture.store.scrubFarEnds(of: MadeRoot.browsers)
        let copy = PipelineProgram.renamed(5001)
        func process(isRead: Bool) throws -> FlowProcess {
            let signing: FlowFact<SigningIdentity> = .known(Made.signing(copy.identifier))
            return try FlowProcess(
                key: copy.key, path: .known(ObservedString(copy.path)), name: .unknown(.notReported),
                signing: isRead ? signing : .unknown(.notReported), parent: .unknown(.notReported),
                account: .known(.person)
            )
        }
        try await fixture.open([
            MadeFlow.seen(2, at: 5, to: 2, Made.attribution(of: .system, process: process(isRead: false))),
            MadeFlow.seen(3, at: 5, to: 3, MadeRoot.honest.tool(5002)),
        ])
        try await fixture.write(
            MadeFlow.seen(9, at: 9, to: 9, Made.attribution(of: .system, process: process(isRead: true)))
                .opened(fixture.looks, farEndNotKept: true)
        )
        try await execute("UPDATE session SET root_signing_id = 'com.example.web-helper'", in: fixture)
        return fixture
    }

    /// Each kind that is found takes a transaction of those the call has.
    @Test func `the daily search finds programs and sessions, and clears both before the rest`() async throws {
        let fixture = try await Self.learned()
        #expect(try await Self.left(fixture) == [.program, .session])
        var transactions = 10
        #expect(try await fixture.store.clearPrograms(within: &transactions)?.connections == 2)
        #expect(transactions == 8)
        #expect(try await Self.left(fixture).isEmpty)
        #expect(try await fixture.store.clearPrograms(within: &transactions) == nil)
        #expect(transactions == 8 && fixture.store.clearing == nil)
    }

    @Test func `the first call of the day clears them, and compacts the files later`() async throws {
        let fixture = try await Self.learned()
        try await fixture.store.runJobs(at: Made.time(60))
        #expect(try await Self.left(fixture).isEmpty)
        #expect(await fixture.store.compaction == .owed)
        try await fixture.runDay(at: 120)
        #expect(fixture.store.clearing == nil)
    }

    /// The programs were cleared, and the sessions could not be. Nothing else waits for it.
    @Test func `where the sessions of a day fail nothing is read until a later call clears them`() async throws {
        let fixture = try await Self.learned()
        try await Self.execute(Part.session.failure, in: fixture)
        await #expect(throws: FlowSinkError.self) { try await fixture.store.runJobs(at: Made.time(60)) }
        #expect(try await Self.left(fixture) == [.session])
        #expect(fixture.store.clearing == .failed(.databaseFailed))
        #expect(await FarEndRead.places(in: fixture.store).isEmpty)
        for minute in 2 ... 10 {
            try await fixture.store.runJobs(at: Made.time(Double(minute) * 60))
        }
        #expect(await fixture.store.jobs.lastRetained == FlowRetentionDay.day(of: Made.time(60).stored))

        try await Self.execute("DROP TRIGGER made_up", in: fixture)
        try await fixture.store.runJobs(at: Made.time(11 * 60))
        #expect(try await Self.left(fixture).isEmpty)
        #expect(fixture.store.clearing == nil)
    }

    // MARK: - Room

    @Test func `sessions there is no room to clear are left whole, and it says how much it needs`() async throws {
        let disk = MadeRoom(free: nil)
        let fixture = try await Self.learned(room: disk.room)
        try await fixture.store.clearPrograms()
        try await Self.execute(
            "UPDATE session SET root_signing_id = 'com.example.agent'", in: fixture
        )
        try await fixture.open([MadeFlow.seen(5, at: 20, to: 3, MadeRoot.honest.tool(5002))])
        try await Self.execute(
            "UPDATE session SET root_signing_id = 'com.example.web-helper'", in: fixture
        )
        let before = try await fixture.contents()
        disk.free(0)
        await #expect(throws: FlowSinkError.writeFailed) { try await fixture.store.clearPrograms() }
        guard case let .failed(.noRoom(needed?)) = fixture.store.clearing else {
            Issue.record("it says \(String(describing: fixture.store.clearing))")
            return
        }
        #expect(try await fixture.contents() == before)
        disk.free(needed)
        #expect(try await fixture.store.clearPrograms()?.connections == 1)
        #expect(fixture.store.clearing == nil)
    }
}
