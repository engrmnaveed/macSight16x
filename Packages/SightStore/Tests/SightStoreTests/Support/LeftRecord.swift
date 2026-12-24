// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Testing

/// A data folder as a Sight leaves it that died during a check: the database, a log with a row that is not in it yet,
/// the memory its connections shared, a journal, the copy that was being checked with the same beside it, and the empty
/// file whose locks said that it was open.
struct LeftRecord {
    /// It stands in the database, in its log and in the copy, and nowhere else.
    static let text = "only-in-this-record"

    /// What the data folder lies in.
    let outer: TemporaryFolder

    /// The data folder.
    let folder: URL

    var database: URL {
        folder.appending(path: "Sight.sqlite")
    }

    var files: StoreFiles {
        StoreFiles(of: database)
    }

    static func make() async throws -> LeftRecord {
        let outer = try TemporaryFolder()
        let live = try TemporaryFolder()
        let source = live.file("Sight.sqlite")
        let database = try await SightDatabase.open(at: source)
        try await insert("\(text)-1", into: database)
        _ = try await database.pool.writeWithoutTransaction { connection in
            try connection.execute(sql: "PRAGMA wal_autocheckpoint = 0")
            return try connection.checkpoint(.truncate)
        }
        try await insert("\(text)-2", into: database)

        let folder = outer.url.appending(path: "Data", directoryHint: .isDirectory)
        let record = LeftRecord(outer: outer, folder: folder)
        let check = folder.appending(path: record.files.checkFolder, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: check, withIntermediateDirectories: true)
        let path = source.path(percentEncoded: false)
        for ending in ["", "-wal", "-shm"] {
            let bytes = try Data(contentsOf: URL(filePath: path + ending))
            try bytes.write(to: folder.appending(path: "Sight.sqlite" + ending))
            try bytes.write(to: check.appending(path: StoreFiles.checkCopy + ending))
        }
        try Data(text.utf8).write(to: folder.appending(path: "Sight.sqlite-journal"))
        try Data(text.utf8).write(to: check.appending(path: StoreFiles.checkCopy + "-journal"))
        try Data().write(to: folder.appending(path: "Sight.lock"))
        #expect(database.close())
        return record
    }

    private static func insert(_ name: String, into database: SightDatabase) async throws {
        try await database.pool.write { connection in
            try connection.execute(
                sql: "INSERT INTO metric_series (source, name, instance_kind) VALUES ('cpu', ?, 0)",
                arguments: [name]
            )
        }
    }

    // MARK: - What is there

    /// Everything in a folder, by its path from there: a file's bytes, or `nil` for a folder and for a link.
    static func contents(of folder: URL) throws -> [String: Data?] {
        let root = folder.path(percentEncoded: false)
        return try FileManager.default.subpathsOfDirectory(atPath: root).reduce(into: [:]) { contents, path in
            let file = folder.appending(path: path)
            let type = try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[.type]
            let isFile = type as? FileAttributeType == .typeRegular
            contents[path] = isFile ? try Data(contentsOf: file) : .some(nil)
        }
    }

    func contents() throws -> [String: Data?] {
        try Self.contents(of: folder)
    }

    /// The files in a folder that hold the record's text.
    static func holders(in folder: URL) throws -> [String] {
        try contents(of: folder).filter { $0.value?.range(of: Data(text.utf8)) != nil }.keys.sorted()
    }

    /// How many of the record's two rows a database has.
    static func rows(in database: SightDatabase) async throws -> Int? {
        try await database.pool.read { connection in
            try Int.fetchOne(
                connection,
                sql: "SELECT count(*) FROM metric_series WHERE name GLOB ?",
                arguments: [text + "-*"]
            )
        }
    }

    // MARK: - What may not be deleted

    /// Does some work while a file or folder can't be deleted, nor anything in a folder.
    static func locking<Value>(_ url: URL, _ work: () throws -> Value) throws -> Value {
        let path = url.path(percentEncoded: false)
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: path)
        defer {
            do {
                try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: path)
            } catch {
                Issue.record("\(url.lastPathComponent) stays locked: \(error)")
            }
        }
        return try work()
    }
}
