// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// What else the Now page takes of a read of Activity's day, that the two pages share one day's words, and that
/// asking for them changes nothing of what Activity shows (views.md §16.5).
@Suite(.hangCeiling)
@MainActor
struct NowActivityReadTests {
    typealias Day = NowActivityTests
    typealias Clock = ActivityFeedTests.Clock

    // MARK: What else is read with the lines

    /// "Nothing new since 09:40." rests on every line of the day. What came since the look holds nothing that is worth
    /// a look, and the line that is stands before it.
    @Test func `the newest line worth a look is the whole day's, whatever came since the look`() async throws {
        let feed = try Day.feed(seenBy: .everything)
        let whole = try await ActivitySampledDayTests.read(feed)
        let notable = try #require(whole.lines.first { $0.notice != nil })
        #expect(ActivityDemoTests.formatter.clockTime(notable.time) == "09:40")
        for look in [nil, Day.at(9, 43), Day.at(0, 0)] {
            #expect(try await Day.newest(feed, lastLook: look).newestNotable == notable.time)
        }
        let since = try await Day.newest(feed, lastLook: Day.at(9, 43))
        #expect(since.lines?.entries.allSatisfy { $0.line?.notice == nil } == true)
        #expect(try await Day.newest(Day.feed(seenBy: .sampler), lastLook: nil).newestNotable == nil)
    }

    @Test func `on a day of looks it says that short connections can be missed, and on no other`() async throws {
        let looked = try await Day.newest(Day.feed(seenBy: .sampler), lastLook: Day.at(9, 43))
        #expect(looked.looking?.text == ActivitySampledDayTests.looks)
        #expect(try await Day.newest(Day.feed(seenBy: .everything), lastLook: Day.at(9, 43)).looking == nil)
    }

    @Test func `it says how far the connections were read, or that nothing says so`() async throws {
        let feed = try Day.feed(seenBy: .sampler)
        #expect(try await Day.newest(feed, lastLook: nil).connectionsReadThrough == .known(AgentsDay.now))
        let silent = ActivitySampledDayTests.feed(.changes { _ in [] })
        #expect(try await Day.newest(silent, lastLook: nil).connectionsReadThrough == .unknown(.notReported))
    }

    // MARK: One day's words for both pages

    /// A minute after another read, what is said of a day is worded no more but for the lines that say what is so now.
    /// What came since the look is worded once more, since it is joined by itself.
    @Test func `the day is worded once for both pages, and what came since the look once`() async throws {
        let feed = try Day.feed(seenBy: .everything)
        let whole = try await Day.newest(feed, lastLook: nil)
        #expect(whole.worded > 100)
        _ = try await ActivitySampledDayTests.read(feed)
        #expect(feed.burstsWorded == 0, "the Now page had them worded")
        #expect(try await Day.newest(feed, lastLook: nil).worded == 0)

        let since = try await Day.newest(feed, lastLook: Day.at(9, 43))
        #expect(since.worded > 0 && since.worded < whole.worded)
        #expect(try await Day.newest(feed, lastLook: Day.at(9, 43)).worded == 0, "the same look, read again")
        let another = try await Day.newest(feed, lastLook: Day.at(9, 50))
        #expect(another.worded > 0 && another.worded < since.worded, "another look has its own")
    }

    /// On a long day it is as much again as the day's own, and of no use once the page is out of sight. The same look
    /// can count still, and then it is made once more. The day's own stays, for Activity's page and the next read. A
    /// read that is dropped while the page stays takes nothing from the one that follows it.
    @Test func `what came since the look is let go of alone, as the page goes`() async throws {
        let feed = try Day.feed(seenBy: .everything)
        let look = Day.at(9, 43)
        let first = try await Day.newest(feed, lastLook: look)
        await feed.letGoOfNewestLines()
        let again = try await Day.newest(feed, lastLook: look)
        #expect(again.worded > 0 && again.worded < first.worded, "of what came since the look alone")
        #expect(Day.said(again.lines) == Day.said(first.lines))
        #expect(try await Day.newest(feed, lastLook: look).worded == 0)

        let source = try #require(await feed.wording?.source)
        let dropped = Task {
            await feed.newestLines(through: AgentsDay.now, lastLook: look, agents: Day.agents, since: source)
        }
        dropped.cancel()
        _ = await dropped.value
        #expect(try await Day.newest(feed, lastLook: look).worded == 0)
    }

