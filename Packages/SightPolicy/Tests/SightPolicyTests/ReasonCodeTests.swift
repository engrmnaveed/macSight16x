// SPDX-License-Identifier: Apache-2.0

import SightPolicy
import Testing

@Suite("Reason codes")
struct ReasonCodeTests {
    /// The numbers are stored and sent to the filter: once given, a number belongs to its code for good.
    @Test func `every reason code keeps its number`() {
        let numbers: [(ReasonCode, UInt8)] = [
            (.pausedActor, 1), (.pausedAllAgents, 2), (.rule, 3), (.grant, 4), (.watch, 5), (.inScope, 6),
            (.inScopeNew, 7), (.alwaysAsk, 8), (.never, 9), (.lockdown, 10), (.scored, 11), (.onNewFloor, 12),
            (.noScope, 13), (.outerSession, 14), (.destinationNotKnown, 15), (.otherAccount, 17),
        ]
        #expect(numbers.count == ReasonCode.allCases.count)
        for (code, number) in numbers {
            #expect(code.rawValue == number, "\(code)")
        }
        #expect(ReasonCode(rawValue: 0) == nil)
    }

    @Test func `a reason code codes as its number`() throws {
        #expect(try Coding.throughJSON(ReasonCode.allCases) == ReasonCode.allCases)
        #expect(try Coding.decode([ReasonCode].self, json: "[9,14]") == [.never, .outerSession])
        #expect(throws: (any Error).self) { try Coding.decode(ReasonCode.self, json: "0") }
        #expect(throws: (any Error).self) { try Coding.decode(ReasonCode.self, json: "18") }
    }
}
