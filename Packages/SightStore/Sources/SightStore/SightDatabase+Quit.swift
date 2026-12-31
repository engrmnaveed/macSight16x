// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightFlows

/// The compactions that are being run, whichever store began them, and what one is still run for (store.md §15.8).
struct CompactionsUnderWay {
    /// Both reasons, until Sight is about to quit.
    var reasons: Set<CompactionReason> = [.cleared, .aged]
    var paused = false
    var tasks: [UUID: Task<FlowCompaction, Never>] = [:]
}

/// What a quit does with the compactions of the database's files. It is told to the database, since either store may
/// have begun one.
extension SightDatabase {
    /// Why a compaction is owed that is not left to the next time Sight runs, or `nil`.
    var compactionToRun: CompactionReason? {
        let reasons = compactions.withLock(\.reasons)
        return debt.withLock(\.reason).flatMap { reasons.contains($0) ? $0 : nil }
    }

    /// Rebuilds the files if that is still owed when the writer is free (`compact(by:room:)`), and is not left to the
    /// next start.
    ///
    /// It runs to its end though the caller is cancelled: the tables are clear, and only this clears the files. Only a
    /// quit gives it up, and it then stays owed.
    func compactUnlessQuitting(by rebuild: @escaping Rebuild, room: DiskRoom? = nil) async -> FlowCompaction {
        guard let reason = debt.withLock(\.reason) else { return .notOwed }
        let number = UUID()
        let begun = compactions.withLock { compactions -> Task<FlowCompaction, Never>? in
            guard !compactions.paused, compactions.reasons.contains(reason) else { return nil }
            let work = Task { await compact(by: rebuild, room: room) }
            compactions.tasks[number] = work
            return work
        }
        guard let begun else { return .owed }
        defer { compactions.withLock { $0.tasks[number] = nil } }
        return await begun.value
    }

    /// Sight is about to quit. From then on a compaction is run only for what was cleared, and only if `rebuilding`.
    /// Any other that is under way is given up and stays owed, whichever store began it, unless it is already being
    /// written back (`compact(by:room:)`).
    func prepareToQuit(rebuilding: Bool) {
        compactions.withLock { $0.reasons = rebuilding ? [.cleared] : [] }
        guard compactionToRun == nil else { return }
        for work in compactions.withLock(\.tasks).values {
            work.cancel()
        }
    }
}
