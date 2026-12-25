// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightFlows

/// Everything that is still owed for what was deleted, as one question and one thing to do (store.md §18).
///
/// Three things can be owed. The files are to be rebuilt without something that was cleared, which has a mark in the
/// file (§15.8). An answer that is gone is to be cleaned out of them, which has another (§16). Where a browser
/// connected is still to be cleared, which has none: the store that is open knows of a clearing that is under way or
/// failed, and what nobody has found yet is looked for, as every start and every day do. An uninstall that keeps the
/// record asks, since neither may follow it.
public extension FlowStore {
    /// Whether something that a person deleted, or that Sight may not keep, may still have to be cleared from the file.
    /// What only went by its age does not count.
    ///
    /// It is `false` only where the store has looked and found nothing. So it is `true` before the browsers are named,
    /// once the database is closed, and where it cannot look. Where it knows of something it answers at once. Otherwise
    /// it waits for the writer, and so for an erase that is already waiting for it. Then it reads the programs that are
    /// stored, which can take seconds with a long history. In a cancelled task it answers soon.
    ///
    /// An erase that was called for and has not come to the writer yet has deleted nothing, and is not counted: ask
    /// once every erase is over.
    func isClearingOwed() async -> Bool {
        guard !database.isClosed, !isKnownToOwe, await !isMarkedAsOwed() else { return true }
        // After the writer was free, so that it sees what was waiting for it.
        let isFound = await (try? isAnythingFound()) ?? true
        return isFound || isKnownToOwe
    }

    /// Clears everything that `isClearingOwed()` counts, and says whether that is done. What comes to be owed meanwhile
    /// is not part of it, as where a connection turns out to be a browser's just then.
    ///
    /// Before the browsers are named it does what it can and answers `false`.
    ///
    /// In a cancelled task it answers `false` soon. What it had begun goes on without it, as it would for any other
    /// caller, and what does not get done stays owed. Only a quit gives a rebuild up (`prepareToQuit(rebuilding:)`).
    /// After one that asks for no rebuild this begins none either.
    func finishClearing() async -> Bool {
        let (answers, answer) = AsyncStream<Bool>.makeStream()
        Task {
            await answer.yield(clearWhatIsOwed())
            answer.finish()
        }
        // In a cancelled task it ends with no answer.
        for await isDone in answers {
            return isDone
        }
        return false
    }
}

private extension FlowStore {
    /// Whether something is owed that the open store knows of without looking in the file.
    nonisolated var isKnownToOwe: Bool {
        clearing != nil || database.debt.withLock(\.reason) == .cleared
    }

    /// Whether the store knows of something once it has the writer, or a mark in the file says so. It is `true` where
    /// the marks cannot be read, and in a cancelled task.
    func isMarkedAsOwed() async -> Bool {
        do {
            return try await database.pool.write(within: WriterWait(nil, on: clock)) { [self] connection in
                try isKnownToOwe
                    || SightDatabase.owedCompaction(connection) == .cleared
                    || ProgramAnswerStore.owes(connection)
            }
        } catch is CancellationError {
            return true
        } catch {
            let code = SightDatabase.resultCode(error)
            Self.log.error("Could not read whether a clearing is owed (code \(code, privacy: .public))")
            return true
        }
    }

    /// Clears where the browsers connected, rebuilds the files and cleans up after the answers, each where it is owed.
    /// One that fails does not keep the others from being tried.
    func clearWhatIsOwed() async -> Bool {
        // First, since it owes a rebuild where it finds something.
        let isCleared = await clearWhereBrowsersConnected()
        let isRebuilt = await rebuildForWhatWasCleared()
        let answers = await ProgramAnswerStore.payDebt(of: database.pool, by: SightDatabase.truncateWAL)
        return isCleared && isRebuilt && (answers == .done || answers == .notOwed)
    }

    /// Does the clearing that is under way or failed once more, by the whole list. Where there is none it looks for
    /// what the daily search would find, and clears that.
    func clearWhereBrowsersConnected() async -> Bool {
        guard memory.withLock({ $0.browsers != nil }) else { return false }
        if let turn = farEnds.withLock({ $0.tryAgain() }) {
            return await (try? clearByTheList(turn)) != nil
        }
        var transactions = Self.transactionsPerRun
        do {
            _ = try await clearPrograms(within: &transactions)
            return true
        } catch {
            // The reads may be shut now though the day's search is done, so the daily work tries again soon.
            jobs.clearing = FlowClearingSchedule()
            return false
        }
    }

    /// Rebuilds the files if something that was cleared asks for it, and says whether they are without all that had
    /// asked by now.
    func rebuildForWhatWasCleared() async -> Bool {
        do {
            try await database.pool.write { [self] in try takeOverTheMark($0) }
        } catch {
            let code = SightDatabase.resultCode(error)
            Self.log.error("Could not read whether a rebuild is owed (code \(code, privacy: .public))")
            return false
        }
        let (reason, asked) = database.debt.withLock { ($0.reason, $0.asked) }
        guard reason == .cleared else { return true }
        await compactIfOwed()
        return database.debt.withLock { $0.isPaid(for: asked) }
    }

    /// Owes the rebuild that the file's mark asks for, where this store does not know of it: another that has the file
    /// open cleared something, and could not rebuild. What this store marks and what it knows change together, while it
    /// has the writer.
    nonisolated func takeOverTheMark(_ connection: Database) throws {
        guard try SightDatabase.owedCompaction(connection) == .cleared else { return }
        database.debt.withLock { debt in
            if debt.reason != .cleared {
                debt.owe(.cleared)
            }
        }
    }
}
