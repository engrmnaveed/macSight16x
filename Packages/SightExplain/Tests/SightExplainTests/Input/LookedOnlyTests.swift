// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain
import Testing

/// A stretch seen only at looks. What it makes of a total is in `CoveredTimeTests`.
struct LookedOnlyTests {
    @Test func `a stretch that ends before it starts, or at no time, is refused`() {
        let never = Date(timeIntervalSinceReferenceDate: .nan)
        #expect(LookedOnly(from: Clock.at(10), to: Clock.at(9), interval: nil) == nil)
        #expect(LookedOnly(from: never, to: nil, interval: nil) == nil)
        #expect(LookedOnly(from: Clock.at(10), to: never, interval: nil) == nil)
        #expect(LookedOnly(from: Clock.at(10), to: Clock.at(10), interval: nil) != nil)
        #expect(LookedOnly(from: Clock.at(10), to: nil, interval: nil) != nil)
    }

    /// Two accounts of the stretch that began at 10, and what they say together, whichever came first.
    @Test func `two accounts of one stretch make one, in either order`() throws {
        let rows = try [
            (Marks.looks(10, nil), Marks.looks(10, 40), Marks.looks(10, 40)),
            (Marks.looks(10, 30), Marks.looks(10, 40), Marks.looks(10, 40)),
            (Marks.looks(10, nil), Marks.looks(10, nil), Marks.looks(10, nil)),
            (
                Marks.looks(10, 40, every: .seconds(2)), Marks.looks(10, nil, every: .seconds(5)),
                Marks.looks(10, 40, every: .seconds(5))
            ),
            (Marks.looks(10, 40, every: nil), Marks.looks(10, nil), Marks.looks(10, 40)),
            (Marks.looks(10, 40, every: nil), Marks.looks(10, nil, every: nil), Marks.looks(10, 40, every: nil)),
        ]
        for (one, other, both) in rows {
            #expect(one.joined(with: other) == both)
            #expect(other.joined(with: one) == both)
        }
    }
}
