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
        let safari = try Record(Actors.app("Safari"), .ofBrowser)
        let beside = try LedgerWords.summary([safari] + Self.services(2))
        #expect(beside.headline?.text == "Sight saw this Mac talk to 2 services today.")
        #expect(beside.notes.map(\.text) == [LedgerSummarySampledTests.browsers])
        let alone = try LedgerWords.summary([safari])
        #expect(alone.headline == nil && alone.closing == nil)
        #expect(alone.notes.count == 1)
    }

    /// The same of a program that is not known to be a browser, an agent's among them: no word names one. On a day with
    /// both, one line names both.
    @Test func `a day with other places not kept says so, and names browsers only beside a known one`() throws {
        let slack = try Record(Actors.app("Slack"), .notKept)
        let agents = try Record(LedgerWords.claudeCode(), .notKept)
        for records in [[slack], [agents], [slack, agents]] {
            let beside = try LedgerWords.summary(records + Self.services(2))
            #expect(beside.headline?.text == "Sight saw this Mac talk to 2 services today.")
            #expect(beside.notes.map(\.text)
                == ["Sight couldn't keep the addresses of some connections, so those places aren't counted."])
            let alone = try LedgerWords.summary(records)
            #expect(alone.headline == nil && alone.closing == nil && alone.notes.count == 1)
        }
        let both = try LedgerWords.summary([slack, Record(Actors.app("Safari"), .ofBrowser)] + Self.services(1))
        #expect(both.headline?.text == "Sight saw this Mac talk to 1 service today." && both.closing == nil)
        #expect(both.notes.map(\.text) == [
            "Sight doesn't keep what the apps on your list of browsers are connected to and couldn't keep the "
                + "addresses of some other connections, so those places aren't counted.",
        ])
    }

    @Test(arguments: [false, true], [false, true])
    func `the summary distinguishes a deliberate web omission from a lost place`(
        browser: Bool, unidentified: Bool
    ) throws {
        let web = try Record(Actors.app("Mail"), .ofWebView)
        var records = try Self.services(1)
        if browser {
            try records.append(Record(Actors.app("Safari"), .ofBrowser))
        }
        if unidentified {
            try records.append(Record(Actors.app("Slack"), .notKept))
        }
        let failure = browser
            ? "Sight doesn't keep what the apps on your list of browsers are connected to and couldn't keep the "
            + "addresses of some other connections, so those places aren't counted."
            : "Sight couldn't keep the addresses of some connections, so those places aren't counted."
        let deliberate = browser
            ? "Some connections may be web pages. Sight doesn't keep what they or the apps on your list of browsers "
            + "are connected to, so those places aren't counted."
            : "Some connections may be web pages. Sight doesn't keep what they were connected to, so those places "
            + "aren't counted."
        let ordinary = browser ? [LedgerSummarySampledTests.browsers] : []
        let expected = unidentified ? failure : deliberate
        func check(_ inputs: [Record], _ notes: [String]) throws {
            let summary = try LedgerWords.summary(inputs)
            #expect(summary.notes.map(\.text) == notes)
            #expect(summary.notes.map { $0.reading(.styled).text } == notes)
        }
        try check(records, unidentified ? [failure] : ordinary)
        try check(records + [web], [expected])
        let other = try Record(Actors.otherAccount(), .notKept)
        try check(records + [web, other], [expected, "Another account's places aren't counted."])
    }

    /// Of another account nothing says that it was a browser's.
    @Test(arguments: [Destination.notKept, .ofBrowser, .ofWebView])
    func `another account's browser is another account's`(_ destination: Destination) throws {
        let theirs = try Record(Actors.otherAccount(), destination)
        let another = try LedgerWords.summary([theirs] + Self.services(2))
        #expect(another.headline?.text == "Sight saw this Mac talk to 2 services today.")
        #expect(another.notes.map(\.text) == ["Another account's places aren't counted."])
        let both = try LedgerWords.summary([Record(Actors.app("Safari"), .ofBrowser), theirs] + Self.services(2))
        #expect(both.notes.map(\.text)
            == [LedgerSummarySampledTests.browsers, "Another account's places aren't counted."])
    }
}
