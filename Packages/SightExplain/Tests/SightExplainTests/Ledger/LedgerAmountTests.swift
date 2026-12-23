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

    // MARK: A day's

    /// Four places of the person's, the last of which gave no counts and is not listed by a day of three, and one of
    /// another account's.
    private func day(places: Int) throws -> LedgerDay {
        let app = try Actors.app("app-a")
        let records = try ["a", "b", "c", "d"].map { try Record(app, Places.host("\($0).example")) }
        let last = records[3].with { $0.bytes = .unknown(.notReported) }
        let another = try Record(Actors.otherAccount(), Places.address(.ipv4(192, 0, 2, 1)))
        return try Ledgers.day(of: records.dropLast() + [last, another], limits: Ledgers.limits(places: places))
    }

    @Test func `a day's sum is of one account, and exact only when every place's amount is`() throws {
        let whole = try Ledgers.day(of: (1 ... 3).map {
            try Record(Actors.app("app-a"), Places.address(.ipv4(203, 0, 113, UInt8($0)))).with {
                $0.bytes = Record.carrying(10, 1)
            }
        })
        #expect(whole.bytes(of: .person) == LedgerBytes(sent: .exact(30), received: .exact(3)))
        #expect(whole.bytes(of: .another)
            == LedgerBytes(sent: .notKnown(.notReported), received: .notKnown(.notReported)))
        #expect(try day(places: 9).bytes(of: .another) == LedgerBytes(sent: .exact(100), received: .exact(200)))
    }

    /// The three places listed are exact each, and the day's sum is not theirs.
    @Test func `the sum of a day that does not list every place counts those too`() throws {
        let listed = try day(places: 3)
        #expect(listed.entries.filter { $0.account == .person }.count == 3)
        #expect(listed.entries.allSatisfy { $0.bytes.sent == .exact(100) })
        #expect(listed.rest.map(\.places) == [.exact(1)])
        #expect(listed.bytes(of: .person) == LedgerBytes(sent: .atLeast(300), received: .atLeast(600)))
        for places in [0, 1, 9] {
            #expect(try day(places: places).bytes(of: .person) == listed.bytes(of: .person))
        }
        // Exact where the rest is, too.
        let app = try Actors.app("app-a")
        let records = try ["a", "b", "c"].map { try Record(app, Places.host("\($0).example")) }
        let exact = try Ledgers.day(of: records, limits: Ledgers.limits(places: 1))
        #expect(exact.bytes(of: .person) == LedgerBytes(sent: .exact(300), received: .exact(600)))
    }
}
