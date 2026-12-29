// SPDX-License-Identifier: Apache-2.0

@testable import SightUpdates
import Testing

/// When a list of versions that is not signed may be read. `LoopbackTests.Trust` holds the same with the library.
struct UnsignedListsTests {
    /// What is said of a list that is not signed on each of these days, counted from any moment.
    private static func answers(_ lists: inout UnsignedLists, days: [Double]) -> [Bool] {
        let start = ContinuousClock.now
        return days.map { lists.sawUnsigned(at: start + .seconds($0 * 86400)) }
    }

    @Test func `one may be read once 20 days have passed since the first, and not a moment before`() {
        var lists = UnsignedLists()
        let answers = Self.answers(&lists, days: [0, 19, 19.9999, 20, 21])
        #expect(answers == [false, false, false, true, true])
    }

    @Test func `a signed list begins the wait anew`() {
        var lists = UnsignedLists()
        #expect(Self.answers(&lists, days: [0, 20]) == [false, true])
        lists.sawSigned()
        #expect(Self.answers(&lists, days: [30, 49, 50]) == [false, false, true])
    }
}
