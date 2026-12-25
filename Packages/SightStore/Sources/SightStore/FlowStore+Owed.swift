// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightFlows

/// Everything that is still owed for what was deleted, as one question and one thing to do (store.md §18).
///
/// Three things can be owed. The files are to be rebuilt without something that was cleared, which has a mark in the
/// file (§15.8). An answer that is gone is to be cleaned out of them, which has another (§16). Where a browser
/// connected is still to be cleared, which has none: only the store that is open knows of it, since every start clears
/// by the whole list again. An uninstall that keeps the record asks, since no start may follow it.
public extension FlowStore {
    /// Whether something that a person deleted, or that Sight may not keep, may still have to be cleared from the file.
    /// What only went by its age does not count.
    ///
    /// It is `false` only where the store knows that nothing is owed. So it is `true` before the browsers are named,
    /// once the database is closed, and where the marks cannot be read. Where it knows of something it answers at once.
    /// Otherwise it waits for the writer, and so for an erase that is already waiting for it. In a cancelled task it
    /// answers soon.
    func isClearingOwed() async -> Bool {
        guard !database.isClosed, !isKnownToOwe else { return true }
        do {
            return try await database.pool.write(within: WriterWait(nil, on: clock)) { [self] connection in
                try isKnownToOwe || ProgramAnswerStore.owes(connection)
            }
        } catch is CancellationError {
            return true
        } catch {
            let code = SightDatabase.resultCode(error)
            Self.log.error("Could not read whether a clearing is owed (code \(code, privacy: .public))")
            return true
        }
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

    /// Clears by the list, rebuilds the files and cleans up after the answers, each where it is owed. One that fails
    /// does not keep the others from being tried.
    func clearWhatIsOwed() async -> Bool {
        // First, since it owes a rebuild where it finds something.
        let isCleared = await clearByTheListAgain()
        let isRebuilt = await rebuildForWhatWasCleared()
        let answers = await ProgramAnswerStore.payDebt(of: database.pool, by: SightDatabase.truncateWAL)
        return isCleared && isRebuilt && (answers == .done || answers == .notOwed)
    }

    /// Clears where the browsers connected, if that is still to be done.
    func clearByTheListAgain() async -> Bool {
        guard memory.withLock({ $0.browsers != nil }) else { return false }
        guard let turn = farEnds.withLock({ $0.tryAgain() }) else { return true }
        return await (try? clearByTheList(turn)) != nil
    }

    /// Rebuilds the files if something that was cleared asks for it, and says whether they are without all that had
    /// asked by now.
    func rebuildForWhatWasCleared() async -> Bool {
        let (reason, asked) = database.debt.withLock { ($0.reason, $0.asked) }
        guard reason == .cleared else { return true }
        await compactIfOwed()
        return database.debt.withLock { $0.isPaid(for: asked) }
    }
}
