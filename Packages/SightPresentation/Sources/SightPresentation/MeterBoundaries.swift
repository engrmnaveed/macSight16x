// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightUI

/// Where each row of the meter changes level: the provisional boundaries of decision #43 (docs/decisions.md), after the
/// rows of design-system §3. They are pinned by tests and wait for design (docs/engineering/views.md §6.3).
enum MeterBoundaries {
    /// How far past a boundary a value must be for its row to change level on one read (spike S5 §6.2): 3 points of
    /// a share; for the network row, 3 percent of its log scale.
    static let margin = 0.03

    /// How many reads in a row past a boundary change a row's level, however close to it they are (S5 §6.2).
    static let readsToChange = 2

    /// The share of memory in use from which the memory row lights two cells at normal pressure.
    static let memoryHalf = 0.5

    /// The bottom of the network row's log scale, in bytes per second: 1 KB/s. At or below it the row is unlit.
    static let networkFloor = 1000.0

    /// The least peak the network row is measured against, in bytes per second: 100 KB/s, so a quiet hour does not
    /// fill the row with a trickle.
    static let networkPeakFloor = 100_000.0

    /// CPU: one cell per 25 percent, the ceiling of share ÷ 25%; no cells only when the share is 0.
    static func cpuLevel(share: Double) -> Int {
        level(ofPosition: share)
    }

    /// Memory at normal pressure, or before pressure is known: one cell below half, two from half. A share that is not
    /// a number is no value, so no cells.
    static func memoryLevel(share: Double) -> Int {
        guard !share.isNaN else { return 0 }
        return share < memoryHalf ? 1 : 2
    }

    /// Where a rate sits on the network row's scale: ln(rate ÷ 1 KB/s) ÷ ln(peak ÷ 1 KB/s), with the peak at least
    /// 100 KB/s. 1 at the peak, 0 at 1 KB/s, below 0 under it, and minus infinity for nothing at all.
    static func networkPosition(rate: Double, peak: Double) -> Double {
        log(rate / networkFloor) / log(max(peak, networkPeakFloor) / networkFloor)
    }

    /// The network row's level at a position on its scale: four cells across it, the ceiling of four times the
    /// position, so none at or below 1 KB/s and four at the peak.
    static func networkLevel(position: Double) -> Int {
        level(ofPosition: position)
    }

    /// The network row's level for a rate against a peak.
    static func networkLevel(rate: Double, peak: Double) -> Int {
        networkLevel(position: networkPosition(rate: rate, peak: peak))
    }

    /// Four cells across a scale from 0 to 1: the ceiling of four times the position, from 0 to 4.
    private static func level(ofPosition position: Double) -> Int {
        guard !position.isNaN, position > 0 else { return 0 }
        let cells = Double(MeterPicture.levels.upperBound)
        return Int(min(cells, (position * cells).rounded(.up)))
    }
}
