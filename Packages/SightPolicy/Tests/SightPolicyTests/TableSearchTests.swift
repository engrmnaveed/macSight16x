// SPDX-License-Identifier: Apache-2.0

@testable import SightPolicy
import Testing

/// The two searches of a table's sections, against counting.
@Suite("Table search")
struct TableSearchTests {
    @Test func `both searches find the first place that is not before what is looked for`() {
        for start in [0, 3] {
            for end in start ... start + 20 {
                for wanted in start ... end {
                    #expect(TableSearch.first(in: start ..< end) { $0 < wanted } == wanted)
                    #expect(TableSearch.near(start, below: end) { $0 < wanted } == wanted, "\(start), \(end)")
                }
            }
        }
    }

    @Test func `the search for a place close by looks at few places and at none outside`() {
        for distance in 0 ... 40 {
            var looked: [Int] = []
            let found = TableSearch.near(100, below: 100_000) { place in
                looked.append(place)
                return place < 100 + distance
            }
            #expect(found == 100 + distance)
            #expect(looked.allSatisfy { (100 ..< 100_000).contains($0) })
            // Once and then twice for each doubling of the distance.
            #expect(looked.count <= 1 + 2 * (Int.bitWidth - distance.leadingZeroBitCount), "\(distance)")
        }
    }
}
