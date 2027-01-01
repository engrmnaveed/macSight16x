// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightNet
import SightPresentation
import SightSampling
import SightStore
import SightVitals
import SQLite3
import Synchronization
import Testing

/// Each rig owns its folder and can open several copies there, concurrently or one after another.
/// All requests to the sampler, sessions and pipeline go through the app's real parts.
final class RecordingRig: Sendable {
    let folder: URL
    let file: URL
    let time = RecordingTime()
    let apps = RecordingApps()
    let reads = RecordingReads()
    private let report = Mutex<LiveReport?>(nil)
    let registry: [UInt8]
    let catalog: [UInt8]
    let home: ProjectRule

    init() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources/Registry")
        func bytes(_ name: String) throws -> [UInt8] {
            let handle = try FileHandle(forReadingFrom: root.appending(path: name))
            defer { try? handle.close() }
            return try Array(#require(try handle.readToEnd()))
        }
        registry = try bytes("agents.json")
        catalog = try bytes("browsers.json")
        home = try #require(ProjectRule(home: "/Users/example"))
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        file = folder.appending(path: "test.sqlite")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit {
        time.clock.giveUp()
        try? FileManager.default.removeItem(at: folder)
    }

    func make(
        provider: (any VitalsProvider)? = nil, history: VitalsHistoryHandle = VitalsHistoryHandle(),
        _ configure: (inout RealParts) -> Void = { _ in }
    ) -> LiveWiring<RealParts> {
        var parts = parts(provider: provider, history: history)
        configure(&parts)
        let pages = LivePages(dayHasNewData: { _ in }, status: { [weak self] report in
            self?.report.withLock { $0 = report }
        })
        return LiveWiring(parts: parts, pages: pages)
    }

    func parts(provider: (any VitalsProvider)?, history: VitalsHistoryHandle) -> RealParts {
        let vitals = VitalsSampler(sources: [], clock: ContinuousClock())
        return RealParts(
            location: { [file] in file }, build: "1", home: home, person: 501,
            makeSampler: { [reads, time] in reads.make(at: time) },
            apps: apps, files: { [apps, registry, catalog] in
                apps.answers.withLock { $0.asFilesAreRead.take() }?()
                return apps.answers.withLock {
                    $0.readings += 1
                    return ($0.registry ? registry : [], $0.catalog ? catalog : [])
                }
            },
            classifier: { DestinationClassifier(.listingNothing(suffixes: .notRead)) },
            vitals: provider ?? vitals, history: history,
            clock: time, storeClock: time
        )
    }

    var last: LiveReport? {
        report.withLock { $0 }
    }

    func running() async throws -> LiveWiring<RealParts> {
        let owner = make()
        let start = Task { await owner.start() }
        try await finishStarting(owner, start)
        return owner
    }

    func finishStarting(_ owner: LiveWiring<RealParts>, _ start: Task<Void, Never>) async throws {
        try await finishOpening(owner)
        await start.value
        // The initial pull can sum a connection made while its jobs are still running.
        try await wait { await owner.firstMinuteEnded }
        // Session settling runs on its own clock. Have a known process before simulating its first connection.
        let sessions = try #require(await owner.started.sessions)
        try await wait {
            if case .answered = await sessions.service.attribution(of: self.reads.key) {
                return true
            }
            return false
        }
    }

    func finishOpening(_ owner: LiveWiring<RealParts>) async throws {
        try await wait {
            let standing = await owner.standing
            return standing == .opening || standing == .recording
        }
        while await owner.standing == .opening {
            time.clock.pass(.seconds(1))
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(await owner.standing == .recording)
        try await wait { self.last?.standing == .recording && self.last?.days != nil }
    }

    func wait(isolation _: isolated (any Actor)? = #isolation, _ reached: () async throws -> Bool) async throws {
        while try await !reached() {
            try Task.checkCancellation()
            await Task.yield()
        }
    }

    /// The sampler can finish a look before the pipeline has read it. The first question about a process
    /// is due 400 ms after that reading, and the time allowed for an answer also runs on this clock.
    func advance(
        isolation _: isolated (any Actor)? = #isolation, until reached: () async throws -> Bool
    ) async throws {
        while try await !reached() {
            time.clock.pass(.seconds(1))
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    func look(_ number: UInt8, by owner: LiveWiring<RealParts>, after seconds: Int? = nil) async throws {
        let sampler = try #require(await owner.started.sampler)
        let before = await sampler.looksCompleted
        reads.number.withLock { $0 = number }
        if let seconds {
            time.clock.pass(.seconds(seconds))
        } else {
            // The sampler keeps a grid. Adding a whole interval after attribution could miss its next slot.
            let now = time.clock.now
            try await wait { self.time.nextLook.withLock { $0 > now } }
            time.clock.pass(time.nextLook.withLock { $0 } - now)
        }
        try await wait { await sampler.looksCompleted > before }
    }

    func record(_ number: UInt8, by owner: LiveWiring<RealParts>, count: Int) async throws {
        try await look(number, by: owner)
        try await advance {
            await owner.glanceOpens()
            return try self.count("SELECT count(*) FROM flow") >= count
        }
    }

    /// A second connection reads the committed tables themselves, bypassing all masking by the day or store.
    func count(_ sql: String) throws -> Int {
        let connection = try openDatabase()
        defer { sqlite3_close(connection) }
        var statement: OpaquePointer?
        try #require(sqlite3_prepare_v2(connection, sql, -1, &statement, nil) == SQLITE_OK)
        defer { sqlite3_finalize(statement) }
        try #require(sqlite3_step(statement) == SQLITE_ROW)
        return Int(sqlite3_column_int64(statement, 0))
    }

    func execute(_ sql: String) throws {
        let connection = try openDatabase()
        defer { sqlite3_close(connection) }
        try #require(sqlite3_exec(connection, sql, nil, nil, nil) == SQLITE_OK)
    }

    /// Copy the whole record, including committed changes in the log, even while one end is open.
    func copyRecord(to other: RecordingRig) throws {
        let source = try openDatabase()
        defer { sqlite3_close(source) }
        let destination = try other.openDatabase()
        defer { sqlite3_close(destination) }
        let copy = try #require(sqlite3_backup_init(destination, "main", source, "main"))
        let result = sqlite3_backup_step(copy, -1)
        try #require(sqlite3_backup_finish(copy) == SQLITE_OK)
        try #require(result == SQLITE_DONE)
    }

    func whileWriterIsBusy(
        isolation: isolated (any Actor)? = #isolation, _ work: () async throws -> Void
    ) async throws {
        try await alongside("BEGIN IMMEDIATE", isolation: isolation, work)
    }

    func alongside(
        _ start: String, isolation _: isolated (any Actor)? = #isolation, _ work: () async throws -> Void
    ) async throws {
        let other = try openDatabase()
        defer { sqlite3_close(other) }
        try #require(sqlite3_exec(other, start, nil, nil, nil) == SQLITE_OK)
        defer { sqlite3_exec(other, "ROLLBACK", nil, nil, nil) }
        try await work()
    }

    /// Take the writer synchronously after the erase's rebuild, before the pipeline can name its browsers again.
    func holdNextScrub(in flows: FlowStore) async -> @Sendable () -> Void {
        let held = Mutex<OpaquePointer?>(nil)
        _ = await flows.cleanup {
            do {
                try held.withLock { connection in
                    guard connection == nil else { return }
                    let other = try self.openDatabase()
                    connection = other
                    try #require(sqlite3_exec(other, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK)
                }
            } catch {
                Issue.record(error)
            }
        }
        return {
            held.withLock {
                if let connection = $0.take() {
                    sqlite3_exec(connection, "ROLLBACK", nil, nil, nil)
                    sqlite3_close(connection)
                }
            }
        }
    }

    private func openDatabase() throws -> OpaquePointer {
        var handle: OpaquePointer?
        let path = file.path(percentEncoded: false)
        try #require(sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK)
        sqlite3_busy_timeout(handle, 5000)
        return try #require(handle)
    }

    struct Places: Equatable {
        let flows: Int
        let destinations: Int
        let contacts: Int
        let minutes: Int

        static let none = Places(flows: 0, destinations: 0, contacts: 0, minutes: 0)
    }

    func places() throws -> Places {
        try Places(
            flows: count("""
            SELECT count(*) FROM flow WHERE remote_address IS NOT NULL OR local_address IS NOT NULL
                OR host IS NOT NULL OR destination > 1 OR local_port IS NOT NULL OR remote_port IS NOT NULL
            """),
            destinations: count("SELECT count(*) FROM destination WHERE id > 1"),
            contacts: count("SELECT count(*) FROM contact"),
            minutes: count("SELECT count(*) FROM flow_minute WHERE destination > 1")
        )
    }
}
