// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightFlows

/// Rebuilding the database's files so that they keep no copy of a far end that was cleared (store.md §15.8).
///
/// SQLite leaves old copies of rows it moved in the unused part of a page, where overwriting what is deleted does not
/// reach. Only rebuilding the file clears them. A scrub that cleared something does it at once. A revision that cleared
/// one connection owes it: that is done once for all the revisions of an interval, or at an orderly quit.
extension FlowStore {
    /// How long after a revision cleared a far end the files are rebuilt, and how long after a compaction that could
    /// not run it is tried again. So a copy the revision left stays no longer while Sight runs, and no two compactions
    /// that revisions asked for come closer together.
    static let compactionInterval = Duration.seconds(600)

    /// Whether the files may still hold a copy of a far end that was cleared, or why they could not be rebuilt.
    public var compaction: FlowCompaction {
        guard memory.withLock({ $0.owesCompaction }) else { return .notOwed }
        return compactionFailure.map(FlowCompaction.failed) ?? .owed
    }

    /// Rebuilds the files now if that is owed, as at an orderly quit.
    @discardableResult
    public func compactIfOwed() async -> FlowCompaction {
        guard memory.withLock({ $0.owesCompaction }) else { return .notOwed }
        return await compact()
    }

    /// Rebuilds the files if it is still owed when the writer is free, and tries again later if they could not be.
    func compact() async -> FlowCompaction {
        let outcome = await rebuildFiles()
        if case let .failed(failure) = outcome {
            compactionFailure = failure
        } else {
            compactionFailure = nil
        }
        // What it waited for is done, or is tried again a whole interval from now.
        compactionTimer?.cancel()
        compactionTimer = nil
        startTimerIfOwed()
        return outcome
    }

    private func rebuildFiles() async -> FlowCompaction {
        guard !database.isClosed else { return .failed(.notOpen) }
        do {
            return try await database.pool.barrierWriteWithoutTransaction { [self] connection in
                guard memory.withLock({ $0.owesCompaction }) else { return .notOwed }
                guard try rebuild(connection) else { return .failed(.busy) }
                memory.withLock { $0.owesCompaction = false }
                return .done
            }
        } catch {
            Self.log.error("Could not compact (code \(SightDatabase.resultCode(error), privacy: .public))")
            return .failed(Self.compactionFailure(error))
        }
    }

    /// Says that a compaction is owed because the log could not be emptied.
    func owe(after failure: FlowCompactionFailure) {
        memory.withLock { $0.owesCompaction = true }
        compactionFailure = failure
        startTimerIfOwed()
    }

    /// Empties the database's log into its file, so that no copy of what was cleared stays in it. Returns why it could
    /// not.
    func emptyLog() async -> FlowCompactionFailure? {
        do {
            let isEmpty = try await database.pool.barrierWriteWithoutTransaction(SightDatabase.truncateWAL)
            return isEmpty ? nil : .busy
        } catch {
            Self.log.error("Could not empty the log (code \(SightDatabase.resultCode(error), privacy: .public))")
            return Self.compactionFailure(error)
        }
    }

    /// Starts waiting for the time an owed compaction is due, unless it is being waited for.
    func startTimerIfOwed() {
        guard compactionTimer == nil, !database.isClosed, memory.withLock({ $0.owesCompaction }) else { return }
        compactionTimer = Task { [weak self, clock] in
            guard await (try? clock.sleep(for: Self.compactionInterval)) != nil else { return }
            await self?.compactWhenDue()
        }
    }

    private func compactWhenDue() async {
        // The timer has done its work: nothing may cancel the compaction it started.
        compactionTimer = nil
        _ = await compact()
    }

    /// What a failed compaction means to the caller.
    static func compactionFailure(_ error: any Error) -> FlowCompactionFailure {
        switch ResultCode(rawValue: SightDatabase.resultCode(error)) {
        case .SQLITE_FULL: .noRoom
        case .SQLITE_BUSY, .SQLITE_LOCKED: .busy
        default: .other
        }
    }
}
