// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

struct SightDatabaseLinkTests {
    enum Link: CaseIterable {
        case relative, absolute, chain

        func make(in folder: TemporaryFolder) throws -> URL {
            let files = FileManager.default
            try files.createDirectory(at: folder.file("Data"), withIntermediateDirectories: false)
            let link = folder.file("Data/Sight.sqlite")
            let destination: String
            switch self {
            case .relative: destination = "../" + target
            case .absolute: destination = folder.file(target).path(percentEncoded: false)
            case .chain:
                try files.createSymbolicLink(at: folder.file("middle"), withDestinationURL: folder.file(target))
                destination = "../middle"
            }
            try files.createSymbolicLink(atPath: link.path(percentEncoded: false), withDestinationPath: destination)
            return link
        }
    }

    static let target = "History [1] %.sqlite"
    static let endings = ["", "-wal", "-shm"]

    /// Ask SQLite itself, without going through the store's check or its handling of links.
    @Test func `SQLite keeps its WAL and shared memory beside the file a link leads to`() throws {
        let folder = try TemporaryFolder()
        try Data().write(to: folder.file(Self.target))
        let link = try Link.relative.make(in: folder)
        let writer = try DatabasePool(path: link.path(percentEncoded: false))
        defer { try? writer.close() }
        try StoreMigrations.migrator().migrate(writer)
        for ending in Self.endings.dropFirst() {
            #expect(HeldFolder.entry(atPath: folder.file(Self.target + ending).path(percentEncoded: false)) == .other)
            #expect(HeldFolder.entry(atPath: link.path(percentEncoded: false) + ending) == .nothing)
        }
    }

    enum State {
        case sound, newer, newerInWAL, damaged
    }

    /// A copy made while the writer is open, so closing it can't move the last transaction out of the WAL.
    private static func leave(_ state: State, in folder: TemporaryFolder) async throws {
        let live = folder.file("live.sqlite")
        let writer = try DatabasePool(path: live.path(percentEncoded: false))
        defer { try? writer.close() }
        try StoreMigrations.migrator().migrate(writer)
        try await writer.writeWithoutTransaction { connection in
            try connection.execute(sql: "PRAGMA wal_autocheckpoint = 0")
            _ = try connection.checkpoint(.truncate)
        }
        let before = try Data(contentsOf: live)
        try await writer.write { connection in
            try connection
                .execute(sql: "INSERT INTO metric_series (source, name, instance_kind) VALUES ('cpu', 'x', 0)")
            if state == .newer || state == .newerInWAL {
                try connection.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('future')")
            }
        }
        if state == .newer || state == .damaged {
            try await writer.writeWithoutTransaction { _ = try $0.checkpoint(.truncate) }
        } else {
            try #require(try Data(contentsOf: live) == before)
            try #require(try Data(contentsOf: folder.file("live.sqlite-wal")).count > 32)
        }
        for ending in endings {
            var bytes = try Data(contentsOf: folder.file("live.sqlite" + ending))
            if state == .damaged, ending.isEmpty {
                bytes[0] = 0
            }
            try bytes.write(to: folder.file(target + ending))
        }
    }

    @Test(arguments: Link.allCases)
    func `a linked database keeps its rows and protects its real companions`(kind: Link) async throws {
        let folder = try TemporaryFolder()
        try await Self.leave(.sound, in: folder)
        let link = try kind.make(in: folder)
        let farFolder = folder.url.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o750], ofItemAtPath: farFolder)
        let path = folder.file(Self.target).path(percentEncoded: false)
        let besideLink = link.path(percentEncoded: false) + "-wal"
        try Data("unrelated".utf8).write(to: URL(filePath: besideLink))
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: besideLink)
        for ending in Self.endings {
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path + ending)
        }
        let database = try await SightDatabase.open(at: link, rebuild: SightDatabase.rebuild) {
            let copy = SightDatabase.checkFolder(for: link).appending(path: StoreFiles.checkCopy)
            #expect(HeldFolder.entry(atPath: copy.path(percentEncoded: false)) == .other)
        }
        defer { database.close() }
        let rows = try await database.pool.read { try String.fetchAll($0, sql: "SELECT name FROM metric_series") }
        #expect(rows == ["x"])
        for ending in Self.endings {
            #expect(try SightDatabaseTests.mode(path + ending) == 0o600, "ending: \(ending)")
        }
        #expect(try SightDatabaseTests.mode(besideLink) == 0o644)
        #expect(try SightDatabaseTests.mode(farFolder) == 0o750)
    }

    @Test func `a file link replaced during the check still opens the database that was checked`() async throws {
        let folder = try TemporaryFolder()
        try await Self.leave(.sound, in: folder)
        let link = try Link.relative.make(in: folder)
        let other = folder.file("other.sqlite")
        try Data().write(to: other)
        let database = try await SightDatabase.open(at: link, rebuild: SightDatabase.rebuild) {
            do {
                try FileManager.default.removeItem(at: link)
                try FileManager.default.createSymbolicLink(at: link, withDestinationURL: other)
            } catch {
                Issue.record(error)
            }
        }
        defer { database.close() }
        let rows = try await database.pool.read { try String.fetchAll($0, sql: "SELECT name FROM metric_series") }
        #expect(rows == ["x"])
        #expect(try Data(contentsOf: other).isEmpty)
    }

    /// Include the bytes of each link itself as well as the files at both ends.
    private static func snapshot(_ folder: TemporaryFolder) throws -> [String: Data?] {
        var result = try LeftRecord.contents(of: folder.url)
        for (name, bytes) in result where bytes == nil {
            let path = folder.file(name).path(percentEncoded: false)
            if HeldFolder.entry(atPath: path) == .link {
                result[name] = try Data(FileManager.default.destinationOfSymbolicLink(atPath: path).utf8)
            }
        }
        return result
    }

    @Test(arguments: Link.allCases, [State.newer, .newerInWAL, .damaged])
    func `refusing a linked database changes nothing at either end`(kind: Link, state: State) async throws {
        let folder = try TemporaryFolder()
        try await Self.leave(state, in: folder)
        let link = try kind.make(in: folder)
        let before = try Self.snapshot(folder)
        let refusal: StoreError = state == .damaged ? .failedIntegrityCheck : .newerSchema
        await #expect(throws: refusal) { try await SightDatabase.open(at: link) }
        #expect(try Self.snapshot(folder) == before)
    }

    @Test(arguments: [false, true])
    func `a dangling link or a ring creates no database`(ring: Bool) async throws {
        let folder = try TemporaryFolder()
        let link = try Link.relative.make(in: folder)
        if ring {
            try FileManager.default.createSymbolicLink(at: folder.file(Self.target), withDestinationURL: link)
        }
        let before = try Self.snapshot(folder)
        await #expect(throws: StoreError.cannotOpen) { try await SightDatabase.open(at: link) }
        #expect(try Self.snapshot(folder) == before)
    }
}
