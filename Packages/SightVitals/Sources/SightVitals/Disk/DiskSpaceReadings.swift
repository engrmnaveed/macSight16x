// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Turns a read of the mounted volumes into space readings and volume facts. Makes no system calls.
enum DiskSpaceReadings {
    /// Which volume holds each UUID as its instance: the UUID and the mount path of the volume reported under it.
    typealias UUIDHolders = [ObservedString: ObservedString]

    /// The instance each volume is reported under, in the snapshot's order, and who holds each UUID afterwards.
    ///
    /// A volume is reported under its UUID when no other volume in the read has the same one. When several do, the
    /// one that held it at the previous read (`holders`) keeps it, and the rest are reported under their mount paths;
    /// if none held it, all are. A volume with no UUID is reported under its mount path. A volume whose instance would
    /// repeat an earlier one's is `nil` and left out, so no reading can stand for two volumes.
    static func instances(
        of snapshot: VolumeSnapshot,
        holders: UUIDHolders = [:]
    ) -> (instances: [MetricInstance?], holders: UUIDHolders) {
        var paths: [ObservedString: [ObservedString]] = [:]
        for volume in snapshot.volumes {
            if let uuid = volume.uuid {
                paths[uuid, default: []].append(volume.mountPath)
            }
        }
        var kept: UUIDHolders = [:]
        for (uuid, mountPaths) in paths {
            if mountPaths.count == 1 {
                kept[uuid] = mountPaths[0]
            } else if let holder = holders[uuid], mountPaths.contains(holder) {
                kept[uuid] = holder
            }
        }
        var taken: Set<MetricInstance> = []
        let instances = snapshot.volumes.map { volume -> MetricInstance? in
            let identity = volume.uuid.flatMap { kept[$0] == volume.mountPath ? $0 : nil } ?? volume.mountPath
            let instance = MetricInstance.named(identity)
            return taken.insert(instance).inserted ? instance : nil
        }
        return (instances, kept)
    }

    /// Space readings for every volume whose space was read, under the instances `instances(of:holders:)` gave.
    static func readings(from snapshot: VolumeSnapshot, instances: [MetricInstance?]) -> MetricReadings {
        var readings: MetricReadings = [:]
        for (volume, instance) in zip(snapshot.volumes, instances) {
            guard let instance, let space = volume.space else { continue }
            readings[MetricID(DiskSpaceMetrics.total, instance: instance)] = bytes(space.total)
            readings[MetricID(DiskSpaceMetrics.free, instance: instance)] = bytes(space.free)
            readings[MetricID(DiskSpaceMetrics.available, instance: instance)] = bytes(space.available)
            readings[MetricID(DiskSpaceMetrics.used, instance: instance)] = used(total: space.total, free: space.free)
        }
        return readings
    }

    /// What the read says about each volume it reports, in the snapshot's order.
    static func volumes(from snapshot: VolumeSnapshot, instances: [MetricInstance?]) -> [DiskVolume] {
        zip(snapshot.volumes, instances).compactMap { volume, instance in
            instance.map {
                DiskVolume(
                    instance: $0,
                    name: volume.name,
                    isStartup: volume.isStartup,
                    isInternal: volume.isInternal,
                    isRemovable: volume.isRemovable,
                    isLocal: volume.isLocal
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
