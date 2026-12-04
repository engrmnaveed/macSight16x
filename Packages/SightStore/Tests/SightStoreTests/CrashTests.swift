// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import SightVitals
import Testing

/// What survives a write cut off part-way: everything committed, nothing half-written.
struct CrashTests {
    /// A small seeded generator, so a failing run can be repeated with its seed.
    struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var value = state
            value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
            value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
            return value ^ (value >> 31)
        }
    }

    static let rounds = 4
    static let secondsPerPull = 600

    /// The writer is built into the products folder, which holds the test bundle: look up from its resources.
    static func writer() throws -> URL {
        var folder = Bundle.module.bundleURL
        for _ in 0 ..< 6 {
            folder = folder.deletingLastPathComponent()
            let candidate = folder.appending(path: "SightStoreCrashWriter")
            if FileManager.default.isExecutableFile(atPath: candidate.path(percentEncoded: false)) {
                return candidate
            }
        }
        Issue.record("SightStoreCrashWriter was not built next to the tests")
        throw CancellationError()
    }

    /// Runs the writer, kills it with SIGKILL after a delay, and returns the last time it said was committed.
    static func runAndKill(_ writer: URL, database: URL, after delay: Duration) async throws -> Int64? {
        let process = Process()
        process.executableURL = writer
        process.arguments = [database.path(percentEncoded: false), "20", String(secondsPerPull)]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        try output.fileHandleForWriting.close()
        try await Task.sleep(for: delay)
        kill(process.processIdentifier, SIGKILL)
        process.waitUntilExit()
        let text = String(bytes: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let lines = text.split(separator: "\n").filter { $0.hasPrefix("committed ") }
        return lines.last.flatMap { Int64($0.dropFirst("committed ".count)) }
    }

    @Test func `a writer killed at random moments keeps everything it committed and nothing half-written`(
    ) async throws {
        let seed = ProcessInfo.processInfo.environment["SIGHT_CRASH_SEED"].flatMap(UInt64.init) ?? UInt64
            .random(in: 1 ... .max)
        var random = SeededGenerator(state: seed)
        let writer = try Self.writer()
        let folder = try TemporaryFolder()
        let database = folder.file("Sight.sqlite")
        var killedDuringJobs = 0
        for round in 0 ..< Self.rounds {
            let delay = Duration.milliseconds(Int.random(in: 300 ... 1500, using: &random))
            let committed = try await Self.runAndKill(writer, database: database, after: delay)
            let store = try MetricsStore.open(at: database)
            let recorded = try await store.recordedThrough().map { Int64($0.timeIntervalSince1970) }
            let state = try await store.database.pool.read { connection in try CrashState(connection) }
            await store.close()
            let context = "seed \(seed) (set SIGHT_CRASH_SEED to repeat), round \(round)"
            #expect(state.integrity == ["ok"], "\(context)")
            #expect(state.foreignKeyProblems == 0, "\(context)")
            #expect(state.minutesInBothTables == 0, "\(context)")
            if let committed {
                let kept = try #require(recorded, "\(context)")
                #expect(kept >= committed, "a committed pull was lost; \(context)")
                #expect(kept <= committed + Int64(Self.secondsPerPull), "more than the pull in progress; \(context)")
            }
            if state.quarterRows > 0 {
                killedDuringJobs += 1
            }
        }
        #expect(killedDuringJobs > 0, "the writer got far enough to seal and downsample; seed \(seed)")
    }

    /// Copies a database and its WAL as they are now, with the WAL cut to `length` bytes.
    static func copy(_ url: URL, walLength length: Int, to folder: TemporaryFolder, name: String) throws -> URL {
        let path = url.path(percentEncoded: false)
        let target = folder.file(name)
        try FileManager.default.copyItem(atPath: path, toPath: target.path(percentEncoded: false))
        let wal = try Data(contentsOf: URL(filePath: path + "-wal"))
        try wal.prefix(length).write(to: URL(filePath: target.path(percentEncoded: false) + "-wal"))
        return target
    }

    static func walSize(_ url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false) + "-wal")
        return try #require(attributes[.size] as? Int)
    }

    /// Cuts the WAL inside one pull's transaction at several points. Each copy opens as it was before that pull.
    @Test func `a pull cut off part-way leaves nothing of itself`() async throws {
        let fixture = try StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(40), interval: 10)
        try await fixture.simulate(provider, for: 3600, pullEvery: 60)
        _ = try await fixture.store.database.pool.writeWithoutTransaction { connection in
            try connection.execute(sql: "PRAGMA wal_autocheckpoint = 0")
            return try connection.checkpoint(.truncate)
        }
        let before = try await fixture.store.recordedThrough()
        let start = try Self.walSize(fixture.databaseURL)
        fixture.clock.advance(by: 60)
        try await fixture.store.pull(from: provider)
        let end = try Self.walSize(fixture.databaseURL)
        let after = try await fixture.store.recordedThrough()
        #expect(end - start > 4 * 4096, "the pull wrote several pages")

        let copies = try TemporaryFolder()
        let frame = 24 + 4096
        let cuts = [start + 24, start + frame, start + frame + 100, (start + end) / 2, end - frame, end - 1]
        for (index, cut) in cuts.enumerated() {
            let copy = try Self.copy(fixture.databaseURL, walLength: cut, to: copies, name: "cut-\(index).sqlite")
            let store = try MetricsStore.open(at: copy)
            #expect(try await store.recordedThrough() == before, "cut at byte \(cut - start) of \(end - start)")
            let state = try await store.database.pool.read { connection in try CrashState(connection) }
            #expect(state.integrity == ["ok"])
            await store.close()
        }
        let whole = try Self.copy(fixture.databaseURL, walLength: end, to: copies, name: "whole.sqlite")
        let store = try MetricsStore.open(at: whole)
        #expect(try await store.recordedThrough() == after)
        await store.close()
    }

    /// Cuts the WAL inside a seal, which moves six hours of minutes from one table to the other. A copy opens either
    /// before the seal or after it, with every minute in exactly one table.
    @Test func `a seal cut off part-way loses no minute and doubles none`() async throws {
        let fixture = try StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(40), interval: 10)
        try await fixture.simulate(provider, for: 6 * 3600 - 300, pullEvery: 600)
        _ = try await fixture.store.database.pool.writeWithoutTransaction { connection in
            try connection.execute(sql: "PRAGMA wal_autocheckpoint = 0")
            return try connection.checkpoint(.truncate)
        }
        let start = try Self.walSize(fixture.databaseURL)
        fixture.clock.advance(by: 600)
        try await fixture.store.pull(from: provider)
        let end = try Self.walSize(fixture.databaseURL)
        let total = try await fixture.count("metric_1m") + fixture.count("metric_1m_recent")
        #expect(try await fixture.count("metric_1m") > 0, "the pull sealed")

        let copies = try TemporaryFolder()
        for (index, fraction) in [0.2, 0.4, 0.6, 0.8, 0.95].enumerated() {
            let cut = start + Int(Double(end - start) * fraction)
            let copy = try Self.copy(fixture.databaseURL, walLength: cut, to: copies, name: "seal-\(index).sqlite")
            let store = try MetricsStore.open(at: copy)
            let state = try await store.database.pool.read { connection in try CrashState(connection) }
            #expect(state.integrity == ["ok"])
            #expect(state.minutesInBothTables == 0, "cut at \(fraction)")
            #expect(state.sealedRows == 0 || state.sealedRows + state.recentRows == total, "cut at \(fraction)")
            await store.close()
        }
    }
}

/// What a database looks like after a crash.
struct CrashState {
    let integrity: [String]
    let foreignKeyProblems: Int
    let minutesInBothTables: Int
    let sealedRows: Int
    let recentRows: Int
    let quarterRows: Int

    init(_ connection: Database) throws {
        integrity = try String.fetchAll(connection, sql: "PRAGMA integrity_check")
        foreignKeyProblems = try Row.fetchAll(connection, sql: "PRAGMA foreign_key_check").count
        minutesInBothTables = try Int.fetchOne(connection, sql: """
        SELECT count(*) FROM metric_1m_recent AS recent
        JOIN metric_1m AS sealed ON sealed.series = recent.series AND sealed.start = recent.start
        """) ?? 0
        sealedRows = try Int.fetchOne(connection, sql: "SELECT count(*) FROM metric_1m") ?? 0
        recentRows = try Int.fetchOne(connection, sql: "SELECT count(*) FROM metric_1m_recent") ?? 0
        quarterRows = try Int.fetchOne(connection, sql: "SELECT count(*) FROM metric_15m") ?? 0
    }
}
