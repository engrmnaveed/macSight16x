// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

struct UnknownReasonTests {
    @Test func `there are two reasons a fact can be unknown, with stable names`() {
        #expect(UnknownReason.allCases.map(\.rawValue) == ["notCovered", "notReported"])
    }

    @Test(arguments: UnknownReason.allCases)
    func `a reason survives coding unchanged`(reason: UnknownReason) throws {
        #expect(try Coding.throughJSON(reason) == reason)
        #expect(try Coding.throughPropertyList(reason) == reason)
    }
}
