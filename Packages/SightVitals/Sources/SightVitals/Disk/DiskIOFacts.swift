// SPDX-License-Identifier: Apache-2.0

/// The drives the disk I/O source lists, as facts: kept by the sampler, read through `VitalsProvider.facts(_:)`.
public struct DiskIOFacts: VitalsFacts, Sendable, Decodable, Equatable {
    /// The disk I/O source.
    public static var source: MetricSourceID {
        DiskIOMetrics.source
    }

    /// Every drive with I/O statistics, in the order of their BSD names' text, so `disk10` comes before `disk2`. The
    /// order the system listed them in is not kept, so the same drives listed in another order are the same facts.
    public let drives: [DiskDrive]

    /// Makes the facts, with the drives in order.
    public init(drives: [DiskDrive]) {
        self.drives = drives.sorted { $0.name.sortsBefore($1.name) }
    }

    private enum CodingKeys: String, CodingKey {
        case drives
    }

    /// Decodes the facts, with the drives in order.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(drives: container.decode([DiskDrive].self, forKey: .drives))
    }
}
