// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import Synchronization

/// The app's database file, opened, checked and migrated.
///
/// One file holds every table (architecture §8); vitals history is the first. It is created readable and writable by
/// its owner only, and SQLite gives its WAL and shared-memory files the same permissions. A file that cannot be opened,
/// fails SQLite's check, or was written by a newer version is left exactly as it was and reported with a typed error:
/// the store never deletes or replaces a database on its own.
public final class SightDatabase: Sendable {
    private static let log = SightLog(.store)

    /// The database file.
    public let url: URL

    /// Writes go through the store's single writer; reads take a snapshot each and never wait for a write.
    let pool: DatabasePool

    private let closed = Mutex(false)

    /// Whether `close()` has been called.
    public var isClosed: Bool {
        closed.withLock { $0 }
    }

    private init(url: URL, pool: DatabasePool) {
        self.url = url
        self.pool = pool
    }

    /// Opens the database at a file URL, creating the file and its folder if needed, and brings its schema up to date.
    ///
    /// It reads the whole file once to check it, so it always runs away from the caller's actor, never on the main
    /// one.
    @concurrent
    public static func open(at url: URL) async throws(StoreError) -> SightDatabase {
        let path = url.path(percentEncoded: false)
        try createIfMissing(path: path, folder: url.deletingLastPathComponent())
        try check(url: url)
        let pool: DatabasePool
        do {
            pool = try DatabasePool(path: path, configuration: configuration())
        } catch {
            throw storeError(error)
        }
        do {
            try StoreMigrations.migrator().migrate(pool)
        } catch {
            log.error("Could not bring the database schema up to date (code \(resultCode(error), privacy: .public))")
            try? pool.close()
            throw .writeFailed
        }
        restrictPermissions(path: path)
        return SightDatabase(url: url, pool: pool)
    }

    /// Closes every connection. Reads and writes after this fail.
    public func close() {
        closed.withLock { $0 = true }
        try? pool.close()
    }

    // MARK: - Leaving nothing behind

    /// Rebuilds the file from the rows it holds, and empties the WAL, so that neither keeps a copy of anything deleted.
    /// It runs on the writer's connection with no read of this database in progress (`barrierWriteWithoutTransaction`).
    ///
    /// The copy it is made from is as large as the database. It goes to a temporary file, not to memory as the store's
    /// sorts do, and few of its pages are held at a time (`StoreSQL.rebuildPragmas`). Where there is no room for it,
    /// this throws, and the WAL is emptied all the same. Returns whether the WAL could be emptied; until it is, the
    /// file still has its old pages.
    static func rebuild(_ connection: Database) throws -> Bool {
        do {
            defer { try? connection.execute(sql: StoreSQL.usualPragmas) }
            try connection.execute(sql: StoreSQL.rebuildPragmas)
            try connection.execute(sql: StoreSQL.vacuum)
        } catch {
            _ = try? truncateWAL(connection)
            throw error
        }
        return try truncateWAL(connection)
    }

    /// Copies the WAL into the database and empties it, on the writer's connection with no read of this database in
    /// progress (`barrierWriteWithoutTransaction`). Another process holding the file open can still keep it from
    /// completing; it is tried twice. Returns whether it completed.
    static func truncateWAL(_ connection: Database) throws -> Bool {
        try connection.execute(sql: StoreSQL.shortBusyWait)
        defer { try? connection.execute(sql: StoreSQL.usualBusyWait) }
        for _ in 0 ..< 2 {
            let row = try Row.fetchOne(connection, sql: StoreSQL.checkpointTruncate)
            let busy: Int = row?[0] ?? 1
            if busy == 0 {
                return true
            }
        }
        return false
    }

    // MARK: - Opening

    private static func configuration() -> Configuration {
        var configuration = Configuration()
        configuration.label = "SightStore"
        configuration.foreignKeysEnabled = true
        configuration.busyMode = .timeout(10)
        configuration.prepareDatabase { connection in
            try connection.execute(sql: StoreSQL.connectionPragmas)
        }
        return configuration
    }

