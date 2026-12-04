// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

struct CoreLayoutTests {
    @Test func `with one level, every core is in it`() {
        let layout = CoreLayout.documented(levelCount: 1, coreCount: 4)
        #expect(layout?.levelOfCore == [0, 0, 0, 0])
        #expect(layout?.levels == [0])
    }

    @Test(arguments: [nil, 2, 3])
    func `with more levels, or none reported, no documented interface says which core is which`(levelCount: Int?) {
        #expect(CoreLayout.documented(levelCount: levelCount, coreCount: 8) == nil)
    }

    @Test func `a Mac with no cores listed has no layout`() {
        #expect(CoreLayout.documented(levelCount: 1, coreCount: 0) == nil)
    }

    @Test func `levels are listed once each, lowest first`() {
        #expect(CoreLayout(levelOfCore: [2, 1, 1, 0, 2]).levels == [0, 1, 2])
    }
}
