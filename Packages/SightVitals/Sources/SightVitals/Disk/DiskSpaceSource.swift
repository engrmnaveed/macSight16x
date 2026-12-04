// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore

/// Reads the space on each mounted volume a person would recognize: total, free, available as Finder shows it, and
/// used.
///
/// Every read runs on a serial queue of the source's own, off the shared cooperative pool: reading a volume can
/// block, and the Finder figure costs several milliseconds of CPU per volume. Network volumes are listed but their
/// space is not read, so a server that stops answering cannot hold up the other volumes. What each figure means is on
/// `DiskSpaceMetrics`.
public struct DiskSpaceSource: MetricSource {
    /// Reads the volumes once, with their space or only their facts.
    typealias Reader = @Sendable (_ includingSpace: Bool) throws(SampleFailure) -> VolumeSnapshot

    /// The space source's identifier.
    public let id = DiskSpaceMetrics.source

    private let read: Reader
    private let queue = DispatchQueue(label: SightProduct.bundleIdentifierPrefix + ".vitals.disk-space", qos: .utility)

    /// Makes a source that reads this Mac's volumes.
    public init() {
        self.init(reader: { includingSpace throws(SampleFailure) in
            try VolumeReader.read(includingSpace: includingSpace)
        })
    }

    /// Makes a source that reads volumes through `reader`, for tests.
    init(reader: @escaping Reader) {
        read = reader
    }

    /// Every space metric, read on the space source's slower rule. Every Mac has a startup volume, so the source is
    /// always available.
    public func capabilities() -> SourceCapabilities {
        SourceCapabilities(coverage: DiskSpaceMetrics.coverage, rule: DiskSpaceMetrics.rule)
    }

    /// Reads the space on every local volume.
    public func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        let read = read
        return try await DiskSpaceReadings.readings(from: offPool { () throws(SampleFailure) in try read(true) })
    }

    /// The volumes mounted now, with what the system says about each. Reads no space, so it is cheap.
    public func volumes() async throws(SampleFailure) -> [DiskVolume] {
        let read = read
        return try await DiskSpaceReadings.volumes(from: offPool { () throws(SampleFailure) in try read(false) })
    }

    /// Runs a read on the source's queue and waits for it without holding a thread of the cooperative pool. Reads
    /// run one at a time, so a volume that stops answering holds up only reads of this source.
    private func offPool(
        _ work: @escaping @Sendable () throws(SampleFailure) -> VolumeSnapshot
    ) async throws(SampleFailure) -> VolumeSnapshot {
        let result: Result<VolumeSnapshot, SampleFailure> = await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: Result(catching: work))
            }
        }
        return try result.get()
    }
}
