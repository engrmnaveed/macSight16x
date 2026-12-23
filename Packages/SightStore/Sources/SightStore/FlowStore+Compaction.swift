// SPDX-License-Identifier: Apache-2.0

import SightFlows

/// When the database's files are rebuilt so that they keep no copy of what was deleted (store.md §15.8). How is
/// `SightDatabase`'s.
///
/// SQLite leaves old copies of rows it moved in the unused part of a page, where overwriting what is deleted does not
/// reach. Only rebuilding the file clears them. A scrub or an erase does it at once. A revision that cleared one
/// connection owes it: that is done once for all the revisions of an interval, or at an orderly quit. One still owed
/// when Sight stops in any other way is done when the database is next opened. What goes by its age owes it once in
/// thirty days (`FlowRetention.compactionDays`), and neither a quit nor a start waits for that.
extension FlowStore {
    /// How long after something asked for a compaction the files are rebuilt. So a copy that a revision left stays no
    /// longer while Sight runs, and no two compactions that revisions asked for come closer together. After one that
    /// could not run the wait grows (`CompactionWait`).
    static let compactionInterval = Duration.seconds(600)

    /// Whether the files may still hold a copy of something that was deleted, or why they could not be rebuilt.
    public var compaction: FlowCompaction {
        guard database.debt.withLock(\.reason) != nil else { return .notOwed }
        return compactionWait.failure.map(FlowCompaction.failed) ?? .owed
    }

    /// Rebuilds the files now if that is owed for something that was cleared, as at an orderly quit. One that is owed
    /// for age alone stays owed.
    @discardableResult
    public func compactIfOwed() async -> FlowCompaction {
        guard database.debt.withLock(\.reason) == .cleared else { return compaction }
        return await compact()
    }

    /// Sight is about to quit. A compaction for age alone that is under way is given up and stays owed, so that the
    /// last writes need not wait for it, and none is begun.
    public func prepareToQuit() {
        isQuitting = true
        guard database.debt.withLock(\.reason) == .aged else { return }
        compactionTimer?.cancel()
        compactionTimer = nil
        compactionUnderWay?.cancel()
    }

    /// Rebuilds the files if it is still owed when the writer is free, and tries again later if they could not be.
    ///
    /// It runs to its end though the caller is cancelled: the tables are clear, and only this clears the files.
    func compact() async -> FlowCompaction {
        let work = Task { [database, rebuild, room] in await database.compact(by: rebuild, room: room) }
        compactionUnderWay = work
        let outcome = await work.value
        if case let .failed(failure) = outcome {
            compactionWait.failed(failure, owedFor: database.debt.withLock(\.reason))
        } else {
            compactionWait = CompactionWait()
        }
        // What it waited for is done, or is tried again a whole wait from now.
        compactionTimer?.cancel()
        compactionTimer = nil
        startTimerIfOwed()
        return outcome
    }

    /// What follows a transaction that cleared something and is not compacted for at once: the compaction it owes is
    /// waited for, and the log keeps none of what was cleared.
    func followClearing() async {
        startTimerIfOwed()
        await database.emptyLog()
    }

    /// Starts waiting for the time an owed compaction is due, unless it is being waited for and is due no later.
    func startTimerIfOwed() {
        guard !database.isClosed, let reason = compactionToRun else { return }
        let wait = compactionWait.next(for: reason)
        // Something was cleared while one owed for age waits for a day.
        guard compactionTimer == nil || wait < compactionTimerWait else { return }
        compactionTimer?.cancel()
        compactionTimerWait = wait
        compactionTimer = Task { [weak self, clock] in
            guard await (try? clock.sleep(for: wait)) != nil else { return }
            await self?.compactWhenDue()
        }
    }

    private func compactWhenDue() async {
        guard !Task.isCancelled else { return }
        compactionTimer = nil
        guard compactionToRun != nil else { return }
        _ = await compact()
    }

    /// Why one is owed that is not left to the next time Sight runs, or `nil`.
    private var compactionToRun: CompactionReason? {
        let reason = database.debt.withLock(\.reason)
        return reason == .aged && isQuitting ? nil : reason
    }
}
