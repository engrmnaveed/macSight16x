// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

public extension HelpFacts.Meter {
    /// The menu bar meter's own boundaries, for the help page that says how to read it (M6-04).
    static let ofTheMenuBar = Self(
        oneCellOfCPU: cellOfCPU,
        twoCellsOfCPU: 2 * cellOfCPU,
        threeCellsOfCPU: 3 * cellOfCPU,
        twoCellsOfMemory: MeterBoundaries.memoryHalf,
        noCellOfNetwork: MeterBoundaries.networkFloor,
        quietNetwork: MeterBoundaries.networkPeakFloor
    )

    /// The share of the CPU that one cell stands for.
    private static let cellOfCPU = 1 / Double(MeterPicture.levels.upperBound)
}
