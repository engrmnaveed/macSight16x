// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
import Synchronization

/// The app's database file, opened, checked and migrated.
///
/// One file holds every table (architecture §8); vitals history is the first. It is created readable and writable by
/// its owner only, and SQLite gives its WAL and shared-memory files the same permissions. A file that cannot be opened,
/// fails SQLite's check, or was written by a newer version is left exactly as it was and reported with a typed error:
/// the store never deletes or replaces a database on its own.
public final class SightDatabase: Sendable {
    static let log = SightLog(.store)

    /// The database file.
    public let url: URL

    /// Writes go through the store's single writer; reads take a snapshot each and never wait for a write.
    let pool: DatabasePool

    /// What came of the compaction that was owed when the database was opened, if one was (`compactAtStart(_:by:)`).
    let compactionAtStart: FlowCompaction

    /// The compaction that is owed, as the mark in the file has it, whichever store owes it. It is changed inside a
    /// write transaction, or while the writer is held.
    let debt: Mutex<CompactionDebt>

    /// The compactions under way, and what a quit leaves of them.
    let compactions = Mutex(CompactionsUnderWay())

    /// Store time, which everything that is stored goes by, whichever store writes it.
    let time = StoreTimeKeeper()

    /// All flow writers and readers over this open file share one browser list and one closing.
    let farEnds = Mutex(FarEndGate())

    /// Store time now, or `nil` until the metrics store has read the clocks once since the start.
    public var storeTime: StoreMoment? {
        time.moment
    }

    private let closed = Mutex(false)

    /// Whether a connection could not be closed. It is held while one call of `close()` is at work, so that a second
    /// waits for its answer.
    private let failedToClose = Mutex(false)

    /// Whether `close()` has been called.
    public var isClosed: Bool {
        closed.withLock { $0 }
    }

    private init(url: URL, pool: DatabasePool, compactionAtStart: FlowCompaction) {
        self.url = url
        self.pool = pool
        self.compactionAtStart = compactionAtStart
        let reason: CompactionReason? = switch compactionAtStart {
        case .notOwed, .done: nil
        case .owed: .aged
        case .failed: .cleared
        }
        debt = Mutex(CompactionDebt(reason))
    }

    /// Opens the database at a file URL, creating the file and its folder if needed, and brings its schema up to date.
    /// If its files must still be rebuilt without something that was cleared, or cleaned of an answer that is gone,
    /// that is done here, before anything is read or written (store.md §15.8, §16). What only went by its age waits.
    ///
    /// It reads the whole file once to check it, so it always runs away from the caller's actor, never on the main
    /// one.
    @concurrent
    public static func open(
        at url: URL, onCloseFailure: @Sendable () -> Void = {}
    ) async throws(StoreError) -> SightDatabase {
        try await open(at: url, onCloseFailure: onCloseFailure, rebuild: rebuild)
    }

    /// Opens the database as `open(at:)` does, and rebuilds its files as the caller says, on a disk that has as much
    /// room as the caller says. The same migrator checks the copy and upgrades the file. `whileChecking`
    /// is called while the copy that is checked is open.
    @concurrent
    static func open(
        at url: URL,
        onCloseFailure: @Sendable () -> Void = {},
        rebuild: @escaping Rebuild,
        room: DiskRoom? = nil,
        migrator: DatabaseMigrator = StoreMigrations.migrator(),
        whileChecking: @Sendable () -> Void = {}
    ) async throws(StoreError) -> SightDatabase {
        let path = url.path(percentEncoded: false)
        let folder = url.deletingLastPathComponent()
        try createIfMissing(path: path, folder: folder)
        let destination = try resolvedPath(path)
        try check(path: destination, in: checkFolder(for: url), migrator: migrator, whileChecking)
        let pool: DatabasePool
        do {
            pool = try DatabasePool(path: destination, configuration: configuration())
        } catch {
            throw storeError(error)
        }
        do {
            try migrator.migrate(pool)
        } catch {
            log.error("Could not bring the database schema up to date (code \(resultCode(error), privacy: .public))")
            do {
                try pool.close()
            } catch {
                onCloseFailure()
            }
            throw .writeFailed
        }
        let compaction = await compactAtStart(pool, by: rebuild, room: room ?? DiskRoom(at: url))
        _ = await ProgramAnswerStore.payDebt(of: pool, by: truncateWAL)
        restrictPermissions(path: destination)
        restrictFolderPermissions(folder)
        return SightDatabase(url: url, pool: pool, compactionAtStart: compaction)
    }

    /// Closes every connection, and says whether all of them are closed. Reads and writes after this fail.
    ///
    /// It waits for what is under way, a rebuild of the file included. The files may be deleted only after `true`
    /// (`StoreFiles.delete()`). Once a connection could not be closed the answer stays `false`: GRDB's second call
    /// finds nothing left to close and reports no error, though that one is still open.
    @discardableResult
    public func close() -> Bool {
        closed.withLock { $0 = true }
        return failedToClose.withLock { hasFailed in
            do {
                try pool.close()
            } catch {
                Self.log.error("Could not close the database (code \(Self.resultCode(error), privacy: .public))")
                hasFailed = true
            }
            return !hasFailed
        }
    }

    // MARK: - Opening

