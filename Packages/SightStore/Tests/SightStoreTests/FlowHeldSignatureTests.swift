// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

@Suite(.timeLimit(.minutes(10)))
struct FlowHeldSignatureTests {
    private typealias Record = [String: DatabaseValue]
    private typealias Tables = [String: [Record]]

    /// Include the other stores, progress, the roll-ups and the mark for rebuilding the files.
    private static func tables(_ database: SightDatabase) async throws -> Tables {
        try await database.pool.read { connection in
            let names = try String.fetchAll(connection, sql: "SELECT name FROM sqlite_schema WHERE type = 'table'")
            let mark = try Int.fetchOne(connection, sql: "PRAGMA user_version")
            var tables: Tables = ["PRAGMA user_version": [["mark": mark?.databaseValue ?? .null]]]
            for name in names {
                tables[name] = try Row.fetchAll(connection, sql: "SELECT * FROM \(name)").map { row in
                    Dictionary(uniqueKeysWithValues: zip(row.columnNames, row.databaseValues))
                }
            }
            return tables
        }
    }

    private static func expectSigning(_ process: FlowProcess, in tables: inout Tables) throws {
        var rows = try #require(tables["process"])
        let index = try #require(rows.firstIndex { $0["pid"] == Int64(process.key.pid).databaseValue })
        #expect(rows[index]["signing_id"] == .null)
        for (column, value) in process.signingColumns {
            rows[index][column] = value?.databaseValue ?? .null
        }
        tables["process"] = rows
    }

    /// The first run has stored the end. On another run the same process connects again, now signed.
    private static func waitingOpening() async throws -> (FlowStore, PipelineStage) {
        let (_, first) = try await FlowStoreLateSignatureTests.storedCopy()
        _ = try await first.stop()
        let store = FlowStore(database: first.flows.database)
        let stage = PipelineStage(over: store, in: first.flows, browsers: Made.unrelated, start: .seconds(240))
        try await stage.start()
        await stage.pipeline.commitNow()?.value
        _ = store.holdWriting()
        stage.clock.advance(by: .seconds(1))
        for pid: Int32 in [20, 21] {
            let copy = PipelineProgram.renamed(pid, signedAt: 0)
            stage.set(copy)
            let flow = PipelineFlow(Int(pid), copy, at: stage.now, host: PipelineFlow.browsersHost)
            stage.send(.appeared(flow.record()))
        }
        try await stage.pass(2, until: "Two signed first records wait, only one process has a row") {
            await stage.pipeline.core.queue.items.filter { $0.opening?.attribution.process?.signing.isKnown == true }
                .count == 2
        }
        return (store, stage)
    }

