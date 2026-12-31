// SPDX-License-Identifier: Apache-2.0

/// Why the store did not take what the pipeline handed it.
public enum FlowSinkError: Error, Sendable, Hashable {
    /// The store is not open, or was closed.
    case notOpen
    /// The write failed, as on a full disk, or what a start asks for could not be read. Nothing of a batch was written;
    /// the pipeline tries again later, and its fall-behind path applies meanwhile.
    case writeFailed
    /// The store refused a change its tables cannot hold, such as an update of a connection it has no open row for, or
    /// a browser's far end. Nothing of the batch was written, and the same batch is refused again.
    case refused
    /// The store has yet to clear by a valid list. The pipeline names it again before retrying the write.
    case browsersNotNamed
}

/// Where the pipeline writes: the store implements it (`FlowStore`, store.md §15.7), and tests fake it.
///
/// The store mints every identifier: an `ActorID` for an actor's key, a `SessionID` for a session's root. A session
/// comes with its facts (`FlowBatch.sessions`), or is made from the first connection that names it, its project and
/// host then not reported until its facts come. One that is not to be kept (`FlowBatch.sessionsNotKept`) leaves nothing
/// but what a connection made in it says of it.
///
/// `FlowBatch.signatures` completes existing process rows after the changes in that batch. Only a matching
/// program learns a missing signature. The sink clears places the current list now rules out, and leaves out
/// the connection's place if its process row names another program. A sink that keeps nothing ignores these.
public protocol FlowSink: Sendable {
    /// The current change, if batches are held.
    var hold: FlowHold? { get }
    /// Whether the pipeline may give recent destinations from memory.
    var givesFarEnds: Bool { get }

    /// Reopens only for the current change and the list that cleared both the store and the queue.
    func resume(_ clearance: FlowClearance) -> Bool

    /// Like `write`, distinguishing a held batch (false) from a failure of the write itself.
    func submit(_ batch: FlowBatch) async throws(FlowSinkError) -> Bool

    /// Records only evidence of loss, with no progress or other rows.
    func writeLosses(_ gaps: [FlowGap]) async throws(FlowSinkError)

    /// At a stop during a hold, complete programs already stored so the next start can find them. No new rows
    /// or places and no run progress. A sink without a hold or without stored rows has nothing to do.
    func writeSignaturesAtStop(_ signatures: [FlowSignature]) async throws(FlowSinkError)

    /// What the store holds with no end, for a start to end.
    func leftOpen() async throws(FlowSinkError) -> FlowLeftovers

    /// Records a run the pipeline has begun reading, and returns the identifier the store minted for it.
    func openRun(_ run: FlowRun) async throws(FlowSinkError) -> FlowRunID

    /// Writes one batch in one transaction, all or nothing.
    func write(_ batch: FlowBatch) async throws(FlowSinkError)

    /// Names every browser whose far ends are not kept, and clears what was stored of where each connected, under its
    /// own actor or, by its program, under another's. Each call gives the whole list, and may be made again. Until it
    /// succeeds the store takes no run and no batch (`FlowSinkError.browsersNotNamed`).
    ///
    /// The store may clear more of them later, as signatures become known. A later record of a connection it cleared
    /// may still carry the far end: the store takes the rest of it and leaves the far end out.
    @discardableResult
    func scrubFarEnds(of browsers: BrowserList) async throws(FlowSinkError) -> FlowScrubResult

    /// Whether the store's files may still hold a copy of something it deleted, or why they could not be rebuilt
    /// without it.
    var compaction: FlowCompaction { get async }

    /// Says that Sight is about to quit, before its last writes. From then on the store rebuilds its files only for
    /// something it cleared, and only if `rebuilding`. Any other rebuild is given up, one that is under way too, and
    /// stays owed. But the store may be past the point where it can stop one, and the last writes then wait for it.
    func prepareToQuit(rebuilding: Bool) async

    /// Rebuilds the store's files now if that is owed for something it cleared, as when Sight is removed. Otherwise the
    /// store does it by itself, some minutes after the revision that made it owed. One that is owed only because old
    /// rows were deleted waits for the next time Sight runs, and the answer is then `.owed`.
    @discardableResult
    func compactIfOwed() async -> FlowCompaction
}

/// A sink that only models writes in memory, as in the traffic lab, has no hold.
public extension FlowSink {
    func writeSignaturesAtStop(_: [FlowSignature]) async throws(FlowSinkError) {}

    /// A sink without a hold has none to release.
    func resume(_: FlowClearance) -> Bool {
        false
    }

    /// A sink without a hold takes every batch through its ordinary writer.
    func submit(_ batch: FlowBatch) async throws(FlowSinkError) -> Bool {
        try await write(batch)
        return true
    }

    /// A sink without a hold takes losses only as part of a batch.
    func writeLosses(_: [FlowGap]) async throws(FlowSinkError) {
        throw .refused
    }
}

/// One change of the lists, distinct even from another that names the very same browsers.
public final class FlowHold: Sendable {
    /// Makes a fresh identity for a change when the sink closes.
    public init() {}
}

/// Only the pipeline can give this, after it has rewritten what waited.
public struct FlowClearance: Sendable {
    /// The change whose final clearing finished.
    public let hold: FlowHold
    /// The exact list used to clear the file and review the queue.
    public let browsers: BrowserList
}
