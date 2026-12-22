// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightVitals

/// A made-up GPU driver's registry entry, in the shape spike S2 recorded. No value comes from a real Mac.
enum GPUFixtures {
    /// The statistics: the two keys the project reads, and beside them some it does not, which nothing may ask for.
    static var statistics: [String: Any] {
        [
            "Alloc system memory": 3_000_000_000,
            "Device Utilization %": 37,
            "In use system memory": 800_000_000,
            "Renderer Utilization %": 35,
            "Tiler Utilization %": 12,
        ]
    }

    /// An entry that publishes these statistics, and other keys nothing may ask for.
    static func entry(_ statistics: Any = GPUFixtures.statistics) -> NotingDictionary {
        NotingDictionary(noting: [
            "PerformanceStatistics": statistics,
            "gpu-core-count": 10,
            "model": "Made-up GPU",
        ])
    }

    static func statistics(_ values: [String: Any]) -> GPUStatistics? {
        GPUStatistics.read(from: ScriptedRegistry(entry(values)).find)
    }
}