    @Test(arguments: [false, true])
    func `a held quit after exec or a new first record leaves every place to the next start`(exec: Bool) async throws {
        let store: FlowStore
        let stage: PipelineStage
        if exec {
            (store, stage) = try await FlowStoreLateSignatureTests.storedCopy()
            _ = store.holdWriting()
            stage.set(PipelineProgram(pid: 20, path: "/opt/second"))
            try await stage.pass(8, until: "The second program's signature waits") {
                await stage.pipeline.core.queue.items.contains(where: \.isSignature)
            }
        } else {
            (store, stage) = try await Self.waitingOpening()
        }
        let database = stage.flows.database
        var expected = try await Self.tables(database)
        if !exec {
            let processes = await stage.pipeline.core.queue.items.compactMap { $0.opening?.attribution.process }
            try Self.expectSigning(#require(processes.first { $0.key.pid == 20 }), in: &expected)
        }
        let run = try #require(await store.unfinishedRuns().first)
        let gap: Record = [
            "source": ConnectionProviderID.contentFilter.code.databaseValue,
            "stream": FlowStream.connections.code.databaseValue,
            "start": run.progress.readThrough.stored.databaseValue,
            "finish": Made.time(stage.now).stored.databaseValue,
            "reason": GapReason.fellBehind.code.databaseValue,
        ]
        expected["flow_gap", default: []].append(gap)
        #expect(try await stage.stop() == .notOwed)
        #expect(try await Self.tables(database) == expected)
        #expect(database.close())
        let reopened = try await SightDatabase.open(at: database.url)
        defer { reopened.close() }
        let next = FlowStore(database: reopened)
        try await next.scrubFarEnds(of: PipelineProgram.browsers)
        try await FlowStartGateTests.checkTables(next, places: exec ? 1 : 0)
    }

    @Test(arguments: [false, true], [false, true])
    func `one listed program among four costs no clearing at a held stop`(listed: Bool, waiting: Bool) async throws {
        let disk = MadeRoom(free: nil)
        let fixture = try await FlowStoreFixture.make(clock: HandClock(), room: disk.room)
        let path = listed ? PipelineProgram.browserBundle : "/Applications/Another.app"
        let list = listed ? MadeProgram.browsers : BrowserList(bundlePaths: [ObservedString(path)], signatures: [])
        if !waiting {
            try await fixture.store.scrubFarEnds(of: list)
        }
        var signatures: [FlowSignature] = []
        for number: UInt8 in 1 ... 4 {
            let pid = Int32(number) + 5000
            let unread: MadeProgram = number == 1 ? .copyUnread : .toolUnread
            let signed: MadeProgram = number == 1 ? .copy : .tool
            let who = try number == 4
                ? Made.attribution(of: .system, process: Made.bareProcess(pid))
                : unread.forSystem(pid, joinFlags: .provisional)
            let flow = try MadeFlow(number, who)
            try await fixture.write(flow.opened(fixture.looks))
            try signatures.append(FlowSignature(process: signed.process(pid), connection: flow.id))
        }
        if waiting {
            let app = try Made.app(path, process: Made.process(5020))
            try await fixture.write(MadeFlow(5, app).opened(fixture.looks))
        }
        _ = fixture.store.holdWriting()
        disk.free(10 << 20)
        if waiting {
            await #expect(throws: FlowSinkError.writeFailed) {
                try await fixture.store.scrubFarEnds(of: list)
            }
        }
        var expected = try await Self.tables(fixture.flows.database)
        for word in signatures {
            try Self.expectSigning(word.process, in: &expected)
        }
        let asked = disk.asked
        try await fixture.store.writeSignaturesAtStop(signatures)
        #expect(disk.asked == asked)
        #expect(try await Self.tables(fixture.flows.database) == expected)
        #expect(await fixture.store.compaction == .notOwed)
    }

    @Test func `a quit cut off at two seconds inside the transaction leaves nothing of it on disk`() async throws {
        let (_, stage) = try await Self.waitingOpening()
        let database = stage.flows.database
        let before = try await Self.tables(database)
        let gate = HeldWork()
        try await database.pool.write { connection in
            connection.add(function: DatabaseFunction("pause", argumentCount: 0) { _ in
                gate.hold()
                return nil
            })
            try connection.execute(sql: """
            CREATE TEMP TRIGGER pause AFTER UPDATE OF signing_id ON process BEGIN SELECT pause(); END
            """)
        }
        let stop = Task {
            await stage.pipeline.stop(rebuilding: false)
            gate.arrive()
        }
        await gate.arrival()
        let copy: URL
        let folder: TemporaryFolder
        do {
            defer { gate.letGo() }
            stage.clock.advance(by: .seconds(2))
            folder = try TemporaryFolder()
            let file = database.url
            copy = try CrashTests.copy(file, walLength: CrashTests.walSize(file), to: folder, name: "quit.sqlite")
        }
        await stop.value
        let reopened = try await SightDatabase.open(at: copy)
        defer { reopened.close() }
        #expect(try await Self.tables(reopened) == before)
        let next = FlowStore(database: reopened)
        try await next.scrubFarEnds(of: PipelineProgram.browsers)
        try await FlowStartGateTests.checkTables(next, places: 1)
    }
}
