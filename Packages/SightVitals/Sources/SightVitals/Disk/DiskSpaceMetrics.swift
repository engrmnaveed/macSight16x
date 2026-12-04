// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The space source's identifier, the metrics it produces, and how often it asks to be read.
///
/// Every metric is per volume: its instance is the volume's `DiskVolume.instance`. Network volumes have none, because
/// their space is not read (docs/engineering/vitals/disk.md).
public enum DiskSpaceMetrics {
    /// The space source.
    public static let source: MetricSourceID = "disk.space"

    /// Bytes. The volume's capacity (`volumeTotalCapacityKey`). On APFS this is the whole container's, which every
    /// volume in the container shares.
    public static let total: MetricName = "disk.space.total"

    /// Bytes. Space that can be written now, without the system freeing anything first (`volumeAvailableCapacityKey`).
    /// The figure `df` shows as available.
    public static let free: MetricName = "disk.space.free"

    /// Bytes. Space available for files a person keeps, as Finder shows it
    /// (`volumeAvailableCapacityForImportantUsageKey`). It counts space the system would free on demand (purgeable
    /// files, caches, local snapshots), so it is usually more than `free`.
    public static let available: MetricName = "disk.space.available"

    /// Bytes. `total` minus `free`: space taken now, including purgeable files and, on APFS, the other volumes in the
    /// same container. Unknown when either figure is, or when `free` is more than `total`.
    public static let used: MetricName = "disk.space.used"

    /// Every metric the space source produces.
    public static let all: [MetricName] = [total, free, available, used]

    /// How well the space source knows each metric.
    static let coverage: [MetricName: Coverage] = Dictionary(uniqueKeysWithValues: all.map { ($0, .exact) })

    /// Every ten seconds while watched, every minute otherwise. Space changes slowly, and the Finder figure costs
    /// several milliseconds of CPU per volume to read (docs/engineering/vitals/disk.md).
    public static let rule = SamplingRule(whileWatched: .seconds(10), otherwise: .seconds(60))
}
