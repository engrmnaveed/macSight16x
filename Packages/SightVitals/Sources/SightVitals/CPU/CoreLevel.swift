// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One kind of core on this Mac: a performance level, as `hw.perflevelN` reports it (`<sys/sysctl.h>`).
public struct CoreLevel: Sendable, Codable, Hashable {
    /// The level: 0 is the highest-performance kind of core, and higher numbers are lower-performance kinds.
    public let index: Int
    /// Physical cores of this kind available in the current power mode (`hw.perflevelN.physicalcpu`).
    public let physicalCores: Observed<Int>
    /// Logical cores of this kind available in the current power mode (`hw.perflevelN.logicalcpu`).
    public let logicalCores: Observed<Int>

    /// Describes one level.
    public init(index: Int, physicalCores: Observed<Int>, logicalCores: Observed<Int>) {
        self.index = index
        self.physicalCores = physicalCores
        self.logicalCores = logicalCores
    }
}
