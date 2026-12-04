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
    public static func open(at url: URL) throws(StoreError) -> SightDatabase {
        let path = url.path(percentEncoded: false)
        try createIfMissing(path: path, folder: url.deletingLastPathComponent())
        try check(path: path)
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

    /// Checks the file through a read-only connection, which cannot change it: SQLite's quick check, and whether a
    /// newer version has migrated it further than this one knows.
    private static func check(path: String) throws(StoreError) {
        var configuration = Configuration()
        configuration.readonly = true
        configuration.label = "SightStore.check"
        let passed: Bool
        let superseded: Bool
        do {
            let queue = try DatabaseQueue(path: path, configuration: configuration)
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
