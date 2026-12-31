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
        let fixture = try await StoreFixture()
        let path = try await Self.databaseWithRows(fixture).path(percentEncoded: false)
        for file in [path, path + "-wal", path + "-shm"] {
            #expect(try Self.mode(file) == 0o600, "\(file)")
        }
    }

    @Test func `a missing folder is made for its owner only`() async throws {
        let folder = try TemporaryFolder()
        let database = try await SightDatabase.open(at: folder.file("nested/deeper/Sight.sqlite"))
        defer { database.close() }
        #expect(try Self.mode(folder.file("nested/deeper").path(percentEncoded: false)) == 0o700)
    }

    @Test(arguments: [0o755, 0o700, 0o355])
    func `an existing data folder keeps only the rights its owner had`(mode: Int) async throws {
        let folder = try TemporaryFolder()
        let path = folder.url.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: path)
        defer { _ = chmod(path, 0o700) }
        #expect(try await SightDatabase.open(at: folder.file("Sight.sqlite")).close())
        #expect(try Self.mode(path) == mode & 0o700)
    }

    @Test func `a data folder link leaves the permissions of its destination alone`() async throws {
        let (outer, other) = try (TemporaryFolder(), TemporaryFolder())
        let path = other.url.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        try FileManager.default.createSymbolicLink(at: outer.file("Data"), withDestinationURL: other.url)
        #expect(try await SightDatabase.open(at: outer.file("Data/Sight.sqlite")).close())
        #expect(try Self.mode(path) == 0o755)
    }

    @Test func `a file that is not a database is refused and left as it was`() async throws {
        let folder = try TemporaryFolder()
        let url = folder.file("Sight.sqlite")
        let bytes = Data(String(repeating: "Not a database, but a person's file. ", count: 200).utf8)
        try bytes.write(to: url)
        await #expect(throws: StoreError.failedIntegrityCheck) { try await SightDatabase.open(at: url) }
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test func `a damaged database is refused and left as it was`() async throws {
        let fixture = try await StoreFixture()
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
        let path = fixture.folder.url.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        await #expect(throws: StoreError.failedIntegrityCheck) { try await SightDatabase.open(at: url) }
        #expect(try Self.mode(path) == 0o755)
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test func `a database written by a newer version is refused and left as it was`() async throws {
        let fixture = try await StoreFixture()
        let url = try await Self.databaseWithRows(fixture)
        await fixture.store.close()
        let queue = try DatabaseQueue(path: url.path(percentEncoded: false))
        try await queue.write { connection in
            try connection.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('metrics-from-the-future')")
        }
        try queue.close()
        let bytes = try Data(contentsOf: url)
        let path = fixture.folder.url.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        await #expect(throws: StoreError.newerSchema) { try await SightDatabase.open(at: url) }
        #expect(try Self.mode(path) == 0o755)
        #expect(try Data(contentsOf: url) == bytes)
    }

    /// A newer version left the file with frames in its WAL not yet copied into it, as a crash would. The refusal
    /// leaves all three files exactly as they were.
    @Test func `a newer database with a live WAL is refused and its three files are left as they were`() async throws {
        let folder = try TemporaryFolder()
        let live = folder.file("live.sqlite").path(percentEncoded: false)
        let writer = try DatabasePool(path: live)
        try StoreMigrations.migrator().migrate(writer)
        try await writer.writeWithoutTransaction { connection in
            try connection.execute(sql: "PRAGMA wal_autocheckpoint = 0")
        }
        try await writer.write { connection in
            try connection.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('metrics-from-the-future')")
            try connection
                .execute(sql: "INSERT INTO metric_series (source, name, instance_kind) VALUES ('cpu', 'x', 0)")
        }
        let copy = folder.file("Sight.sqlite").path(percentEncoded: false)
        let suffixes = ["", "-wal", "-shm"]
        for suffix in suffixes {
            try FileManager.default.copyItem(atPath: live + suffix, toPath: copy + suffix)
        }
        try writer.close()
        let before = try suffixes.map { try Data(contentsOf: URL(filePath: copy + $0)) }
        #expect(before[1].count > 32, "the WAL holds frames")

        await #expect(throws: StoreError.newerSchema) { try await SightDatabase.open(at: URL(filePath: copy)) }
        let after = try suffixes.map { try Data(contentsOf: URL(filePath: copy + $0)) }
        #expect(after[0] == before[0], "the database file")
        #expect(after[1] == before[1], "the WAL")
        #expect(after[2] == before[2], "the shared memory")
    }

    @Test func `a database that cannot be created is reported`() async throws {
        let folder = try TemporaryFolder()
        try Data("a file where a folder should be".utf8).write(to: folder.file("taken"))
        await #expect(throws: StoreError.cannotOpen) {
            try await SightDatabase.open(at: folder.file("taken/Sight.sqlite"))
        }
    }

    @Test func `a database opened again keeps its rows`() async throws {
        let fixture = try await StoreFixture()
        _ = try await Self.databaseWithRows(fixture)
        await fixture.store.close()
        let reopened = try await fixture.reopened()
        let range = DateInterval(start: StoreFixture.midnight, duration: 600)
        let history = try await reopened.history(of: [TestSource.cpu.metric], in: range, resolution: .minute)
        #expect(history[TestSource.cpu.metric]?.buckets.allSatisfy { $0.summary != nil } == true)
    }

    @Test func `a closed store refuses reads and writes`() async throws {
        let fixture = try await StoreFixture()
        await fixture.store.close()
        await #expect(throws: StoreError.closed) { try await fixture.store.pull(from: fixture.provider) }
        await #expect(throws: HistoryReadError.unavailable) { try await fixture.store.recordedThrough() }
    }

    /// The check works on a copy in a folder of its own beside the database, named so it cannot be taken for it. A
    /// copy left by a check that never finished is removed at the next open, and nothing else is touched.
    @Test func `a check copy left behind is removed at the next open`() async throws {
        let folder = try TemporaryFolder()
        let url = folder.file("Sight.sqlite")
        try await SightDatabase.open(at: url).close()
        let stale = SightDatabase.checkFolder(for: url)
        #expect(stale.lastPathComponent == "Sight check copy")
        try FileManager.default.createDirectory(at: stale, withIntermediateDirectories: false)
        try Data("left by a check that never finished".utf8)
            .write(to: stale.appending(path: "copy for checking.sqlite"))

        let database = try await SightDatabase.open(at: url)
        defer { database.close() }
        #expect(!FileManager.default.fileExists(atPath: stale.path(percentEncoded: false)))
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.url.path(percentEncoded: false))
        #expect(left.allSatisfy { $0.hasPrefix("Sight.sqlite") }, "only the database's own files: \(left)")
    }

    /// The check makes its own folder there, and what the link led to is somebody else's.
    @Test(arguments: ["a file", "a folder", "nothing"])
    func `in the place of the check copy a link goes as a link at the next open`(target: String) async throws {
        let (folder, other) = try (TemporaryFolder(), TemporaryFolder())
        let bytes = Data("theirs".utf8)
        try bytes.write(to: other.file("a file"))
        try FileManager.default.createDirectory(at: other.file("a folder"), withIntermediateDirectories: false)
        try bytes.write(to: other.file("a folder/copy for checking.sqlite"))
        try FileManager.default.createSymbolicLink(
            at: folder.file("Sight check copy"), withDestinationURL: other.file(target)
        )
        #expect(try await SightDatabase.open(at: folder.file("Sight.sqlite")).close())
        #expect(try LeftRecord.contents(of: folder.url).keys.allSatisfy { $0.hasPrefix("Sight.sqlite") })
        #expect(try LeftRecord.contents(of: other.url) == [
            "a file": bytes, "a folder": nil, "a folder/copy for checking.sqlite": bytes,
        ])
    }
}
