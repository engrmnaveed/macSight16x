// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Facts about this Mac's processor that do not change from one second to the next. Read with `CPUSource.facts()`,
/// and kept by the sampler, which screens read them from (`VitalsProvider.facts(_:)`).
///
/// Uptime is not a metric: it grows by exactly a second each second, so a history of it holds nothing the boot time
/// does not. A screen shows the time from `bootTime` to the moment it draws.
public struct CPUFacts: Sendable, Codable, Hashable {
    /// Physical cores available in the current power mode (`hw.physicalcpu`).
    public let physicalCores: Observed<Int>
    /// Logical cores available in the current power mode (`hw.logicalcpu`).
    public let logicalCores: Observed<Int>
    /// The kinds of core, from level 0, the highest-performance kind, down. `notCovered` where the system reports no
    /// levels.
    public let levels: Observed<[CoreLevel]>
    /// When the Mac last started, on the Mac's clock (`kern.boottime`).
    public let bootTime: Observed<Date>

    /// Describes the processor.
    public init(
        physicalCores: Observed<Int>,
        logicalCores: Observed<Int>,
        levels: Observed<[CoreLevel]>,
        bootTime: Observed<Date>
    ) {
        self.physicalCores = physicalCores
        self.logicalCores = logicalCores
        self.levels = levels
        self.bootTime = bootTime
    }
}

extension CPUFacts: VitalsFacts {
    /// The CPU source.
    public static var source: MetricSourceID {
        "cpu"
    }
}
