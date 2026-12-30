// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

struct GapReasonTests {
    @Test func `the reasons have stable names`() {
        #expect(GapReason.allCases.map(\.rawValue) == [
            "notRunning", "switchedOff", "fellBehind", "sourceFailed", "subscriberFellBehind", "notLooking",
            "watchLimited", "lookLimited",
        ])
    }

    @Test func `the looks went on through a time at one of Sight's two limits, and through no other`() {
        #expect(GapReason.allCases.filter(\.looksWentOn) == [.watchLimited, .lookLimited])
    }

    @Test func `only a subscriber that fell behind is told to expect a resync`() {
        #expect(GapReason.allCases.filter(\.startsResync) == [.subscriberFellBehind])
    }

    @Test func `no reason tells of a time in which nothing could be missed`() {
        #expect(GapReason.allCases.filter { !$0.mayHaveMissed }.isEmpty)
    }

    @Test(arguments: GapReason.allCases)
    func `a reason survives coding unchanged`(reason: GapReason) throws {
        #expect(try Coding.throughJSON(reason) == reason)
        #expect(try Coding.throughPropertyList(reason) == reason)
    }
}
