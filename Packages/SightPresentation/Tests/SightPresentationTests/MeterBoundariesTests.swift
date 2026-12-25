// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPresentation
import Testing

/// The meter's provisional boundaries (docs/decisions.md #43), pinned so that a change is a decision, not a drift. They
/// wait for design (docs/engineering/views.md §6.3).
@Suite(.hangCeiling)
struct MeterBoundariesTests {
    /// CPU: the ceiling of share ÷ 25%, so 1–25% is one cell and 76–100% four; none only at 0.
    @Test(arguments: [
        (0.0, 0), (0.001, 1), (0.25, 1), (0.2501, 2), (0.5, 2), (0.5001, 3),
        (0.75, 3), (0.7501, 4), (1.0, 4),
    ])
    func `CPU lights one cell per 25 percent`(share: Double, cells: Int) {
        #expect(MeterBoundaries.cpuLevel(share: share) == cells)
    }

    /// Memory at normal pressure, or before pressure is known: one cell below 50%, two from 50%.
    @Test(arguments: [(0.0, 1), (0.25, 1), (0.4999, 1), (0.5, 2), (0.61, 2), (1.0, 2)])
    func `memory lights one cell below half and two from half`(share: Double, cells: Int) {
        #expect(MeterBoundaries.memoryLevel(share: share) == cells)
    }

    /// Network: ⌈4 · ln(r ÷ 1 KB/s) ÷ ln(peak ÷ 1 KB/s)⌉. Against a peak of 1 MB/s the boundaries fall at 1 KB/s
    /// times 1000 to the power of a quarter, a half and three quarters: about 5.62, 31.6 and 178 KB/s.
    @Test(arguments: [
        (0.0, 0), (999.0, 0), (1000.0, 0), (1001.0, 1), (5600.0, 1), (5650.0, 2), (31600.0, 2), (31700.0, 3),
        (177_000.0, 3), (178_000.0, 4), (1_000_000.0, 4),
    ])
    func `network is on a log scale from 1 KB/s to the peak`(rate: Double, cells: Int) {
        #expect(MeterBoundaries.networkLevel(rate: rate, peak: 1_000_000) == cells)
    }

    /// The peak is at least 100 KB/s, so a quiet hour does not fill the row with a trickle.
    @Test func `the network peak is at least 100 KB/s`() {
        // 9 KB/s against a peak of 9 KB/s is measured against 100 KB/s: 4 · ln 9 ÷ ln 100 is 1.9, two cells.
        #expect(MeterBoundaries.networkLevel(rate: 9000, peak: 9000) == 2)
        #expect(MeterBoundaries.networkLevel(rate: 100_000, peak: 0) == 4)
    }

    @Test func `a rate above the peak is four cells, never more`() {
        #expect(MeterBoundaries.networkLevel(rate: 9_000_000, peak: 1_000_000) == 4)
    }

    /// A share that is not a number is no value: memory lights nothing for it, as CPU does.
    @Test func `a memory share that is not a number is no cells`() {
        #expect(MeterBoundaries.memoryLevel(share: .nan) == 0)
        #expect(MeterBoundaries.memoryLevel(share: -.nan) == 0)
    }

    @Test func `a position below the scale or not a number is no cells`() {
        #expect(MeterBoundaries.networkLevel(position: -.infinity) == 0)
        #expect(MeterBoundaries.networkLevel(position: .nan) == 0)
        #expect(MeterBoundaries.cpuLevel(share: -0.03) == 0)
        #expect(MeterBoundaries.cpuLevel(share: 1.03) == 4)
        #expect(MeterBoundaries.cpuLevel(share: .nan) == 0)
    }
}
