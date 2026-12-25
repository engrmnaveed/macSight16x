// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightCore
import SightFlows

/// Leaving nothing behind: rebuilding the database's files without what was deleted, and the mark that says it is owed
/// (store.md §15.8).
///
/// The mark is the number SQLite keeps in the file's header for the application (`PRAGMA user_version`). Nothing else
/// uses it: the migrator keeps a table of its own. It is written like a row, so it is there exactly when what it stands
/// for is, and it survives a crash.
extension SightDatabase {
    /// Rebuilds the file. The store's own is `rebuild(_:)`.
    typealias Rebuild = @Sendable (Database) throws -> Void

    // MARK: - The mark

    /// Marks a compaction as owed, inside the transaction that deleted what the files may still hold a copy of. Whoever
    /// runs that transaction also says so to `debt`, before it ends.
    static func oweCompaction(_ connection: Database, for reason: CompactionReason) throws {
        if reason == .cleared {
            try connection.execute(sql: StoreSQL.compactionOwed)
        } else if try owedCompaction(connection) == nil {
            try connection.execute(sql: StoreSQL.compactionOwedByAge)
        }
    }

    /// Why a compaction is marked as owed, or `nil` where none is.
    static func owedCompaction(_ connection: Database) throws -> CompactionReason? {
        try CompactionReason(mark: Int.fetchOne(connection, sql: StoreSQL.compactionMark) ?? 0)
    }

    /// What the writer's connection knows of the commits of every other one: another number once one of them has
    /// committed, in this process (`writeUnchecked(_:)`) or not. What the writer does itself, a rebuild included,
    /// leaves it as it is.
    static func othersVersion(_ connection: Database) throws -> Int? {
        try Int.fetchOne(connection, sql: StoreSQL.othersVersion)
    }

    /// Takes a mark back that a clean-up of the files has paid for, unless another connection has committed since
    /// `version` was read, before that clean-up began: it may have deleted something and set the same mark. The mark
    /// then stays, at worst for a clean-up too many. It is one transaction, so nobody commits between the look and the
    /// taking back.
    static func takeBackMark(
        since version: Int?,
        _ connection: Database,
        _ takeBack: () throws -> Void
    ) throws {
        try connection.inTransaction(.immediate) {
            if let version, try othersVersion(connection) == version {
                try takeBack()
            }
            return .commit
        }
    }

    /// Owes the compaction that the file's mark asks for where this store does not know of it: another that has the
    /// file open cleared something, and could not rebuild the file. What this store marks and what it knows change
    /// together, while it has the writer.
    ///
    /// Where this store had marked one already, the mark does not say that another did too. Then it counts as asked for
    /// once more if anybody else has committed since the last rebuild.
    func takeOverTheMark(_ connection: Database) throws {
        let version = try Self.othersVersion(connection)
        guard try Self.owedCompaction(connection) == .cleared else { return }
        debt.withLock { debt in
            if debt.reason != .cleared || debt.isOvertaken(at: version) {
                debt.owe(.cleared)
            }
        }
    }

    // MARK: - Compacting

    /// Rebuilds the files and takes the mark back, if one is owed when the writer is free.
    ///
    /// Reads go on while the file is rebuilt: like any transaction it is written to the WAL, and only other writes
    /// wait. Then the WAL is emptied into the file, for which reads wait too. Whatever asked for a compaction between
    /// the two is still owed one, also where it was another that has the file open. A crash before the end leaves the
    /// mark, and one compaction too many.
    ///
    /// One for which the disk has too little room is not begun.
    ///
    /// When its task is cancelled while the copy is made that the file is rebuilt from, the rebuild stops within
    /// moments and stays owed. The writer's connection then keeps the rebuild's settings, so only a quit does that. A
    /// file that is already rebuilt is kept: its WAL is emptied although the task is cancelled.
    func compact(by rebuild: @escaping Rebuild, room: DiskRoom? = nil) async -> FlowCompaction {
        guard !isClosed else { return .failed(.notOpen) }
        let room = room ?? DiskRoom(at: url)
        do {
            let isOwed = try await pool.writeWithoutTransaction { [self] connection in
                guard debt.withLock({ $0.reason != nil }) else { return false }
                try takeOverTheMark(connection)
                // Another call may be between its two steps, or have failed at the second.
                if debt.withLock({ !$0.isRebuilt }) {
                    // Read first: what another commits before the rebuild has begun then costs one too many.
                    let version = try Self.othersVersion(connection)
                    try room.checkForRebuild(connection)
                    try rebuild(connection)
                    debt.withLock { $0.wasRebuilt(at: version) }
                }
                return true
            }
            guard isOwed else { return .notOwed }
            // The file is whole, and what is left takes a moment. In a cancelled task it would be refused, and the
            // next start would do all of it again.
            return try await Task { try await pool.alone(finishCompaction) }.value
        } catch {
            guard !Task.isCancelled else { return .owed }
            // The log may hold what was cleared, and as much of the rebuild as was written before it failed.
            await emptyLog()
            Self.log.error("Could not compact (code \(Self.resultCode(error), privacy: .public))")
            return .failed(Self.compactionFailure(error))
        }
    }

