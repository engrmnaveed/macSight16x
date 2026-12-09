// SPDX-License-Identifier: Apache-2.0

/// The volumes the disk space source lists, as facts: kept by the sampler, read through `VitalsProvider.facts(_:)`.
public struct DiskSpaceFacts: VitalsFacts, Sendable, Decodable, Equatable {
    /// The disk space source.
    public static var source: MetricSourceID {
        DiskSpaceMetrics.source
    }

    /// Every volume mounted, local or not, in the order of their instances' text: each volume's UUID, or where it is
    /// mounted for one known by that. The order the system listed them in is not kept, so the same volumes listed in
    /// another order are the same facts.
    public let volumes: [DiskVolume]

    /// Makes the facts, with the volumes in order.
    public init(volumes: [DiskVolume]) {
        self.volumes = volumes.sorted { $0.instance.sortsBefore($1.instance) }
    }

    private enum CodingKeys: String, CodingKey {
        case volumes
    }

    /// Decodes the facts, with the volumes in order.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(volumes: container.decode([DiskVolume].self, forKey: .volumes))
    }
}
