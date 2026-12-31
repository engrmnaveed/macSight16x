// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// A flow store over a fresh database, with a run of each provider opened: one that looks, and one with exact times.
struct FlowStoreFixture: Sendable {
    let flows: FlowsDatabase
    let store: FlowStore
    let looks: FlowRunID
    let exact: FlowRunID

    static let looksRun = try! FlowRun(
        capabilities: .sampling,
        started: Made.time(0),
        streamOffset: 1_796_000_000.25,
        offsetSettled: true
    )

    static let exactRun = try! FlowRun(
        capabilities: .contentFilter(watchOnly: true),
        started: Made.time(0),
        streamOffset: -3.5,
        offsetSettled: false
    )

    /// Makes one with an unrelated browser. A test of the compactions gives the clock an owed one waits by, and
    /// how the files are rebuilt. One of those or of the clearing says how much room there is.
    static func make(
        clock: any Clock<Duration> = ContinuousClock(),
        rebuild: @escaping SightDatabase.Rebuild = SightDatabase.rebuild,
        room: DiskRoom? = nil,
        writeLog: FlowWriteLog = FlowWriteLog()
    ) async throws -> FlowStoreFixture {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(
            database: flows.database, classifier: MadeServices.classifier, clock: clock,
            rebuild: rebuild, room: room, writeLog: writeLog
        )
        try await store.scrubFarEnds(of: Made.unrelated)
        return try await FlowStoreFixture(
            flows: flows,
            store: store,
            looks: store.openRun(looksRun),
            exact: store.openRun(exactRun)
        )
    }

    /// Writes some changes as one batch.
    func write(_ changes: FlowChange...) async throws {
        try await store.write(FlowBatch(changes: changes))
    }

    /// Both runs were read through a moment, and the one that looks looked then.
    func look(at second: Double) async throws {
        let time = Made.time(second)
        try await store.write(FlowBatch(runs: [
            FlowRunProgress(run: looks, of: Self.looksRun, readThrough: time, latestLook: time, ended: nil),
            FlowRunProgress(run: exact, of: Self.exactRun, readThrough: time, latestLook: nil, ended: nil),
        ]))
    }

    /// Writes whole minutes of coverage of the run that looks, from the hour on.
    func observe(minutes: Range<Int64>, state: CoverageState = .looking) async throws {
        let none = try CountReading(latest: .known(0), maximum: 0)
        try await store.write(FlowBatch(coverage: minutes.map {
            try CoverageReading(
                run: looks,
                minute: Made.minute + $0 * 60,
                interval: .seconds(5),
                state: state,
                unreadable: none,
                overLimit: none,
                processesOverLimit: .known(0)
            )
        }))
    }

    /// Enough coverage before the hour for first contacts to be worked out, from a run opened as long before it.
    func ageContactHistory() async throws {
        let day = 86400.0
        let run = try await store.openRun(FlowRun(
            capabilities: .sampling,
            started: Made.time(-day),
            streamOffset: 0,
            offsetSettled: true
        ))
        let none = try CountReading(latest: .known(0), maximum: 0)
        try await store.write(FlowBatch(coverage: (-1440 ..< 0).map {
            try CoverageReading(
                run: run,
                minute: Made.minute + $0 * 60,
                interval: .seconds(5),
                state: .looking,
                unreadable: none,
                overLimit: none,
                processesOverLimit: .known(0)
            )
        }))
    }

    /// Every stored connection, in the order they changed.
    func records() async throws -> [FlowRecord] {
        try await store.changes(after: 0, limit: 1000).records
    }

    /// The one stored record of a connection.
    func record(_ flow: MadeFlow) async throws -> FlowRecord {
        let found = try await records().filter { $0.facts.connection == flow.id }
        #expect(found.count == 1)
        return try #require(found.last)
    }

    /// The rule that refuses a batch: the writer's own, by its case's name, or the name of the CHECK. `nil` when the
    /// batch is written. The store tells its caller only that a batch was refused, so this asks the writer itself, told
    /// which actors are browsers.
    func refusal(of batch: FlowBatch, browsers: Set<ActorKey> = []) async throws -> String? {
        try await refusal(of: batch, by: Made.list(browsers))
    }

    func refusal(of batch: FlowBatch, by browsers: BrowserList) async throws -> String? {
        do {
            try await flows.pool.write { connection in
                var writer = try FlowWriter(connection, memory: FlowMemory(browsers: browsers))
                try writer.write(batch)
            }
            return nil
        } catch let refusal as FlowRefusal {
            return "\(refusal)"
        } catch let error as DatabaseError {
            return error.message ?? ""
        }
    }

    func refusal(of changes: FlowChange..., browsers: Set<ActorKey> = []) async throws -> String? {
        try await refusal(of: FlowBatch(changes: changes), browsers: browsers)
    }

    /// Changes stored rows past every CHECK, as a later version's table or damage on disk would.
    func damage(_ sql: String) async throws {
        try await flows.pool.writeWithoutTransaction { connection in
            try connection.execute(sql: "PRAGMA ignore_check_constraints = ON")
            defer { try! connection.execute(sql: "PRAGMA ignore_check_constraints = OFF") }
            try connection.execute(sql: sql)
        }
    }

    /// The values of some columns, a row an array, each as text: for what no read of the store returns.
    func rows(_ sql: String) async throws -> [[String]] {
        try await Self.rows(sql, in: flows.database)
    }

    static func rows(_ sql: String, in database: SightDatabase) async throws -> [[String]] {
        try await database.pool.read { connection in
            try Row.fetchAll(connection, sql: sql).map { row in row.databaseValues.map(text) }
        }
    }

    /// Everything the flow tables hold, by table: what a refused batch must leave as it was.
    func contents() async throws -> [String: [[String]]] {
        var contents: [String: [[String]]] = [:]
        for table in FlowRows.tables {
            contents[table] = try await rows("SELECT * FROM \(table)")
        }
        return contents
    }

    private static func text(_ value: DatabaseValue) -> String {
        switch value.storage {
        case .null: "NULL"
        case let .int64(number): "\(number)"
        case let .double(number): "\(number - (abs(number) > 1_000_000_000 ? FlowRows.start : 0))"
        case let .string(text): text
        case let .blob(data): data.map { String(format: "%02x", $0) }.joined()
        }
    }
}

extension FlowStore {
    /// Names browsers by the actors that stand for them, which is all most tests need of a list.
    @discardableResult
    func scrubFarEnds(of browsers: Set<ActorKey>) async throws(FlowSinkError) -> FlowScrubResult {
        try await scrubFarEnds(of: Made.list(browsers))
    }

    /// The daily search alone, and the clearing of what it finds.
    @discardableResult
    func clearPrograms() async throws(FlowSinkError) -> Cleared? {
        var transactions = Self.transactionsPerRun
        return try await clearPrograms(within: &transactions)
    }
}
