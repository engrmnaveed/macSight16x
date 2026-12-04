// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Reads the space on each mounted volume a person would recognize: total, free, available as Finder shows it, and
/// used.
///
/// Every read runs off the shared cooperative pool, one at a time (`OffPoolReader`): reading a volume can block, and
/// the Finder figure costs several milliseconds of CPU per volume. A volume that is not local is listed but never
/// touched, so a network server that stops answering cannot hold up the others. While a read is stuck, every other
/// read and every request for volumes fails at once. What each figure means is on `DiskSpaceMetrics`.
public actor DiskSpaceSource: MetricSource {
    /// Reads the volumes once, with their space or only their facts.
    typealias Reader = @Sendable (_ includingSpace: Bool) throws(SampleFailure) -> VolumeSnapshot

    /// The space source's identifier.
    public nonisolated let id = DiskSpaceMetrics.source

    private let read: Reader
    private let reads = OffPoolReader(label: SightProduct.bundleIdentifierPrefix + ".vitals.disk-space")
    /// Which volume holds each UUID as its instance, as of the last read.
    private var holders: DiskSpaceReadings.UUIDHolders = [:]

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
    public nonisolated func capabilities() -> SourceCapabilities {
        SourceCapabilities(coverage: DiskSpaceMetrics.coverage, rule: DiskSpaceMetrics.rule)
    }

    /// Reads the space on every local volume.
    public func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        let snapshot = try await readVolumes(includingSpace: true)
        return DiskSpaceReadings.readings(from: snapshot, instances: assignInstances(snapshot))
    }

    /// The volumes mounted now, with what the system says about each. Reads no space, so it is cheap. Fails at once
    /// with `SampleFailure.readFailed` while another read of this source is outstanding; try again later.
    public func volumes() async throws(SampleFailure) -> [DiskVolume] {
        let snapshot = try await readVolumes(includingSpace: false)
        return DiskSpaceReadings.volumes(from: snapshot, instances: assignInstances(snapshot))
    }

    private func readVolumes(includingSpace: Bool) async throws(SampleFailure) -> VolumeSnapshot {
        let read = read
        return try await reads.run { () throws(SampleFailure) in try read(includingSpace) }
    }

    private func assignInstances(_ snapshot: VolumeSnapshot) -> [MetricInstance?] {
        let assigned = DiskSpaceReadings.instances(of: snapshot, holders: holders)
        holders = assigned.holders
        return assigned.instances
    }

    /// Returns once every read begun so far has finished. For tests.
    func drained() async {
        await reads.drained()
    }
}
