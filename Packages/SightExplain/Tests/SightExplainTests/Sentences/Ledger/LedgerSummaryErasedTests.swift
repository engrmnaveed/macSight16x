// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The day's sentences on a day that began when the person erased the activity: what was before is theirs to erase and
/// no gap of Sight's, so nothing says that it was missed, and nothing speaks of the whole day either.
struct LedgerSummaryErasedTests {
    /// 2:00 PM of the day that begins at `Clock.start`.
    static let erase = 50400.0
    static let line = "You erased the activity at 2:00\u{202F}PM, so nothing from before then is here."

    private static func services(_ count: Int, at time: Double = erase + 60) throws -> [Record] {
        try LedgerSummaryTests.services(count).map { record in
            record.with { ($0.firstSeen, $0.end) = (time, time + 1) }
        }
    }

    @Test func `the count is since the erase, and a line says why`() throws {
        let many = try LedgerWords.summarySinceErase(at: Self.erase, Self.services(26))
        #expect(many.headline?.text == "This Mac has talked to 26 services since 2:00\u{202F}PM.")
        #expect(many.notes.map(\.text) == [Self.line] && many.closing == nil)
        let one = try LedgerWords.summarySinceErase(at: Self.erase, Self.services(1))
        #expect(one.headline?.text == "This Mac has talked to 1 service since 2:00\u{202F}PM.")
        #expect(one.closing?.text == "More appear as apps and agents go online.")
    }

    /// The connections of before the erase are in no count, whoever still gives them.
    @Test func `what was before the erase is not counted`() throws {
        let summary = try LedgerWords.summarySinceErase(
            at: Self.erase, Self.services(3, at: 3600) + Self.services(1)
        )
        #expect(summary.headline?.text == "This Mac has talked to 1 service since 2:00\u{202F}PM.")
        #expect(summary.notes.map(\.text) == [Self.line])
    }

    @Test func `a time missed since the erase is said after it, and the count is then what Sight saw`() throws {
        let gap = try LedgerWords.gap(Self.erase + 3600, Self.erase + 7200)
        let before = try LedgerWords.gap(3600, 7200)
        let saw = try LedgerWords.summarySinceErase(at: Self.erase, Self.services(2), and: [before, gap])
        #expect(saw.headline?.text == "Sight has seen this Mac talk to 2 services since 2:00\u{202F}PM.")
        #expect(saw.notes.map(\.text) == [
            Self.line,
            "Sight wasn't running from 3:00\u{202F}PM to 4:00\u{202F}PM, so any connections made then may not be "
                + "counted.",
        ])
        let none = try LedgerWords.summarySinceErase(at: Self.erase, Self.services(2), and: [before])
        #expect(none.headline?.text == "This Mac has talked to 2 services since 2:00\u{202F}PM.")
        #expect(none.notes.map(\.text) == [Self.line], "a gap of before the erase is no part of the day")
    }

    @Test func `a day with nothing since the erase says so, by what its source can see`() throws {
        let whole = try LedgerWords.summarySinceErase(at: Self.erase, [])
        #expect(whole.headline?.text == "Nothing since 2:00\u{202F}PM.")
        #expect(whole.notes.map(\.text) == [Self.line])
        #expect(whole.closing?.text == "Destinations appear here as soon as something on your Mac goes online.")
        let sampled = try LedgerWords.summarySinceErase(at: Self.erase, [], source: .sampled)
        #expect(sampled.headline?.text == "Sight has seen nothing go online since 2:00\u{202F}PM.")
        #expect(sampled.notes.map(\.text)
            == [Self.line, "Sight looks at intervals, so short connections can be missed."])
        #expect(sampled.closing == nil)
        for source in [nil, Coverage.unavailable] {
            let none = try LedgerWords.summarySinceErase(at: Self.erase, [], source: source)
            #expect(none.headline == nil && none.notes.isEmpty, "the page says its state")
        }
    }

    /// Only what is not kept went online since: there is no count to say, and the line of the erase still stands.
    @Test func `with nothing to count the erase is still said`() throws {
        let safari = try Record(Actors.app("Safari"), .ofBrowser).with {
            ($0.firstSeen, $0.end) = (Self.erase + 60, Self.erase + 61)
        }
        let summary = try LedgerWords.summarySinceErase(at: Self.erase, [safari])
        #expect(summary.headline == nil)
        #expect(summary.notes.map(\.text)
            == [Self.line, "Sight doesn't keep what browsers are connected to, so those places aren't counted."])
    }
}

/// What stands in place of the list when it cannot be shown (F4, Unavailable).
struct LedgerNoticeTests {
    @Test func `each notice has its heading, and only a read that failed says that Sight tries again`() {
        #expect(LedgerNotice.notVisibleYet.title.text == "Connections aren't visible yet.")
        #expect(LedgerNotice.notVisibleYet.detail == nil)
        #expect(LedgerNotice.notRead.title.text == "Sight couldn't read today's connections.")
        #expect(LedgerNotice.notRead.detail?.text == "It tries again every minute.")
    }
}