    /// Asked again and again as a day goes, by looks that follow each other, it says what one that is asked once does.
    @Test(arguments: DemoObserver.allCases)
    func `told as it comes, what came since the look is what is told at once`(_ observer: DemoObserver) async throws {
        let kept = try Day.feed(seenBy: observer)
        var look: Date?
        for (minute, looksAgain) in [(550, false), (560, true), (561, false), (580, false), (597, true), (602, false)] {
            let moment = Day.at(0, minute)
            let told = try await Day.newest(kept, at: moment, lastLook: look)
            let fresh = try await Day.newest(Day.feed(seenBy: observer), at: moment, lastLook: look)
            #expect(Day.said(told.lines) == Day.said(fresh.lines) && !Day.said(told.lines).isEmpty, "\(minute)")
            #expect(told.lines?.heading == fresh.lines?.heading && told.newestNotable == fresh.newestNotable)
            if looksAgain {
                look = moment
            }
        }
    }

    /// The clock set back: the day begins again, and what came after a look to come is not newer than it. The look that
    /// was asked for before goes first, since something is kept for that one.
    @Test func `with the clock set back the day is told as at that moment`() async throws {
        let feed = try Day.feed(seenBy: .everything)
        _ = try await Day.newest(feed, lastLook: Day.at(9, 43))
        for look in [Day.at(9, 43), Day.at(9, 20)] {
            let back = try await Day.newest(feed, at: Day.at(9, 30), lastLook: look)
            let fresh = try await Day.newest(Day.feed(seenBy: .everything), at: Day.at(9, 30), lastLook: look)
            #expect(Day.said(back.lines) == Day.said(fresh.lines) && back.lines?.heading == fresh.lines?.heading)
            #expect(back.lines?.heading == (look == Day.at(9, 43) ? .earlierToday : .sinceYouLooked))
        }
    }

    // MARK: Activity's own page

    /// The two sections are never in sight together, but one feed of the window serves both. What Activity shows is the
    /// same with the Now page's reads among its own: its lines, its rows, how its days are told, and what it words.
    @Test func `asking for the lines changes nothing that Activity shows`() async throws {
        let inputs = try LookedDay().inputs(through: 12 * 60)
        func shown(asking: Bool) async throws -> (pages: [ActivityTimeline], worded: Int) {
            let clock = Clock(LookedDay.moment(12 * 60))
            let feed = ActivitySampledDayTests.feed(.changes { _ in inputs }, clock)
            var pages: [ActivityTimeline] = []
            for depth in [Depth.glance, .detail, .glance] {
                try await pages.append(ActivitySampledDayTests.read(feed, depth: depth))
                if asking {
                    let newest = try await Day.newest(feed, at: clock.now, lastLook: LookedDay.moment(11 * 60))
                    #expect(newest.lines?.heading == .sinceYouLooked)
                }
            }
            return (pages, feed.burstsWorded)
        }
        let (alone, both) = try await (shown(asking: false), shown(asking: true))
        #expect(both.pages[0] == both.pages[2] && both.pages[1] == alone.pages[1] && both.worded == alone.worded)
        // Which number the row of a line of several connections has is any feed's own.
        #expect(both.pages[0].lines.map(Day.Said.init(line:)) == alone.pages[0].lines.map(Day.Said.init(line:)))
        #expect(!both.pages[0].programs.isEmpty, "a day told by hour, which is chosen as Activity shows")
    }

    /// Each connection's line on the Now page is a row of its own, as on Activity's.
    @Test func `no two lines of a read are one row`() async throws {
        for observer in DemoObserver.allCases {
            let newest = try await Day.newest(Day.feed(seenBy: observer), lastLook: Day.at(8, 0))
            let ids = newest.lines?.entries.map(\.id) ?? []
            #expect(ids.count == 5 && Set(ids).count == 5)
        }
    }

    @Test func `printing it shows none of it`() async throws {
        let newest = try await Day.newest(Day.feed(seenBy: .everything), lastLook: Day.at(9, 43))
        #expect(["\(newest)", String(reflecting: newest)].allSatisfy { $0 == NowActivity.placeholder })
        #expect(Mirror(reflecting: newest).children.isEmpty)
    }
}
