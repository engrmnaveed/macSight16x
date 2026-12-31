// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightFlows

/// The jobs that keep the flow tables: the roll-ups (store.md §15.10), and once a day what deletes what is past its
/// time (§15.11). Each step is one transaction, which leaves nothing when it is cut off, and what is left to do is
/// found in the tables themselves. So a quit, a crash or a full disk costs no more than the step it met, and the next
/// run goes on from there.
public extension FlowStore {
    /// The most transactions one call makes. The pipeline's batches go in between them, and what is left waits for the
    /// next call.
    internal static let transactionsPerRun = 10

    /// Does the work that is due at a store time (`SightDatabase.storeTime`). The app calls it once a minute, whether
    /// or not anything is watched. While store time may still be corrected after a start it does nothing: what is
    /// stored may still move, and must not have been counted or deleted by its age before. Before the first pull since
    /// the start there is no store time to wait for, so the app calls this only after one.
    ///
    /// When a step fails, the call says so, and the calls of the next ten minutes do nothing. When its task is
    /// cancelled it stops: between two steps without an error, and in one as if that step had failed. Only a clearing
    /// of what browsers' programs left holds nothing else back when it fails: the call does the rest first, and that
    /// clearing alone is tried again later.
    func runJobs(at time: Date) async throws(FlowSinkError) {
        guard database.farEnds.withLock(\.hasCleared), database.storeTime?.isSettled ?? true,
              jobs.mayRun(at: time), !Task.isCancelled else { return }
        let isRollUpDue = jobs.isRollUpDue(at: time)
        jobs.isRunning = true
        defer { jobs.isRunning = false }
        var transactions = Self.transactionsPerRun
        let clearingFailure = await clearProgramsIfDue(at: time, within: &transactions)
        do {
            try await keepTables(at: time, isRollUpDue: isRollUpDue, within: &transactions)
        } catch {
            jobs.failed(at: time)
            throw error
        }
        if let clearingFailure {
            throw clearingFailure
        }
    }

    /// Makes the roll-ups and the day's deletions, as far as they are due and the call has transactions left.
    private func keepTables(
        at time: Date,
        isRollUpDue: Bool,
        within transactions: inout Int
    ) async throws(FlowSinkError) {
        let isRetentionDue = try await isRetentionDue(at: time)
        guard isRetentionDue || isRollUpDue else { return }
        // Nothing is deleted in a call that has not counted everything first.
        guard try await rollUp(at: time, within: &transactions), isRetentionDue else { return }
        try await retain(at: time, within: &transactions)
    }

    /// Looks for what browsers' programs left under other actors and in agents' sessions, if that is due, and clears it
    /// (store.md §15.8). It comes before anything else, so that no failure of the rest holds it back. Returns why it
    /// failed, if it did.
    private func clearProgramsIfDue(at time: Date, within transactions: inout Int) async -> FlowSinkError? {
        // While a list is still to be cleared by, or none was named, there is nothing to look for yet.
        guard jobs.clearing.isDue(at: time), database.farEnds.withLock({ !$0.isListOwed && $0.hold == nil })
        else { return nil }
        do {
            if let cleared = try await clearPrograms(within: &transactions), cleared.isAnything {
                await followClearing()
            }
            jobs.clearing.done(at: time)
            return nil
        } catch {
            jobs.clearing.failed(at: time)
            return error
        }
    }

    /// Makes the roll-ups, for as many transactions as the call has left. Returns whether they are up to date.
    private func rollUp(at time: Date, within transactions: inout Int) async throws(FlowSinkError) -> Bool {
        var progress = FlowRollUps.Progress()
        while transactions > 0, !Task.isCancelled {
            progress = try await rollUp(after: progress)
            transactions -= 1
            if progress.isAll {
                jobs.rolledUp(at: time)
                return true
            }
        }
        return false
    }

    /// Brings the roll-ups one step nearer to the connections, after the steps this call has already made.
    private func rollUp(after progress: FlowRollUps.Progress) async throws(FlowSinkError) -> FlowRollUps.Progress {
        try await transaction("make the roll-ups") { [classifier] connection in
            var rollUps = try FlowRollUps(connection, classifier: classifier)
            return try rollUps.step(after: progress)
        }
    }
}