    /// Empties the WAL into a file that was rebuilt, and takes the mark back unless something has asked since, here or
    /// elsewhere. It runs on the writer's connection with no read of this database in progress.
    private func finishCompaction(_ connection: Database) throws -> FlowCompaction {
        guard try Self.truncateWAL(connection) else { return .failed(.busy) }
        debt.withLock { $0.logWasEmptied() }
        guard debt.withLock(\.isRebuilt) else { return .owed }
        try Self.takeBackMark(since: debt.withLock(\.version), connection) {
            try connection.execute(sql: StoreSQL.compactionDone)
        }
        let left = try Self.owedCompaction(connection)
        debt.withLock { $0.paid(but: left) }
        return left == nil ? .done : .owed
    }

    /// Empties the WAL into the file, so that no copy of what was cleared stays in it. Where it cannot be emptied, the
    /// compaction that is then owed does it.
    func emptyLog() async {
        do {
            _ = try await pool.alone(Self.truncateWAL)
        } catch {
            Self.log.error("Could not empty the log (code \(Self.resultCode(error), privacy: .public))")
        }
    }

    /// Runs a compaction that was still owed for what was cleared when Sight last stopped, before anything else has the
    /// database. One that cannot run leaves the mark, and does not keep the database from being used. One that is owed
    /// for age alone waits. When its task is cancelled the rebuild stops within moments. Where another that has the
    /// file open has written to it meanwhile, the mark stays too, and the store tries again.
    ///
    /// Nothing can be reading yet, so the writer's connection is alone without asking for it.
    static func compactAtStart(
        _ pool: DatabasePool,
        by rebuild: @escaping Rebuild,
        room: DiskRoom
    ) async -> FlowCompaction {
        do {
            return try await pool.writeWithoutTransaction { connection in
                switch try owedCompaction(connection) {
                case nil: return .notOwed
                case .aged: return .owed
                case .cleared: break
                }
                let version = try othersVersion(connection)
                do {
                    try room.checkForRebuild(connection)
                    try rebuild(connection)
                } catch {
                    _ = try? truncateWAL(connection)
                    throw error
                }
                guard try truncateWAL(connection) else { return .failed(.busy) }
                try takeBackMark(since: version, connection) {
                    try connection.execute(sql: StoreSQL.compactionDone)
                }
                return switch try owedCompaction(connection) {
                case nil: .done
                case .aged: .owed
                case .cleared: .failed(.busy)
                }
            }
        } catch {
            log.error("Could not compact at the start (code \(resultCode(error), privacy: .public))")
            return .failed(compactionFailure(error))
        }
    }

    /// Rebuilds the file from the rows it holds, so that once the WAL is emptied neither keeps a copy of anything
    /// deleted. It runs on the writer's connection, outside a transaction.
    ///
    /// The copy it is made from is as large as the database. It goes to a temporary file, not to memory as the store's
    /// sorts do, and few of its pages are held at a time (`StoreSQL.rebuildPragmas`). Where there is no room for it,
    /// this throws. Until the WAL is emptied, the file still has its old pages.
    static func rebuild(_ connection: Database) throws {
        defer { try? connection.execute(sql: StoreSQL.usualPragmas) }
        try connection.execute(sql: StoreSQL.rebuildPragmas)
        try connection.execute(sql: StoreSQL.vacuum)
    }

    /// Copies the WAL into the database and empties it, on the writer's connection with no read of this database in
    /// progress (`DatabasePool.alone(_:)`). Another process holding the file open can still keep it from completing; it
    /// is tried twice. Returns whether it completed.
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

    /// What a failed compaction means to the caller.
    static func compactionFailure(_ error: any Error) -> FlowCompactionFailure {
        guard !(error is NoRoom) else { return .noRoom }
        return switch ResultCode(rawValue: resultCode(error)) {
        case .SQLITE_FULL: .noRoom
        case .SQLITE_BUSY, .SQLITE_LOCKED: .busy
        default: .other
        }
    }
}
