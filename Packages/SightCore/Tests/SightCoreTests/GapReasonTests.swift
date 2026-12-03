// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

struct GapReasonTests {
    @Test func `the reasons have stable names`() {
        #expect(GapReason.allCases.map(\.rawValue) == ["notRunning", "switchedOff", "fellBehind", "sourceFailed"])
    }

    @Test(arguments: GapReason.allCases)
    func `a reason survives coding unchanged`(reason: GapReason) throws {
        #expect(try Coding.throughJSON(reason) == reason)
        #expect(try Coding.throughPropertyList(reason) == reason)
    }
}
