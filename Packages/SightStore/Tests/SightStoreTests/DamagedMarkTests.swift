// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightExplain
import SightFlows
@testable import SightStore
import Testing

/// One outside helper, stored before its browser joined the list. The list can find it by the app it
/// connected for, or, where it connected under its own name, by its signature.
enum DamagedMark: Sendable {
    case process(String), app(String), program(String), two

    static let all: [Self] = [
        .process("path_truncated"), .process("signing_id_truncated"), .process("team_id_truncated"),
        .process("platform"), .process("ad_hoc"), .process("validity"), .process("signing_none"),
        .app("key_kind"), .app("key_truncated"), .program("key_kind"), .program("key_truncated"), .two,
    ]

    static let values = ["damaged-mark".databaseValue, Data("broken-mark".utf8).databaseValue]

    var stopsClearing: Bool {
        if case .process("signing_none") = self {
            return false
        }
        return true
    }

    var path: String {
        if case .program = self {
            return MadeProgram.helper.path
        }
        return PipelineProgram.browserBundle
    }

    func stored() async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        let helper = try MadeProgram.helper.process(5001)
        let who = switch self {
        case .program: try Made.attribution(of: .program(path: ObservedString(path)), process: helper)
        case .app: try Made.app(path, process: MadeProgram.toolUnread.process(5001))
        case .process, .two: try Made.app(path, process: helper)
        }
        try await fixture.write(MadeFlow(1, who).opened(fixture.looks))
        try await fixture.look(at: 300)
        try await fixture.rollOnly()
        try await FlowStartGateTests.checkTables(fixture.store, places: 1)
        return fixture
    }

    private struct Field {
        let column: String
        let value: DatabaseValue

        var table: String {
            column.hasPrefix("key_") ? "actor" : "process"
        }
    }

    /// Change INTEGER to ANY in the text of just these columns on a closed copy, keeping its length.
    /// SQLite writes the rows and their indexes. Put the types back before restoring the copy.
    func plant(_ value: DatabaseValue, in database: SightDatabase) async throws {
        let marks: [Field] = switch self {
        case let .process(column), let .app(column), let .program(column): [Field(column: column, value: value)]
        case .two: [
                Field(column: "path_truncated", value: value),
                Field(column: "key_kind", value: value == Self.values[0] ? Self.values[1] : Self.values[0]),
            ]
        }
        let schema = try await database.pool.read(MigrationTests.schema)
        let folder = try TemporaryFolder()
        defer { withExtendedLifetime(folder) {} }
        let file = folder.file("copy.sqlite")
        func change(_ old: String, to new: String) throws {
            var bytes = try Data(contentsOf: file)
            for mark in marks {
                let range = try #require(bytes.range(of: Data(" \(mark.column) \(old)".utf8)))
                bytes.replaceSubrange(range, with: " \(mark.column) \(new)".utf8)
            }
            try bytes.write(to: file)
        }
        let path = file.path(percentEncoded: false)
        let copy = try DatabaseQueue(path: path)
        try database.pool.backup(to: copy)
        try copy.close()
        try change("INTEGER", to: "ANY    ")
        let writer = try DatabaseQueue(path: path)
        try await writer.write { connection in
            try connection.execute(sql: "PRAGMA ignore_check_constraints = ON")
            for mark in marks {
                try connection.execute(sql: "UPDATE \(mark.table) SET \(mark.column) = ?", arguments: [mark.value])
                try #require(connection.changesCount == 1)
            }
        }
        try writer.close()
        try change("ANY    ", to: "INTEGER")
        let damaged = try DatabaseQueue(path: path)
        defer { try? damaged.close() }
        try damaged.backup(to: database.pool)
        try await database.pool.read { connection in
            try #require(try MigrationTests.schema(connection) == schema)
            for mark in marks {
                let read = try DatabaseValue.fetchOne(connection, sql: "SELECT \(mark.column) FROM \(mark.table)")
                let matches: Bool = try #require(read) == mark.value
                try #require(matches)
            }
        }
    }
}

struct DamagedMarkTests {
    /// The helper connected yesterday and has no end yet. Its place is visible before the change.
    /// Ask for each day anew and again from a page that was told the place before the change.
    @Test(.serialized, arguments: DamagedMark.all, DamagedMark.values)
    func `a damaged mark gives no page the helper's place`(_ mark: DamagedMark, value: DatabaseValue) async throws {
        try await check(mark, value, stops: mark.stopsClearing)
    }

    @Test(arguments: [DamagedMark.app("key_kind"), .program("key_kind")])
    func `a fractional key kind gives no page the helper's place`(_ mark: DamagedMark) async throws {
        try await check(mark, 0.5.databaseValue, stops: false)
    }

    private func check(_ mark: DamagedMark, _ value: DatabaseValue, stops: Bool) async throws {
        let fixture = try await mark.stored()
        let store = fixture.store
        let names = DayNames(agents: [], browsers: MadeProgram.browsers)
        let before = DayNames(agents: [], browsers: Made.unrelated)
        let days = StoredDays(store: store, sources: [.sampling], names: before) { _ in Made.time(0) }
        var open = ToldPage(days)
        try await open.read(at: Made.time(300))
        try #require(open.connections.contains { $0.remote.isKnown })
        try await mark.plant(value, in: store.database)
        if stops {
            await #expect(throws: FlowRowRefusal.malformed) {
                try await store.database.pool.read { connection in
                    if case .process = mark {
                        _ = try FlowBrowserPrograms.processes(of: MadeProgram.browsers, in: connection)
                    } else {
                        _ = try FlowBrowserActors.listed(by: MadeProgram.browsers, in: connection)
                    }
                }
            }
            await #expect(throws: FlowSinkError.writeFailed) { try await store.scrubFarEnds(of: MadeProgram.browsers) }
            for read in FarEndRead.allCases {
                await #expect(throws: FlowReadError.clearing(.failed(.databaseFailed))) {
                    try await read.places(in: store)
                }
            }
        } else {
            try await store.scrubFarEnds(of: MadeProgram.browsers)
            #expect(store.givesFarEnds)
            if case .app = mark {
                try await FlowStartGateTests.checkTables(store, places: 1)
            }
            #expect(await FarEndRead.places(in: store).isEmpty)
        }
        await days.change(to: names)
        try await open.read(at: Made.time(300))
        #expect(open.books == 2 && open.connections.isEmpty)
        for start in [0.0, FlowStoreFixture.day] {
            var page = ToldPage(StoredDays(store: store, sources: [.sampling], names: names) { _ in Made.time(start) })
            try await page.read(at: Made.time(start + 300))
            #expect(page.connections.isEmpty)
            #expect(page.telling?.closed == (stops ? .clearingFailed : nil))
            #expect(page.telling?.unreadable == (stops ? 0 : 1))
        }
        let file = store.database.url
        try #require(store.database.close())
        await #expect(throws: StoreError.failedIntegrityCheck) { try await SightDatabase.open(at: file) }
    }
}
