// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightCore
@testable import SightFlows
@testable import SightStore
import Testing

/// That nobody signed a program is known, and is kept apart from a signature that nobody read (`flows-3`, store.md
/// §15.2). In a browser's folder neither keeps where it connects, and elsewhere a program that stands under the
/// browser's name does by the first alone.
struct FlowStoreSignedByNobodyTests {
    typealias Word = FlowStoreSessionProgramTests.Word

    private static let nobody = FlowFact.known(SigningIdentity.ofNobody)
    private static let row = "SELECT signing_id, team_id, platform, ad_hoc, validity, signing_unknown, signing_none "
        + "FROM process ORDER BY pid"
    private static let rowOfNobody = ["NULL", "NULL", "NULL", "NULL", "NULL", "2", "1"]
    private static let rowOfUnread = ["NULL", "NULL", "NULL", "NULL", "NULL", "2", "0"]

    private static func flow(_ number: UInt8, _ pid: Int32, _ signing: FlowFact<SigningIdentity>) throws -> MadeFlow {
        let process = try PlaceProgram.unsigned.process(pid).with(signing: signing)
        return try MadeFlow.seen(number, at: Double(number), to: number, Made.attribution(
            of: .program(path: ObservedString(PlaceProgram.unsigned.path)), process: process
        ))
    }

    /// A program elsewhere, which stands under the browser's name.
    private static func started(
        _ number: UInt8, _ pid: Int32, _ signing: FlowFact<SigningIdentity>
    ) throws -> MadeFlow {
        let process = try PlaceProgram.tool.process(pid).with(signing: signing)
        return try MadeFlow.seen(number, at: Double(number), to: number, Made.attribution(
            of: .app(bundlePath: ObservedString(PlaceProgram.app)), process: process
        ))
    }

    // MARK: - The migration

    /// Every state a signature has in the tables before it, for a process and for the program of a session.
    private static let before: [(signing: Columns, root: Columns)] = [1, 2, 3].map { reason in
        (
            FlowCheckCases.signing(["signing_unknown": reason]),
            FlowCheckCases.rootSigning(["root_signing_unknown": reason])
        )
    } + [(FlowRows.columns([:]), FlowRows.columns([:]))]