    /// What every connection to the database is opened with. All but one kind check references
    /// (`writeUnchecked(_:)`).
    static func configuration(checksReferences: Bool = true) -> Configuration {
        var configuration = Configuration()
        configuration.label = "SightStore"
        configuration.foreignKeysEnabled = checksReferences
        configuration.busyMode = .timeout(10)
        configuration.prepareDatabase { connection in
            try connection.execute(sql: StoreSQL.connectionPragmas)
            if !checksReferences {
                try connection.execute(sql: StoreSQL.uncheckedPragmas)
            }
        }
        return configuration
    }

    /// Creates the folder (owner only) and an empty file with mode 0600, before SQLite sees either.
    static func createIfMissing(path: String, folder: URL) throws(StoreError) {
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

    /// SQLite keeps its WAL beside the file a link leads to. Resolve once for the copy, the pool and the permissions.
    /// A dangling link or a loop must fail here, before SQLite can create a file.
    private static func resolvedPath(_ path: String) throws(StoreError) -> String {
        guard let resolved = realpath(path, nil) else { throw .cannotOpen }
        defer { free(resolved) }
        guard let destination = String(validatingCString: resolved) else { throw .cannotOpen }
        return destination
    }

    /// The folder beside a database where it is checked, with no slash at its end: with one, macOS follows a link.
    static func checkFolder(for url: URL) -> URL {
        url.deletingLastPathComponent().appending(path: StoreFiles(of: url).checkFolder, directoryHint: .notDirectory)
    }

    /// Checks a copy of the file and its WAL, so nothing of the real file changes, not even SQLite's shared-memory
    /// index of it: SQLite's quick check, whether a newer version has migrated it further than this one knows, and
    /// whether the row that every pull goes out from can be read (`StoreProgress.load(_:)`).
    /// If the database is a link, Sight copies the database and its WAL from their actual location into the check
    /// folder beside the link. On the same APFS volume, the copy is a clone that shares the original files' blocks.
    /// Across volumes (even on APFS) or on a volume without clones, the destination needs room for a full copy of
    /// both files while the check runs.
    /// It is removed afterwards, and a copy left by a check that never finished is removed before the next. So is a
    /// link that stands in the folder's place, wherever it leads, and what it leads to stays.
    private static func check(
        path: String,
        in folder: URL,
        migrator: DatabaseMigrator,
        _ whileChecking: () -> Void
    ) throws(StoreError) {
        let fileManager = FileManager.default
        do {
            if HeldFolder.entry(atPath: folder.path(percentEncoded: false)) != .nothing {
                try fileManager.removeItem(at: folder)
            }
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [
                .posixPermissions: 0o700,
            ])
        } catch {
            throw .cannotOpen
        }
        defer { try? fileManager.removeItem(at: folder) }
        let clone = folder.appending(path: StoreFiles.checkCopy).path(percentEncoded: false)
        do {
            try fileManager.copyItem(atPath: path, toPath: clone)
            let wal = path + "-wal"
            if fileManager.fileExists(atPath: wal) {
                try fileManager.copyItem(atPath: wal, toPath: clone + "-wal")
            }
        } catch {
            throw .cannotOpen
        }
        var configuration = Configuration()
        configuration.label = "SightStore.check"
        let refusal: StoreError?
        do {
            let queue = try DatabaseQueue(path: clone, configuration: configuration)
            defer { try? queue.close() }
            refusal = try queue.read { try Self.refusal(of: $0, migrator: migrator, whileChecking) }
        } catch {
            throw storeError(error)
        }
        if let refusal {
            throw refusal
        }
    }

    /// Why a database may not be used, or `nil` where it may.
    private static func refusal(
        of connection: Database,
        migrator: DatabaseMigrator,
        _ whileChecking: () -> Void
    ) throws -> StoreError? {
        let results = try String.fetchAll(connection, sql: StoreSQL.quickCheck)
        whileChecking()
        guard results == ["ok"] else {
            log.error("The database failed its integrity check and was left as it was")
            return .failedIntegrityCheck
        }
        guard try !migrator.hasBeenSuperseded(connection) else {
            log.error("The database was written by a newer version and was left as it was")
            return .newerSchema
        }
        // A file that no migration was run on has no table yet.
        guard try migrator.appliedIdentifiers(connection).isEmpty || (try? StoreProgress.load(connection)) != nil else {
            log.error("How far the store got cannot be read, and the database was left as it was")
            return .failedIntegrityCheck
        }
        return nil
    }

    /// Narrows an existing file and its companions to their owner, in case they were made before this rule.
    private static func restrictPermissions(path: String) {
        let files = [path] + StoreFiles.companions.map { path + $0 }
        for file in files where FileManager.default.fileExists(atPath: file) {
            _ = Darwin.chmod(file, 0o600)
        }
    }

    /// A link may lead to a folder shared with other things. A slash at the end would follow it even with O_NOFOLLOW.
    private static func restrictFolderPermissions(_ folder: URL) {
        var path = folder.path(percentEncoded: false)
        while path.hasSuffix("/") {
            path.removeLast()
        }
        // Searching the folder suffices even where its owner can't list its contents.
        let descriptor = Darwin.open(path, O_SEARCH | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else {
            if errno != ELOOP {
                log.error("Could not open the data folder to narrow its permissions")
            }
            return
        }
        defer { Darwin.close(descriptor) }
        var status = stat()
        guard fstat(descriptor, &status) == 0, status.st_uid == geteuid() else {
            log.error("Could not confirm ownership of the data folder")
            return
        }
        if status.st_mode & 0o077 != 0, fchmod(descriptor, status.st_mode & ~0o077) != 0 {
            log.error("Could not narrow the permissions of the data folder")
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
