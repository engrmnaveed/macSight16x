// SPDX-License-Identifier: Apache-2.0

/// Why the store did not take what the pipeline handed it.
public enum FlowSinkError: Error, Sendable, Hashable {
    /// The store is not open, or was closed.
    case notOpen
    /// The write failed, as on a full disk. Nothing of the batch was written; the pipeline's fall-behind path applies.
    case writeFailed
    /// The store refused a change its tables cannot hold, such as an update of a connection it has no open row for.
    /// Nothing of the batch was written.
    case refused
}

/// Where the pipeline writes: the store implements it (M2-07's store pieces), and tests fake it.
///
/// It may change when the store's writes are planned in full. What it does not hold yet: session rows, which the
/// pipeline reads from the session events and the store mints `SessionID`s for (the lead's rulings on M2-07).
public protocol FlowSink: Sendable {
    /// Records a run the pipeline has begun reading, and returns the identifier the store minted for it.
    func openRun(_ run: FlowRun) async throws(FlowSinkError) -> FlowRunID

    /// Writes one batch in one transaction, all or nothing.
    func write(_ batch: FlowBatch) async throws(FlowSinkError)
}
