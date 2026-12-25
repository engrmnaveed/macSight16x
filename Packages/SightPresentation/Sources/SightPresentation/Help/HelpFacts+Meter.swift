// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightUI

public extension HelpFacts.Meter {
    /// The menu bar meter's own boundaries, for the help page that says how to read it (M6-04).
    static let ofTheMenuBar = Self(
        oneCellOfCPU: oneCell,
        twoCellsOfCPU: 2 * oneCell,
        threeCellsOfCPU: 3 * oneCell,
        twoCellsOfMemory: MeterBoundaries.memoryHalf,
        noCellOfNetwork: MeterBoundaries.networkFloor,
        quietNetwork: MeterBoundaries.networkPeakFloor,
        // The last cell's part of the scale, which is a logarithm's, begins one cell below the top.
        allCellsOfQuietNetwork: MeterBoundaries.networkFloor
            * pow(MeterBoundaries.networkPeakFloor / MeterBoundaries.networkFloor, 1 - oneCell)
    )

    /// One cell's part of a row's scale. The CPU's is its share in use.
    private static let oneCell = 1 / Double(MeterPicture.levels.upperBound)
}
