// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightCore
import SightFlows

/// Leaving nothing behind of an answer that is gone (store.md §16).
///
/// A row that is deleted can leave a copy of itself in the unused part of a page, and in the database's log. So a
/// take-back, a changed answer and an erase owe a clean-up, and say so in the same transaction, by a row in a table of
/// its own. The row goes once neither the file nor its log can hold a copy. Whatever happens in between, a crash
/// included, it is there. The live owner tries again each minute, as do the next write of an answer and the next
/// opening while the mark remains.
///
/// It is not the mark of §15.8, which asks for the whole file to be rebuilt and is taken back by whoever rebuilds it.
/// The answers are few, so writing their one table again is enough. That works only with `secure_delete` on for the
/// writer, as `StoreSQL.connectionPragmas` sets it: it is what overwrites the pages the table had.
extension ProgramAnswerStore {
    /// Copies the database's log into its file and empties it, and says whether it could (`SightDatabase.truncateWAL`).
    typealias EmptyLog = @Sendable (Database) throws -> Bool

    /// Marks the clean-up as owed if the statement before it deleted anything, inside that statement's transaction.
    static func oweForWhatIsGone(_ connection: Database) throws {
        guard connection.changesCount > 0 else { return }
        try connection.execute(sql: StoreSQL.answersDebtOwed)
    }

    /// Whether the clean-up is marked as owed.
    static func owes(_ connection: Database) throws -> Bool {
        try Bool.fetchOne(connection, sql: StoreSQL.answersDebt) ?? false
    }

    /// Pays what is owed, if anything is: writes the table again, empties the log, and only then takes the mark away.
    /// What fails leaves the mark, and is said in Sight's log.
    ///
    /// It runs in a task of its own, since in a cancelled one the database refuses every further statement, and a
    /// take-back whose caller is gone is still cleaned up after.
    static func payDebt(of pool: DatabasePool, by emptyLog: @escaping EmptyLog) async -> FlowCompaction {
        await Task {
            do {
                return try await pool.alone { try pay($0, by: emptyLog) }
            } catch {
                let code = SightDatabase.resultCode(error)
                log.error("Could not clean up after an answer (code \(code, privacy: .public))")
                return .failed(SightDatabase.compactionFailure(error))
            }
        }.value
    }

    /// The payment, on the writer's connection with no read of this database in progress. The mark stays where another
    /// that has the file open has written to it since: an answer of its own may be gone too.
    private static func pay(_ connection: Database, by emptyLog: EmptyLog) throws -> FlowCompaction {
        let version = try SightDatabase.othersVersion(connection)
        guard try owes(connection) else { return .notOwed }
        try connection.inTransaction(.immediate) {
            try connection.execute(sql: StoreSQL.answersRewrite)
            return .commit
        }
        if try emptyLog(connection) {
            try SightDatabase.takeBackMark(since: version, connection) {
                try connection.execute(sql: StoreSQL.answersDebtPaid)
            }
        }
        guard try !owes(connection) else {
            log.error("The database is in use elsewhere, so a copy of an answer that is gone may still be in its files")
            return .failed(.busy)
        }
        return .done
    }
}
