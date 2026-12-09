// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Reads the space on each mounted volume a person would recognize: total, free, available as Finder shows it, and
/// used.
///
/// Every read runs off the shared cooperative pool, one at a time (`OffPoolReader`): reading a volume can block, and
/// the Finder figure costs several milliseconds of CPU per volume. A volume that is not local is listed but never
/// touched, so a network server that stops answering cannot hold up the others. A read that overlaps another waits
/// its turn; once a read has run longer than a second, every read waiting behind it and every new one fails at once
/// until it ends. What each figure means is on `DiskSpaceMetrics`. When a disk appears or disappears, or a volume is
/// mounted, unmounted or renamed, the source asks for a read at the next whole second and for its facts.
public actor DiskSpaceSource: MetricSource {
    /// Reads the volumes once, with their space or only their facts.
    typealias Reader = @Sendable (_ includingSpace: Bool) throws(SampleFailure) -> VolumeSnapshot

    /// The space source's identifier.
    public nonisolated let id = DiskSpaceMetrics.source

    private let read: Reader
    private let reads: OffPoolReader
    /// Passes DiskArbitration's events on to the sampler, for as long as the source lives.
    private let watcher: VolumeWatcher
    /// Which volume holds each UUID as its instance, as of the last read.
    private var holders: DiskSpaceReadings.UUIDHolders = [:]
    /// The volumes the last read or facts read listed, as facts, to say when they change.
    private var factsSeen: DiskSpaceFacts?
    private var requests: SourceRequests?

    /// Makes a source that reads this Mac's volumes, and asks for a read when one comes or goes.
    public init() {
        self.init(
            reader: { includingSpace throws(SampleFailure) in
                try VolumeReader.read(includingSpace: includingSpace)
            },
            events: .system
        )
    }

    /// Makes a source that reads volumes through `reader`, waiting up to `patience` behind a read in flight, and
    /// watches `events`, which by default watches nothing: for tests.
    init(
        reader: @escaping Reader,
        patience: Duration = OffPoolReader.standardPatience,
        events: VolumeEvents = .silent
    ) {
        read = reader
        reads = OffPoolReader(label: SightProduct.bundleIdentifierPrefix + ".vitals.disk-space", patience: patience)
        watcher = VolumeWatcher(events: events)
    }

    /// Every space metric, read on the space source's slower rule. Every Mac has a startup volume, so the source is
    /// always available.
    public nonisolated func capabilities() -> SourceCapabilities {
        SourceCapabilities(coverage: DiskSpaceMetrics.coverage, rule: DiskSpaceMetrics.rule)
    }

    /// Keeps the way to say that the source's facts changed, and hands it to the volume watcher, which starts watching
    /// the first time. What the reads saw is kept from one run to the next, not cleared here: the source's first read
    /// notes what it saw, and every read after it, in this run or a later one, says the facts changed when they differ
    /// from what the read or facts read before it saw.
    public func connect(_ requests: SourceRequests) async {
        self.requests = requests
        watcher.connect(requests)
    }

    /// Reads the space on every local volume.
    public func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        let snapshot = try await readVolumes(includingSpace: true)
        let instances = assignInstances(snapshot)
        // A volume mounted, unmounted or renamed changes the facts. The order of the list does not.
        let facts = DiskSpaceFacts(volumes: DiskSpaceReadings.volumes(from: snapshot, instances: instances))
        if let seen = factsSeen, seen != facts {
            requests?.factsChanged()
        }
        factsSeen = facts
        return DiskSpaceReadings.readings(from: snapshot, instances: instances)
    }

    /// The volumes, as facts for the sampler to keep. Listing them can block, so it goes through the source's
    /// off-pool reader, as a read does. What it lists is noted as seen, as a read's list is, so the read after it
    /// says the facts changed only if it lists something else.
    public func readFacts() async throws(SampleFailure) -> (any VitalsFacts)? {
        let facts = try await DiskSpaceFacts(volumes: volumes())
        factsSeen = facts
        return facts
    }

    /// The volumes mounted now, with what the system says about each. Reads no space, so it is cheap. Waits behind a
    /// read in flight; fails with `SampleFailure.readFailed` if that read has run longer than a second, so try again
    /// later.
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

    /// The disk and volume events the source watches once it is connected. For tests, which check it without
    /// connecting the source, so no session with the system is opened.
    nonisolated var events: VolumeEvents {
        watcher.events
    }

    /// How many callers are waiting for their read to begin. For tests.
    nonisolated var waitingCallers: Int {
        reads.waitingCallers
    }

    /// Returns once every read begun so far has finished. For tests.
    func drained() async {
        await reads.drained()
    }
}
