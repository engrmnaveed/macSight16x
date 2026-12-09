// SPDX-License-Identifier: Apache-2.0

/// The drives the disk I/O source lists, as facts: kept by the sampler, read through `VitalsProvider.facts(_:)`.
public struct DiskIOFacts: VitalsFacts, Sendable, Codable, Equatable {
    /// The disk I/O source.
    public static var source: MetricSourceID {
        DiskIOMetrics.source
    }

    /// Every drive with I/O statistics, in the order the system lists them.
    public let drives: [DiskDrive]

    /// Makes the facts.
    public init(drives: [DiskDrive]) {
        self.drives = drives
    }
}
