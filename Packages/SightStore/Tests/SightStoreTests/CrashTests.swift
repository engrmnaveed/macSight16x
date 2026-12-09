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

    /// `WriterClock.start` in the writer, 2026-12-04 00:00:00 UTC, and how far the writer must have committed before
    /// the last kill for the first day to be downsampled: an hour after the day ends, and a day for margin.
    static let writerStart: Int64 = 1_796_342_400
    static let pastFirstJobs = writerStart + 2 * 86400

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

    @Test(.timeLimit(.minutes(10)))
    func `a writer killed at random moments keeps everything it committed and nothing half-written`(
    ) async throws {
        let seed = ProcessInfo.processInfo.environment["SIGHT_CRASH_SEED"].flatMap(UInt64.init) ?? UInt64
            .random(in: 1 ... .max)
        var random = SeededGenerator(state: seed)
        let writer = try Self.writer()
        let folder = try TemporaryFolder()
        let database = folder.file("Sight.sqlite")
        var killedAfterJobs = 0
        for round in 0 ..< Self.rounds {
            let delay = Duration.milliseconds(Int.random(in: 0 ... 1000, using: &random))
            let progress = round == Self.rounds - 1 ? Self.pastFirstJobs : Int64.min
            let said = try await Self.runAndKill(writer, database: database, past: progress, after: delay)
            let store = try await MetricsStore.open(at: database)
            let recorded = try await store.recordedThrough().map { Int64($0.timeIntervalSince1970) }
            let state = try await store.database.pool.read { connection in try CrashState(connection) }
            await store.close()
            let context = "seed \(seed) (SIGHT_CRASH_SEED repeats the delays, not where the kill lands), round \(round)"
            #expect(state.integrity == ["ok"], "\(context)")
            #expect(state.foreignKeyProblems == 0, "\(context)")
            #expect(state.minutesInBothTables == 0, "\(context)")
            let kept = try #require(recorded, "\(context)")
            if let committed = said.committed {
                #expect(kept >= committed, "a committed pull was lost; \(context)")
            }
            let announced = try #require(said.announced, "\(context)")
            #expect(kept <= announced, "more than the writer announced; \(context)")
            if state.quarterRows > 0 {
                killedAfterJobs += 1
            }
        }
        #expect(killedAfterJobs > 0, "the last round ran past the first downsampling; seed \(seed)")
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
        let fixture = try await StoreFixture()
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
            let store = try await MetricsStore.open(at: copy)
            #expect(try await store.recordedThrough() == before, "cut at byte \(cut - start) of \(end - start)")
            let state = try await store.database.pool.read { connection in try CrashState(connection) }
            #expect(state.integrity == ["ok"])
            await store.close()
        }
        let whole = try Self.copy(fixture.databaseURL, walLength: end, to: copies, name: "whole.sqlite")
        let store = try await MetricsStore.open(at: whole)
        #expect(try await store.recordedThrough() == after)
        await store.close()
    }

    /// Cuts the WAL inside a seal, which moves six hours of minutes from one table to the other. A copy opens either
    /// before the seal or after it, with every minute in exactly one table.
    @Test func `a seal cut off part-way loses no minute and doubles none`() async throws {
        let fixture = try await StoreFixture()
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
            let store = try await MetricsStore.open(at: copy)
            let state = try await store.database.pool.read { connection in try CrashState(connection) }
            #expect(state.integrity == ["ok"])
            #expect(state.minutesInBothTables == 0, "cut at \(fraction)")
            #expect(state.sealedRows == 0 || state.sealedRows + state.recentRows == total, "cut at \(fraction)")
            await store.close()
        }
    }

    /// Runs the pull that does `job` with the WAL kept, then opens copies of the database with the WAL cut at points
    /// inside that pull's transactions, and gives each copy's state.
    static func cutCopies(
        _ fixture: StoreFixture,
        _ provider: any VitalsProvider,
        name: String
    ) async throws -> [CutCopy] {
        _ = try await fixture.store.database.pool.writeWithoutTransaction { connection in
            try connection.execute(sql: "PRAGMA wal_autocheckpoint = 0")
            return try connection.checkpoint(.truncate)
        }
        let start = try Self.walSize(fixture.databaseURL)
        fixture.clock.advance(by: 600)
        try await fixture.store.pull(from: provider)
        let end = try Self.walSize(fixture.databaseURL)
        let copies = try TemporaryFolder()
        var results: [CutCopy] = []
        for (index, fraction) in [0.1, 0.3, 0.5, 0.7, 0.9, 1.0].enumerated() {
            let cut = start + Int(Double(end - start) * fraction)
            let copy = try Self.copy(fixture.databaseURL, walLength: cut, to: copies, name: "\(name)-\(index).sqlite")
            let store = try await MetricsStore.open(at: copy)
            let state = try await store.database.pool.read { connection in
                try (CrashState(connection), Reached(connection))
            }
            results.append(CutCopy(fraction: fraction, state: state.0, reached: state.1))
            await store.close()
        }
        return results
    }

    /// A copy of a database with its WAL cut, as it opened.
    struct CutCopy {
        let fraction: Double
        let state: CrashState
        let reached: Reached
    }

    /// Where the jobs had reached, as the progress row says.
    struct Reached {
        let downsampledThrough: Int64?
        let retainedOn: Int64?
        let oldestMinute: Int64?

        init(_ connection: Database) throws {
            let row = try Row.fetchOne(connection, sql: "SELECT downsampled_through, retained_on FROM metric_progress")
            downsampledThrough = row?[0]
            retainedOn = row?[1]
            oldestMinute = try Int64.fetchOne(
                connection,
                sql: "SELECT min(start) FROM (SELECT start FROM metric_1m UNION ALL SELECT start FROM metric_1m_recent)"
            )
        }
    }

    /// A day's downsampling cut off part-way: a copy has all of that day's coarse rows and says so, or none and says
    /// it still has to do them.
    @Test func `a downsampling cut off part-way leaves the day whole or not done`() async throws {
        let fixture = try await StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(40), interval: 30)
        try await fixture.simulate(provider, for: 25 * 3600 - 300, pullEvery: 600)
        let day = Int64(StoreFixture.midnight.timeIntervalSince1970)
        var seenDone = false
        for copy in try await Self.cutCopies(fixture, provider, name: "downsample") {
            let (fraction, state, reached) = (copy.fraction, copy.state, copy.reached)
            #expect(state.integrity == ["ok"], "cut at \(fraction)")
            let done = reached.downsampledThrough == day + 86400
            #expect(state.quarterRows == (done ? 40 * 96 : 0), "cut at \(fraction)")
            seenDone = seenDone || done
        }
        #expect(seenDone, "the whole WAL holds the downsampling")
    }

    /// A day's retention cut off part-way: a copy has deleted the old minutes and says so, or kept them and says it
    /// still has to run.
    @Test func `a retention cut off part-way deletes everything due or nothing`() async throws {
        let fixture = try await StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(20), interval: 60)
        try await fixture.simulate(provider, for: 3 * 86400 - 300, pullEvery: 1800)
        let today = Int64(StoreFixture.at(3 * 86400).timeIntervalSince1970)
        let firstDay = Int64(StoreFixture.midnight.timeIntervalSince1970)
        var seenDone = false
        for copy in try await Self.cutCopies(fixture, provider, name: "retention") {
            let (fraction, state, reached) = (copy.fraction, copy.state, copy.reached)
            #expect(state.integrity == ["ok"], "cut at \(fraction)")
            #expect(state.minutesInBothTables == 0, "cut at \(fraction)")
            let done = reached.retainedOn == today
            if done {
                #expect((reached.oldestMinute ?? 0) >= firstDay + 86400, "cut at \(fraction)")
            } else {
                #expect(reached.oldestMinute == firstDay, "cut at \(fraction)")
            }
            seenDone = seenDone || done
        }
        #expect(seenDone, "the whole WAL holds the retention")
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

