// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The rules a chart's history keeps, over seeded random charts of one or two lines at every range
/// (`RandomHistory`): a point is never dated after now; an unknown is never shown as a value; a line is never joined
/// across a stretch in which nothing was known, nor held across one; and, the review's two checks that found its
/// blocking cases, no break covers a known reading and no reading is lost with nothing said. With them: "Recorded
/// since" is never later than the first reading, the caption says "the last hour" only when the sampler holds it, and
/// the order of the inputs changes nothing. The second check added: a known bucket of the store's is drawn where the
/// sampler cannot speak for it, no point is drawn before "since" or inside a break, a source not read for twice its
/// slowest interval ends in a break, and a line the sampler covers at 1 h is the same whatever the store gave.
@Suite(.hangCeiling)
struct HistoryPropertyTests {
    /// Charts per range.
    static let worlds: UInt64 = 300

    @Test(arguments: ChartRange.allCases)
    func `the rules hold for random histories`(range: ChartRange) {
        for seed in 0 ..< Self.worlds {
            var random = SplitMix64(seed: seed &* 7919 &+ UInt64(range.duration))
            for line in RandomHistory.chart(range: range, random: &random) {
                let problems = line.problems()
                #expect(problems.isEmpty, "seed \(seed) (\(line.kind)): \(problems.prefix(3).joined(separator: "; "))")
            }
        }
    }
}

/// A small seeded generator, so a random test fails the same way every time.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    /// A number from 0 up to, not including, 1.
    mutating func unit() -> Double {
        Double(next() >> 11) / Double(1 << 53)
    }
}
