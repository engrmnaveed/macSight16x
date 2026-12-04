// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import SightVitals
import Testing

struct SightDatabaseTests {
    static func mode(_ path: String) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        return try #require(attributes[.posixPermissions] as? Int)
    }

    /// Writes a few minutes so the WAL and shared-memory files exist, and returns the database file.
    static func databaseWithRows(_ fixture: StoreFixture) async throws -> URL {
        let source = TestSource.cpu
        await fixture.provider.setCapabilities(source.capabilities(.standard), of: source.id)
        await fixture.provider.record(source.metric, of: source.id, StoreFixture.points(from: 0, to: 600, every: 5))
        fixture.clock.advance(by: 610)
        try await fixture.store.pull(from: fixture.provider)
        return fixture.databaseURL
    }

    @Test func `the database, its WAL and its shared memory are readable and writable by their owner only`(
    ) async throws {
        let fixture = try StoreFixture()
        let path = try await Self.databaseWithRows(fixture).path(percentEncoded: false)
        for file in [path, path + "-wal", path + "-shm"] {
            #expect(try Self.mode(file) == 0o600, "\(file)")
        }
    }

    @Test func `a missing folder is made for its owner only`() throws {
        let folder = try TemporaryFolder()
        let database = try SightDatabase.open(at: folder.file("nested/deeper/Sight.sqlite"))
        defer { database.close() }
        #expect(try Self.mode(folder.file("nested/deeper").path(percentEncoded: false)) == 0o700)
    }

    @Test func `a file that is not a database is refused and left as it was`() throws {
        let folder = try TemporaryFolder()
        let url = folder.file("Sight.sqlite")
        let bytes = Data(String(repeating: "Not a database, but a person's file. ", count: 200).utf8)
        try bytes.write(to: url)
        #expect(throws: StoreError.failedIntegrityCheck) { try SightDatabase.open(at: url) }
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test func `a damaged database is refused and left as it was`() async throws {
        let fixture = try StoreFixture()
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(40))
        try await fixture.simulate(provider, for: 3600)
        _ = try await fixture.store.database.pool.writeWithoutTransaction { try $0.checkpoint(.truncate) }
        await fixture.store.close()
        let url = fixture.databaseURL
        var bytes = try Data(contentsOf: url)
        try #require(bytes.count >= 8 * 4096)
        for offset in 4096 ..< bytes.count where offset % 4096 >= 8 {
            bytes[offset] = 0xA5
        }
        try bytes.write(to: url)
        #expect(throws: StoreError.failedIntegrityCheck) { try SightDatabase.open(at: url) }
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test func `a database written by a newer version is refused and left as it was`() async throws {
        let fixture = try StoreFixture()
        let url = try await Self.databaseWithRows(fixture)
        await fixture.store.close()
        let queue = try DatabaseQueue(path: url.path(percentEncoded: false))
        try await queue.write { connection in
            try connection.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('metrics-from-the-future')")
        }
        try queue.close()
        let bytes = try Data(contentsOf: url)
        #expect(throws: StoreError.newerSchema) { try SightDatabase.open(at: url) }
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test func `a database that cannot be created is reported`() throws {
        let folder = try TemporaryFolder()
        try Data("a file where a folder should be".utf8).write(to: folder.file("taken"))
        #expect(throws: StoreError.cannotOpen) { try SightDatabase.open(at: folder.file("taken/Sight.sqlite")) }
    }

    @Test func `a database opened again keeps its rows`() async throws {
        let fixture = try StoreFixture()
        _ = try await Self.databaseWithRows(fixture)
        await fixture.store.close()
        let reopened = try fixture.reopened()
        let range = DateInterval(start: StoreFixture.midnight, duration: 600)
        let history = try await reopened.history(of: [TestSource.cpu.metric], in: range, resolution: .minute)
        #expect(history[TestSource.cpu.metric]?.buckets.allSatisfy { $0.summary != nil } == true)
    }

    @Test func `a closed store refuses reads and writes`() async throws {
        let fixture = try StoreFixture()
        await fixture.store.close()
        await #expect(throws: StoreError.closed) { try await fixture.store.pull(from: fixture.provider) }
        await #expect(throws: HistoryReadError.unavailable) { try await fixture.store.recordedThrough() }
    }
}
