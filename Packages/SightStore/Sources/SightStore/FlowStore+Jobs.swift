// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightFlows

/// The jobs that keep the flow tables: the roll-ups (store.md §15.10). Each step is one transaction, which leaves
/// nothing when it is cut off, and what is left to do is found in the tables themselves. So a quit, a crash or a full
/// disk costs no more than the step it met, and the next run goes on from there.
public extension FlowStore {
    /// The most transactions one call makes. The pipeline's batches go in between them, and what is left waits for the
    /// next call.
    internal static let transactionsPerRun = 10

    /// Does the work that is due at a store time. The app calls it once a minute, whether or not anything is watched,
    /// but not while store time may still be corrected after a start.
    ///
    /// When a step fails, the call says so, and the calls of the next ten minutes do nothing. When its task is
    /// cancelled it stops: between two steps without an error, and in one as if that step had failed.
    func runJobs(at time: Date) async throws(FlowSinkError) {
        guard jobs.isRollUpDue(at: time) else { return }
        jobs.isRunning = true
        defer { jobs.isRunning = false }
        var progress = FlowRollUps.Progress()
        do {
            for _ in 0 ..< Self.transactionsPerRun where !Task.isCancelled {
                progress = try await rollUp(after: progress)
                if progress.isAll {
                    jobs.rolledUp(at: time)
                    return
                }
            }
        } catch {
            jobs.failed(at: time)
            throw error
        }
    }

    /// Brings the roll-ups one step nearer to the connections, after the steps this call has already made.
    private func rollUp(after progress: FlowRollUps.Progress) async throws(FlowSinkError) -> FlowRollUps.Progress {
        try await transaction("make the roll-ups") { [classifier] connection in
            var rollUps = try FlowRollUps(connection, classifier: classifier)
            return try rollUps.step(after: progress)
        }
    }
}
