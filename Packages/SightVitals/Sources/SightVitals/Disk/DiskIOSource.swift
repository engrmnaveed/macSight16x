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

    /// Makes a source that reads this Mac's drives.
    public init() {
        self.init(reader: { () throws(SampleFailure) in try DriveReader.read() })
    }

    /// Makes a source that reads drives through `reader`, for tests.
    init(reader: @escaping Reader) {
        read = reader
    }

    /// Every disk activity metric, read on the standard rule. Unavailable when the registry cannot be read, or holds
    /// no drive with media.
    public func capabilities() -> SourceCapabilities {
        do {
            let snapshot = try read()
            return snapshot.drives.isEmpty
                ? .unavailable(.hardwareAbsent)
                : SourceCapabilities(coverage: DiskIOMetrics.coverage)
        } catch {
            return .unavailable(.interfaceMissing)
        }
    }

    /// Reads every drive's counters, and the rates since the previous read when nothing came between.
    public func sample(context: SampleContext) throws(SampleFailure) -> MetricReadings {
        let current = try read()
        defer { previous = current }
        return DiskIOReadings.readings(previous: previous, current: current, elapsed: context.continuousElapsed)
    }

    /// The drives on this Mac now, with what their drivers say about each.
    public func drives() throws(SampleFailure) -> [DiskDrive] {
        try DiskIOReadings.drives(in: read())
    }
}
