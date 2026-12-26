// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// What an erase of the activity reaches of the Now page (views.md §16.5). "Delete everything" stands in the Settings
/// window, so the page is usually out of sight then, and nothing reads the day until it is back.
@Suite(.hangCeiling)
@MainActor
struct NowFeedEraseTests {
    typealias Asks = NowSinceLookTests.Asks

    /// The app tells an erase to whatever keeps something of the day for this page: the reader behind the agents, the
    /// window's Activity, and the source of the lines since the look, which has no keeper to tell it while the page is
    /// out of sight. One more source, and this test and the next have to know of it.
    @Test func `the sources that the app gives the page are the three that an erase has to reach`() throws {
        let given = try Mirror(reflecting: NowStage.sample()).children.compactMap(\.label)
        #expect(given == ["agents", "activity", "sinceLook", "context"])
    }

    /// The second read of the page, a minute and a half after the first, with and without an erase between the two.
    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let isInSight: Bool
        let isErased: Bool
        /// Whether that read asked for the day from its start: Activity's day, and that of the lines since the look.
        let day: Bool
        let lines: Bool
    }

    nonisolated static let cases = [
        Case(testDescription: "in sight", isInSight: true, isErased: false, day: false, lines: false),
        // The lines since the look are let go of as the page goes.
        Case(testDescription: "back in sight", isInSight: false, isErased: false, day: false, lines: true),
        Case(testDescription: "in sight at an erase", isInSight: true, isErased: true, day: true, lines: true),
        Case(testDescription: "out of sight at an erase", isInSight: false, isErased: true, day: true, lines: true),
    ]

    /// Asked for the day from its start, a stored day's source lets go of what it had of it (`DayRoomTests`, in
    /// `SightExplain`). None may be asked to go on from a day that the person erased.
    @Test(arguments: cases)
    func `after an erase nothing of the day before is shown or kept, and every source is asked anew`(
        row: Case
    ) async throws {
        let activity = try ActivityDemoTests.activity()
        let (day, lines) = (Asks(), Asks())
        let sample = try NowStage.sample()
        let feed = NowSinceLookTests.feed(NowSinceLookTests.noted(.sampleDay(activity), day))
        let stage = NowStage(source: {
            NowFeed.Source(
                sample.agents, activity: feed, sinceLook: NowSinceLookTests.noted(.sampleDay(activity), lines),
                context: sample.context
            )
        })
        await stage.connect(.connected)
        await stage.show()
        #expect(try stage.day().lines?.heading == .sinceYouLooked)
        #expect(await [day.fromStart, lines.fromStart] == [[true], [true]])

        if !row.isInSight {
            stage.feed.setShown(false)
            await stage.feed.lettingGo?.value
        }
        if row.isErased {
            // In one turn, as the app does it.
            feed.dayBeganAgain()
            stage.feed.dayBeganAgain()
            #expect(stage.feed.page == NowPage(status: nil, content: .loading(.workingNow)))
            await feed.beginning?.value
            if !row.isInSight {
                #expect(await feed.wording?.keepsNothing == true)
                #expect(await [day.from.count, lines.from.count] == [1, 1], "out of sight nothing reads")
            }
        }
        if !row.isInSight {
            stage.clock.set(AgentsDay.now.addingTimeInterval(90))
            await stage.show()
        } else if row.isErased {
            await stage.settle()
        } else {
            await stage.turn(at: 90)
        }
        #expect(try !stage.lines().isEmpty)
        #expect(await [day.fromStart, lines.fromStart] == [[true, row.day], [true, row.lines]])
    }
}
