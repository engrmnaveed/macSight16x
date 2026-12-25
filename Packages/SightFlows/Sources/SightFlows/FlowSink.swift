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
    /// The store was not yet told which browsers there are (`FlowSink.scrubFarEnds`), so it takes nothing: it could not
    /// tell a browser's far end from another's. Nothing was written, and the same write is taken once it knows them.
    case browsersNotNamed
}

/// Where the pipeline writes: the store implements it (`FlowStore`, store.md §15.7), and tests fake it.
///
/// The store mints every identifier: an `ActorID` for an actor's key, a `SessionID` for a session's root. A session
/// comes with its facts (`FlowBatch.sessions`), or is made from the first connection that names it, its project and
/// host then not reported until its facts come. One that is not to be kept (`FlowBatch.sessionsNotKept`) leaves nothing
/// but what a connection made in it says of it.
public protocol FlowSink: Sendable {
    /// What the store holds with no end, for a start to end.
    func leftOpen() async throws(FlowSinkError) -> FlowLeftovers

    /// Records a run the pipeline has begun reading, and returns the identifier the store minted for it.
    func openRun(_ run: FlowRun) async throws(FlowSinkError) -> FlowRunID

    /// Writes one batch in one transaction, all or nothing.
    func write(_ batch: FlowBatch) async throws(FlowSinkError)

    /// Names every browser whose far ends are not kept, and clears what was stored of where each connected, under its
    /// own actor or, by its program, under another's. From then on a new far end of a listed actor is refused, even if
    /// the clearing failed. Each call gives the whole list, and may be made again. Before the first one a store takes
    /// no run and no batch (`FlowSinkError.browsersNotNamed`).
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
