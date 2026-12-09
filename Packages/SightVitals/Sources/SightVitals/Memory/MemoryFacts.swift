// SPDX-License-Identifier: Apache-2.0

/// Facts about this Mac's memory that do not change while it runs.
public struct MemoryFacts: Sendable, Codable, Equatable {
    /// The machine's physical memory in bytes, from `hw.memsize`. Shown to people through
    /// `SightFormatter.memorySize(_:)`.
    public let physicalMemory: Int64

    /// Makes the facts.
    public init(physicalMemory: Int64) {
        self.physicalMemory = physicalMemory
    }
}

extension MemoryFacts: VitalsFacts {
    /// The memory source.
    public static var source: MetricSourceID {
        "memory"
    }
}
