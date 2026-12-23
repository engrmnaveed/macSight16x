// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// Sums of amounts, which a view makes for a session or a day, by the rule an entry's own sum follows.
struct LedgerAmountTests {
    struct Sum: Sendable {
        let parts: [LedgerAmount]
        let expected: LedgerAmount
    }

    static let sums: [Sum] = [
        Sum(parts: [], expected: .notKnown(.notReported)),
        Sum(parts: [.exact(0)], expected: .exact(0)),
        Sum(parts: [.exact(3), .exact(4)], expected: .exact(7)),
        Sum(parts: [.exact(3), .atLeast(4)], expected: .atLeast(7)),
        Sum(parts: [.exact(3), .notKnown(.notCovered)], expected: .atLeast(3)),
        // At least nothing says nothing.
        Sum(parts: [.exact(0), .notKnown(.notReported)], expected: .notKnown(.notReported)),
        Sum(parts: [.exact(0), .notKnown(.notCovered)], expected: .notKnown(.notCovered)),
        Sum(parts: [.notKnown(.notReported), .notKnown(.notCovered)], expected: .notKnown(.notCovered)),
        Sum(parts: [.exact(.max)], expected: .exact(.max)),
        Sum(parts: [.exact(.max), .exact(0)], expected: .exact(.max)),
        Sum(parts: [.exact(.max), .exact(1)], expected: .atLeast(.max)),
        Sum(parts: [.atLeast(.max), .atLeast(.max)], expected: .atLeast(.max)),
    ]

    @Test(arguments: sums)
    func `a sum is exact only when every part is, and never a zero for what is not known`(_ sum: Sum) {
        #expect(LedgerAmount.sum(sum.parts) == sum.expected)
        #expect(LedgerAmount.sum(sum.parts.reversed()) == sum.expected)
    }

    @Test func `both directions together are exact only when both are`() {
        #expect(LedgerBytes(sent: .exact(1), received: .exact(2)).total == .exact(3))
        #expect(LedgerBytes(sent: .exact(1), received: .atLeast(2)).total == .atLeast(3))
        #expect(LedgerBytes(sent: .notKnown(.notCovered), received: .atLeast(2)).total == .atLeast(2))
    }

    @Test func `the sum of entries keeps each direction apart`() {
        let sum = LedgerBytes(summing: [
            LedgerBytes(sent: .exact(1), received: .exact(2)),
            LedgerBytes(sent: .exact(10), received: .notKnown(.notReported)),
        ])
        #expect(sum == LedgerBytes(sent: .exact(11), received: .atLeast(2)))
    }
}
