// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What the day's sentence leaves out of its count: this Mac connected there all the same, so the sentence is not said
/// to be the whole day's, and a line says what is not in it.
struct LedgerSummaryLeftOutTests {
    private static func services(_ count: Int) throws -> [Record] {
        try LedgerSummaryTests.services(count)
    }

    /// Decision 62 a: another account's connections are in no count and no sentence, listed or not.
    @Test(arguments: [0, 1024])
    func `another account's places are never counted, and the day says so`(_ listed: Int) throws {
        let limits = Ledgers.limits(anotherAccountsPlaces: listed)
        let left = ["Another account's places aren't counted."]
        let another = try Record(Actors.otherAccount(), LedgerWords.address(77)).with { $0.verdict = .stop }
        let alone = try LedgerWords.summary([another], limits: limits)
        #expect(alone.headline == nil && alone.stopped == nil && alone.closing == nil)
        #expect(alone.notes.map(\.text) == left)
        let beside = try LedgerWords.summary([another] + Self.services(2), limits: limits)
        #expect(beside.headline?.text == "Sight saw this Mac talk to 2 services today.")
        #expect(beside.stopped == nil && beside.notes.map(\.text) == left)
        let one = try LedgerWords.summary([another] + Self.services(1), limits: limits)
        #expect(one.headline?.text == "Sight saw this Mac talk to 1 service today.")
        #expect(one.closing == nil)
    }

    /// Decision 98: a browser's places are not kept, so no sentence counts them, and one says so.
    @Test func `a day with a browser says what Sight saw, and why the browser's places are not in it`() throws {
        let safari = try Record(Actors.app("Safari"), .notKept)
        let beside = try LedgerWords.summary([safari] + Self.services(2))
        #expect(beside.headline?.text == "Sight saw this Mac talk to 2 services today.")
        #expect(beside.notes.map(\.text)
            == ["Sight doesn't keep where browsers connect, so those places aren't counted."])
        let alone = try LedgerWords.summary([safari])
        #expect(alone.headline == nil && alone.closing == nil)
        #expect(alone.notes.count == 1)
    }

    /// Of another account nothing says that it was a browser's.
    @Test func `another account's browser is another account's`() throws {
        let theirs = try Record(Actors.otherAccount(), .notKept)
        let another = try LedgerWords.summary([theirs] + Self.services(2))
        #expect(another.headline?.text == "Sight saw this Mac talk to 2 services today.")
        #expect(another.notes.map(\.text) == ["Another account's places aren't counted."])
        let both = try LedgerWords.summary([Record(Actors.app("Safari"), .notKept), theirs] + Self.services(2))
        #expect(both.notes.map(\.text) == [
            "Sight doesn't keep where browsers connect, so those places aren't counted.",
            "Another account's places aren't counted.",
        ])
    }
}