/// Running the writer.
extension CrashTests {
    /// What the writer said in one run: the newest time it announced a pull would run at, and the newest time it
    /// reported committed.
    struct Said {
        var announced: Int64?
        var committed: Int64?
    }

    /// Runs the writer until it reports a commit at or past `progress`, lets it run `delay` more, kills it with
    /// SIGKILL,
    /// and returns what it said. Nothing is assumed about how fast it runs or where the kill lands.
    static func runAndKill(
        _ writer: URL,
        database: URL,
        past progress: Int64,
        after delay: Duration
    ) async throws -> Said {
        let process = Process()
        process.executableURL = writer
        process.arguments = [database.path(percentEncoded: false), "20", String(secondsPerPull)]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        try output.fileHandleForWriting.close()
        let identifier = process.processIdentifier
        var said = Said()
        var killer: Task<Void, Never>?
        for try await line in output.fileHandleForReading.bytes.lines {
            let parts = line.split(separator: " ")
            guard parts.count == 2, let value = Int64(parts[1]) else { continue }
            if parts[0] == "intends" {
                said.announced = value
            } else if parts[0] == "committed" {
                said.committed = value
                if killer == nil, value >= progress {
                    killer = Task {
                        try? await Task.sleep(for: delay)
                        kill(identifier, SIGKILL)
                    }
                }
            }
        }
        process.waitUntilExit()
        await killer?.value
        #expect(killer != nil, "the writer stopped before it reached \(progress)")
        return said
    }
}
