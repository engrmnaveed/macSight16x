// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightUI
import SightVitals

/// What the disk dropdown shows (A7d; docs/engineering/views.md §6.7, §6.8), from two sources: the drives' activity
/// (`disk.io`) and the volumes' space (`disk.space`), each read and judged by its own rule and its own gaps.
extension DropdownReadings {
    /// The drives' read and write rates over the hour, every volume with its space, and the top users by disk.
    func disk() async -> DiskDropdown {
        let activity = await source(DiskIOMetrics.source)
        return await DiskDropdown(
            read: line(MetricID(DiskIOMetrics.readRate), .bytesPerSecond, from: activity),
            write: line(MetricID(DiskIOMetrics.writeRate), .bytesPerSecond, from: activity),
            volumes: volumes(),
            topUsers: topUsers,
            now: now
        )
    }

    /// Every volume the facts hold, each with its space, or why there are none. Which one the Mac started from is the
    /// facts' own word: with none, or with two, the header says it cannot tell (`DiskDropdown.startup`).
    private func volumes() async -> Observed<[DiskDropdown.Volume]> {
        switch await provider.facts(DiskSpaceFacts.self) {
        case let .unknown(reason):
            return .unknown(reason)
        case let .known(facts):
            let space = await source(DiskSpaceMetrics.source)
            var volumes: [DiskDropdown.Volume] = []
            for volume in facts.volumes {
                await volumes.append(self.volume(volume, from: space))
            }
            return .known(volumes)
        }
    }

    /// A volume with its free space, the figure Finder shows, and its size. The space of a volume that is not local,
    /// such as a network share, is never read (vitals/disk.md §3), so it is unavailable and not "not read yet", which
    /// would never end.
    private func volume(_ volume: DiskVolume, from space: Source) async -> DiskDropdown.Volume {
        let available: VitalMetric
        let total: Observed<Int64>
        if volume.isLocal {
            available = await recent(
                MetricID(DiskSpaceMetrics.available, instance: volume.instance),
                .bytes,
                from: space
            )
            let size = await recent(MetricID(DiskSpaceMetrics.total, instance: volume.instance), .bytes, from: space)
            total = SystemReadings.bytes(SystemReadings.current(size, at: now))
        } else {
            available = VitalMetric(unit: .bytes, availability: .unavailable(nil), series: .empty)
            total = .unknown(.notCovered)
        }
        return DiskDropdown.Volume(
            instance: Self.text(of: volume.instance),
            name: volume.name,
            isStartup: volume.isStartup,
            isInternal: volume.isInternal,
            available: available,
            total: total
        )
    }

    /// What tells a volume from another with the same name. The source names each by its file system's identifier or
    /// where it is mounted; a number is none of its own, and stands as its digits.
    private static func text(of instance: MetricInstance) -> ObservedString {
        switch instance {
        case let .named(name): name
        case let .index(index): ObservedString(String(index))
        }
    }
}
