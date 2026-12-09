// SPDX-License-Identifier: Apache-2.0

/// The volumes the disk space source lists, as facts: kept by the sampler, read through `VitalsProvider.facts(_:)`.
public struct DiskSpaceFacts: VitalsFacts, Sendable, Codable, Equatable {
    /// The disk space source.
    public static var source: MetricSourceID {
        DiskSpaceMetrics.source
    }

    /// Every volume mounted, local or not, in the order the system lists them.
    public let volumes: [DiskVolume]

    /// Makes the facts.
    public init(volumes: [DiskVolume]) {
        self.volumes = volumes
    }
}