    /// Creates the folder (owner only) and an empty file with mode 0600, before SQLite sees either.
    private static func createIfMissing(path: String, folder: URL) throws(StoreError) {
        do {
            try FileManager.default.createDirectory(
                at: folder,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw .cannotOpen
        }
        let descriptor = Darwin.open(path, O_CREAT | O_EXCL | O_RDWR | O_CLOEXEC, 0o600)
        if descriptor >= 0 {
            Darwin.close(descriptor)
        } else if errno != EEXIST {
            throw .cannotOpen
        }
    }

    /// The folder beside a database where it is checked: its name says what it is, so the copy in it can never be
    /// taken for the database.
    static func checkFolder(for url: URL) -> URL {
        url.deletingLastPathComponent().appending(
            path: url.deletingPathExtension().lastPathComponent + " check copy",
            directoryHint: .isDirectory
        )
    }

    /// Checks a copy of the file and its WAL, so nothing of the real file changes, not even SQLite's shared-memory
    /// index of it: SQLite's quick check, and whether a newer version has migrated it further than this one knows.
    /// On APFS the copy is a clone that shares the file's blocks, so it costs neither time nor space. On a volume
    /// without clones it is a full copy, which takes as much free space as the database for the length of the check.
    /// It is removed afterwards, and a copy left by a check that never finished is removed before the next.
    private static func check(url: URL) throws(StoreError) {
        let fileManager = FileManager.default
        let folder = checkFolder(for: url)
        do {
            if fileManager.fileExists(atPath: folder.path(percentEncoded: false)) {
                try fileManager.removeItem(at: folder)
            }
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [
                .posixPermissions: 0o700,
            ])
        } catch {
            throw .cannotOpen
        }
        defer { try? fileManager.removeItem(at: folder) }
        let clone = folder.appending(path: "copy for checking.sqlite")
        do {
            try fileManager.copyItem(at: url, to: clone)
            let wal = url.path(percentEncoded: false) + "-wal"
            if fileManager.fileExists(atPath: wal) {
                try fileManager.copyItem(atPath: wal, toPath: clone.path(percentEncoded: false) + "-wal")
            }
        } catch {
            throw .cannotOpen
        }
        var configuration = Configuration()
        configuration.label = "SightStore.check"
        let passed: Bool
        let superseded: Bool
        do {
            let queue = try DatabaseQueue(path: clone.path(percentEncoded: false), configuration: configuration)
            defer { try? queue.close() }
            (passed, superseded) = try queue.read { connection in
                let results = try String.fetchAll(connection, sql: StoreSQL.quickCheck)
                return try (results == ["ok"], StoreMigrations.migrator().hasBeenSuperseded(connection))
            }
        } catch {
            throw storeError(error)
        }
        guard passed else {
            log.error("The database failed its integrity check and was left as it was")
            throw .failedIntegrityCheck
        }
        guard !superseded else {
            log.error("The database was written by a newer version and was left as it was")
            throw .newerSchema
        }
    }

    /// Narrows an existing file and its companions to their owner, in case they were made before this rule.
    private static func restrictPermissions(path: String) {
        for file in [path, path + "-wal", path + "-shm"] where FileManager.default.fileExists(atPath: file) {
            _ = Darwin.chmod(file, 0o600)
        }
    }

    private static func storeError(_ error: any Error) -> StoreError {
        let code = resultCode(error)
        log.error("Could not open the database (code \(code, privacy: .public))")
        switch ResultCode(rawValue: code) {
        case .SQLITE_NOTADB, .SQLITE_CORRUPT: return .failedIntegrityCheck
        default: return .cannotOpen
        }
    }

    /// SQLite's primary result code for an error, or −1 when it did not come from SQLite. A number, never a message:
    /// messages can carry values.
    static func resultCode(_ error: any Error) -> Int32 {
        (error as? DatabaseError)?.resultCode.rawValue ?? -1
    }
}
