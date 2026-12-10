// SPDX-License-Identifier: Apache-2.0

import SightPolicy
import Testing

@Suite("Policy time")
struct PolicyTimeTests {
    @Test func `adding is exact within range`() {
        let time = PolicyTime(microseconds: 1_796_000_000_000_000)
        #expect(time.adding(microseconds: 1).microseconds == 1_796_000_000_000_001)
        #expect(time.adding(microseconds: -1).microseconds == 1_795_999_999_999_999)
        #expect(time.adding(microseconds: 0) == time)
    }

    @Test func `adding holds at the largest time going forward and the smallest going back`() {
        #expect(PolicyTime(microseconds: .max - 5).adding(microseconds: 10) == PolicyTime(microseconds: .max))
        #expect(PolicyTime(microseconds: .min + 5).adding(microseconds: -10) == PolicyTime(microseconds: .min))
        #expect(PolicyTime(microseconds: .max).adding(microseconds: .max) == PolicyTime(microseconds: .max))
        #expect(PolicyTime(microseconds: .min).adding(microseconds: .min) == PolicyTime(microseconds: .min))
    }

    @Test func `times order and code as their microseconds`() throws {
        #expect(PolicyTime(microseconds: -1) < PolicyTime(microseconds: 0))
        #expect(try Coding.decode(PolicyTime.self, json: "42") == PolicyTime(microseconds: 42))
        #expect(try Coding.throughJSON(PolicyTime(microseconds: .min)) == PolicyTime(microseconds: .min))
    }
}
