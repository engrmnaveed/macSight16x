// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The disk activity source's identifier and the metrics it produces.
///
/// Activity is per drive, not per volume: the volumes of an APFS container share one drive, and the system counts
/// bytes at the drive. A drive's instance is its `DiskDrive.instance`.
public enum DiskIOMetrics {
    /// The disk activity source.
    public static let source: MetricSourceID = "disk.io"

    /// Bytes per second read from every drive counted in the total (`DiskDrive.isCountedInTotal`), together. No
    /// instance. Unknown unless the same counted drives were there at the previous read and every one reported.
    public static let readRate: MetricName = "disk.io.read.rate"

    /// Bytes per second written to every drive counted in the total, together. No instance. Unknown on the same
    /// terms as `readRate`.
    public static let writeRate: MetricName = "disk.io.write.rate"

    /// Bytes per second read from one drive since the previous read.
    public static let driveReadRate: MetricName = "disk.io.drive.read.rate"

    /// Bytes per second written to one drive since the previous read.
    public static let driveWriteRate: MetricName = "disk.io.drive.write.rate"

    /// Bytes. Everything read from one drive since its driver started, as the driver counts it.
    public static let driveBytesRead: MetricName = "disk.io.drive.read.bytes"

    /// Bytes. Everything written to one drive since its driver started, as the driver counts it.
    public static let driveBytesWritten: MetricName = "disk.io.drive.write.bytes"

    /// Every metric the disk activity source produces.
    public static let all: [MetricName] = [
        readRate, writeRate, driveReadRate, driveWriteRate, driveBytesRead, driveBytesWritten,
    ]

    /// How well the disk activity source knows each metric.
    static let coverage: [MetricName: Coverage] = Dictionary(uniqueKeysWithValues: all.map { ($0, .exact) })
}
