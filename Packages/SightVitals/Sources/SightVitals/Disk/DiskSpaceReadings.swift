// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Turns a read of the mounted volumes into space readings and volume facts. Makes no system calls.
enum DiskSpaceReadings {
    /// The instance each volume is reported under, in the snapshot's order.
    ///
    /// A volume's UUID, unless it has none or another volume in the same read shares it; then where it is mounted.
    /// A volume whose instance would repeat an earlier one's is `nil` and left out, so no reading can stand for two
    /// volumes.
    static func instances(of snapshot: VolumeSnapshot) -> [MetricInstance?] {
        var uuidCounts: [ObservedString: Int] = [:]
        for uuid in snapshot.volumes.compactMap(\.uuid) {
            uuidCounts[uuid, default: 0] += 1
        }
        var taken: Set<MetricInstance> = []
        return snapshot.volumes.map { volume in
            let identity = volume.uuid.flatMap { uuidCounts[$0] == 1 ? $0 : nil } ?? volume.mountPath
            let instance = MetricInstance.named(identity)
            return taken.insert(instance).inserted ? instance : nil
        }
    }

    /// Space readings for every volume whose space was read.
    static func readings(from snapshot: VolumeSnapshot) -> MetricReadings {
        var readings: MetricReadings = [:]
        for (volume, instance) in zip(snapshot.volumes, instances(of: snapshot)) {
            guard let instance, let space = volume.space else { continue }
            let total = bytes(space.total)
            let free = bytes(space.free)
            readings[MetricID(DiskSpaceMetrics.total, instance: instance)] = total
            readings[MetricID(DiskSpaceMetrics.free, instance: instance)] = free
            readings[MetricID(DiskSpaceMetrics.available, instance: instance)] = bytes(space.available)
            readings[MetricID(DiskSpaceMetrics.used, instance: instance)] = used(total: space.total, free: space.free)
        }
        return readings
    }

    /// What the read says about each volume it reports, in the snapshot's order.
    static func volumes(from snapshot: VolumeSnapshot) -> [DiskVolume] {
        zip(snapshot.volumes, instances(of: snapshot)).compactMap { volume, instance in
            instance.map {
                DiskVolume(
                    instance: $0,
                    name: volume.name,
                    isStartup: volume.isStartup,
                    isInternal: volume.isInternal,
                    isRemovable: volume.isRemovable,
                    isNetwork: volume.isNetwork,
                    isSpaceRead: volume.isNetwork == .known(false)
                )
            }
        }
    }

    /// A figure the system reported, or unknown when it reported none or a negative one.
    private static func bytes(_ value: Int64?) -> Observed<Double> {
        guard let value, value >= 0 else { return .unknown(.notReported) }
        return .known(Double(value))
    }

    /// Total minus free, worked out in whole bytes. Unknown when either is missing or they contradict each other.
    private static func used(total: Int64?, free: Int64?) -> Observed<Double> {
        guard let total, let free, free >= 0, free <= total else { return .unknown(.notReported) }
        return .known(Double(total - free))
    }
}