    /// Nothing is said of what nobody wrote down, and a second opening changes nothing. A database from before
    /// `flows-2` has no program on a session's row.
    @Test(arguments: ["flows-1", "flows-2", "browsers-1"])
    func `rows from before say nothing of it and read as they did, however often the file is opened`(
        version: String
    ) async throws {
        let folder = try TemporaryFolder()
        let pool = try MigrationTests.pool(folder)
        try StoreMigrations.migrator().migrate(pool, upTo: version)
        let hasPrograms = version != "flows-1"
        try await pool.write { connection in
            try FlowRows.insertGraph(in: connection)
            for (number, state) in Self.before.enumerated() {
                let process = FlowRows.fresh("process", FlowRows.columns(["id": 20 + number, "pid": 6000 + number]))
                try FlowRows.write("process", process.merging(state.signing) { $1 }, in: connection)
                let session = (hasPrograms ? FlowRows.fresh("session") : FlowRows.session)
                    .merging(hasPrograms ? state.root : [:]) { $1 }
                    .merging(FlowRows.columns([
                        "id": 20 + number, "uuid": FlowRows.uuid(UInt8(0x80 + number)), "root_pid": 6000 + number,
                        "outer": nil,
                    ])) { $1 }
                try FlowRows.write("session", session, in: connection)
            }
        }
        let old = try await pool.read(MigrationTests.contents)
        try pool.close()

        var opened: [[String: [[DatabaseValue]]]] = []
        for _ in 1 ... 2 {
            let database = try await SightDatabase.open(at: folder.file("Sight.sqlite"))
            try await opened.append(database.pool.read(MigrationTests.contents))
            let rows = try await FlowStoreFixture.rows("""
            SELECT signing_unknown, signing_none FROM process WHERE pid >= 6000 ORDER BY pid
            """, in: database)
            #expect(rows == [["1", "0"], ["2", "0"], ["3", "0"], ["NULL", "0"]])
            #expect(try await FlowStoreFixture.rows("""
            SELECT DISTINCT root_signing_none FROM session
            """, in: database) == [["0"]])
            let read = try await database.pool.read { connection in
                try FlowRow.fetchAll(connection.makeStatement(sql: """
                SELECT * FROM process WHERE pid >= 6000 ORDER BY pid
                """), [:]).map { try $0.signingIdentity() != nil }
            }
            #expect(read == [false, false, false, true])
            database.close()
        }
        #expect(opened[0] == opened[1])
        for (table, rows) in old {
            let kept = zip(opened[0][table] ?? [], rows).map { Array($0.prefix($1.count)) }
            #expect(kept == rows, "\(table)")
        }
    }

    // MARK: - Written, read and learned

    @Test func `it is read back as it was written, and is no signature with an empty identifier`() async throws {
        let fixture = try await FlowStoreFixture.make()
        var empty = SigningIdentity.ofNobody
        empty.signingIdentifier = ObservedString("")
        let signings = [Self.nobody, .unknown(.notReported), .known(empty)]
        let flows = try signings.enumerated().map { try Self.flow(UInt8($0 + 1), 5001 + Int32($0), $1) }
        try await fixture.open(flows)
        #expect(try await fixture.records().map(\.attribution) == flows.map(\.attribution))
        #expect(try await fixture.rows(Self.row) == [
            Self.rowOfNobody, Self.rowOfUnread, ["", "NULL", "0", "0", "1", "NULL", "0"],
        ])
    }

    /// No reader gives one. Written as nobody's it could hide whose it is, so it counts as one that was not read.
    @Test func `a signature with a team and no identifier is stored as not known`() async throws {
        let fixture = try await FlowStoreFixture.make()
        var signing = SigningIdentity.ofNobody
        signing.teamIdentifier = ObservedString("BROWSERTEAM")
        let flow = try Self.flow(1, 5001, .known(signing))
        try await fixture.write(flow.opened(fixture.looks))
        #expect(try await fixture.record(flow).attribution.process?.signing == .unknown(.notReported))
        #expect(try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers).connections == 1)
    }

    /// Whatever a row learns, it learns once. A later word that names somebody is about another program.
    @Test func `an unread process learns that nobody signed its program, and unlearns nothing`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let signed = FlowFact.known(Made.signing("com.example.tool"))
        for (number, (signing, isKept)) in [
            (FlowFact<SigningIdentity>.unknown(.notReported), true), (Self.nobody, true),
            (.unknown(.notReported), true), (signed, false), (Self.nobody, true),
        ].enumerated() {
            let flow = try Self.flow(UInt8(number + 1), 5001, signing)
            try await fixture.write(flow.opened(fixture.looks))
            #expect(try await fixture.record(flow).facts.isFarEndNotKept == !isKept, "word \(number + 1)")
            #expect(try await fixture.rows(Self.row).first?.last == (number == 0 ? "0" : "1"))
        }
        #expect(try await fixture.rows(Self.row) == [Self.rowOfNobody])
        #expect(fixture.store.farEndsLeftOut == 1)
    }

    // MARK: - A clearing

    /// The file's first list, each start after it, and the daily search, with a process of each kind at one path. Only
    /// the one that nobody read is taken for the browser's. In the browser's folder both are (`FlowStorePlaceTests`).
    @Test func `it keeps its places under the browser's name, beside one at its path that nobody read`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let flows = try [Self.nobody, .unknown(.notReported)].enumerated().map {
            try Self.started(UInt8($0 + 1), 5001 + Int32($0), $1)
        }
        try await fixture.open(flows)
        try await fixture.rollOnly()
        #expect(try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers).connections == 1)
        #expect(try await fixture.record(flows[0]).facts.remote == flows[0].remote)
        #expect(try await fixture.record(flows[1]).facts.isFarEndNotKept)
        let once = try await fixture.contents()
        #expect(try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers).connections == 0)
        #expect(try await fixture.store.clearPrograms() == nil)
        #expect(try await fixture.contents() == once)
    }

    /// Such a row vouches for nobody. The identifier may be a browser's, so the clearing asks about that. Without one,
    /// any other part of a signature that is left says that somebody signed the program.
    @Test(arguments: [
        ("signing_none = 2", [1, 2]), ("signing_none = 1", [2]), ("signing_id = NULL, signing_none = 1", [2]),
        ("signing_id = NULL, team_id = NULL, signing_none = 1", [2]),
        ("signing_id = NULL, team_id = NULL, platform = NULL, ad_hoc = NULL, signing_none = 1", [2]),
        ("team_id = 'BROWSERTEAM'", [1, 2]), ("platform = 0", [1, 2]), ("ad_hoc = 0", [1, 2]),
        ("validity = 1", [1, 2]),
    ] as [(String, [Int])])
    func `a damaged word that nobody signed hides no browser`(damage: String, cleared: [Int]) async throws {
        let fixture = try await FlowStoreFixture.make()
        let own = try MadeFlow.seen(2, at: 2, to: 2, PlaceProgram.own.attribution(as: .app, 5002))
        try await fixture.open([Self.started(1, 5001, Self.nobody), own])
        try await fixture.damage("UPDATE process SET \(damage)")
        try await fixture.store.scrubFarEnds(of: PlaceProgram.browsers)
        #expect(try await fixture.rows("""
        SELECT process.pid - 5000 FROM flow JOIN process ON process.id = flow.process WHERE destination = 1 ORDER BY 1
        """) == cleared.map { ["\($0)"] })
    }

    // MARK: - The program of a session

    /// An agent that the person added: read as nobody's it is no browser's, and where its session connects is stored.
    /// Unread it may be one's, and so it may in a browser's folder whether it was read or not.
    @Test(arguments: [PlaceProgram.tool, .unsigned], [nobody, .unknown(.notReported)])
    func `a session's row keeps it, and the session is judged by it`(
        place: PlaceProgram, signing: FlowFact<SigningIdentity>
    ) async throws {
        let isKept = place == .tool && signing == Self.nobody
        let program = Word(.known(ObservedString(place.path)), signing).program(of: ToldLife.session)
        let list = PlaceProgram.browsers
        #expect(list.standing(of: program).keepsFarEnds == isKept)
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow(1, Made.agent(ToldLife.session, program: program, process: Made.process(4242)))
        try await fixture.write(flow.opened(fixture.looks, farEndNotKept: !isKept))
        #expect(try await fixture.record(flow).attribution.rootProgram == program)
        #expect(try await fixture.store.leftOpen().sessions.map(\.rootProgram) == [program])
        try await fixture.store.scrubFarEnds(of: list)
        #expect(try await fixture.record(flow).facts.isFarEndNotKept == !isKept)
        let later = try MadeFlow(2, Made.agent(ToldLife.session, program: program, process: Made.process(4243)))
        #expect(try await fixture.refusal(of: FlowBatch(changes: [later.opened(fixture.looks)]), by: list)
            == (isKept ? nil : "sessionFarEnd"))
    }

    @Test func `a session's row learns that nobody signed its program, and unlearns nothing`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let path = FlowStoreSessionProgramTests.path
        for (signing, has) in [
            (FlowFact<SigningIdentity>.unknown(.notReported), FlowFact<SigningIdentity>.unknown(.notReported)),
            (Self.nobody, Self.nobody), (.unknown(.notReported), Self.nobody),
            (FlowStoreSessionProgramTests.signing, Self.nobody),
        ] {
            try await fixture.store.write(FlowBatch(sessions: [
                MadeSession(program: Word(path, signing).program()).session(),
            ]))
            #expect(try await fixture.store.leftOpen().sessions.map(\.rootProgram) == [Word(path, has).program()])
        }
    }
}
