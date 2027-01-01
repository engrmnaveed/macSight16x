// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Reads how fast each drive reads and writes, and the whole Mac's total, from the block storage statistics in the
/// I/O registry.
///
/// Rates are per drive, not per volume: the volumes of an APFS container share one drive. What each figure means is
/// on `DiskIOMetrics`.
public actor DiskIOSource: MetricSource {
    /// Reads the drives once.
    typealias Reader = @Sendable () throws(SampleFailure) -> DriveSnapshot

    /// The disk activity source's identifier.
    public nonisolated let id = DiskIOMetrics.source

    private let read: Reader
    private var previous: DriveSnapshot?
    /// The drives the last read listed, as facts, to say when they change.
    private var factsSeen: DiskIOFacts?
    private var requests: SourceRequests?

    /// Makes a source that reads this Mac's drives.
    public init() {
        self.init(reader: { () throws(SampleFailure) in try DriveReader.read() })
    }

    /// Makes a source that reads drives through `reader`, for tests.
    init(reader: @escaping Reader) {
        read = reader
    }

    /// Every disk activity metric, read on the standard rule. Unavailable only when a read finds no drive with media.
    ///
    /// A read that fails is passing (the list of drives changed while it was walked, or the registry was busy), so the
    /// source stays available and the sampler's next read tries again: the sampler never reads an unavailable source
    /// again by itself.
    public func capabilities() -> SourceCapabilities {
        let available = SourceCapabilities(coverage: DiskIOMetrics.coverage)
        do {
            return try read().drives.isEmpty ? .unavailable(.hardwareAbsent) : available
        } catch let .unavailable(reason) {
            return .unavailable(reason)
        } catch {
            return available
        }
    }

    /// Keeps the way to say that the source's facts changed. What the reads saw is kept from one run to the next,
    /// not cleared here: the source's first read notes what it saw, and every read after it, in this run or a later
    /// one, says the facts changed when they differ from what the read before it saw.
    public func connect(_ requests: SourceRequests) async {
        self.requests = requests
    }

    /// Reads every drive's counters, and the rates since the previous read when nothing came between.
    public func sample(context: SampleContext) throws(SampleFailure) -> MetricReadings {
        let current = try read()
        defer { previous = current }
        // A drive attached or detached changes the facts. The order of the list does not.
        let facts = DiskIOFacts(drives: DiskIOReadings.drives(in: current))
        if let seen = factsSeen, seen != facts {
            requests?.factsChanged()
        }
        factsSeen = facts
        return DiskIOReadings.readings(previous: previous, current: current, elapsed: context.continuousElapsed)
    }

    /// The drives, as facts for the sampler to keep.
    public func readFacts() async throws(SampleFailure) -> (any VitalsFacts)? {
        try DiskIOFacts(drives: drives())
    }

    /// The drives on this Mac now, with what their drivers say about each.
    public func drives() throws(SampleFailure) -> [DiskDrive] {
        try DiskIOReadings.drives(in: read())
    }

    public func discardAnswer() async {
        previous = nil
    }
}
