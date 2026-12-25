// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import SightDemo
@testable import SightPresentation
@testable import SightUI
import SwiftUI
import Synchronization
import Testing

/// What is drawn of the Now page as it comes back into sight, before anything was read again (docs/engineering/views.md
/// §16.5). `NowFeedReturnTests`, in `SightPresentation`, holds what that frame is drawn from. This one draws it.
@Suite(.timeLimit(.minutes(5)))
@MainActor
struct NowFirstFrameTests {
    /// A clock that stands still until the test sets it.
    private final class Clock: Sendable {
        private let moment: Mutex<Date>

        init(_ moment: Date) {
            self.moment = Mutex(moment)
        }

        var now: Date {
            moment.withLock { $0 }
        }

        func pass(_ time: TimeInterval) {
            moment.withLock { $0 += time }
        }
    }

    /// The feed of the sample day's Now page on that clock, over the vitals that demo mode has.
    private static func feed(on clock: Clock) throws -> NowFeed {
        let session = DemoSession(scenario: DemoScenario(now: clock.now))
        session.start()
        let day = DemoDay(session: session, observer: .everything, files: GlanceOnTheSampleDay.files)
        let agents = try DemoAgents(scenario: session.scenario, activity: #require(day.reading.activity))
        let source = NowFeed.Source(
            AgentsSource { agents.reading(at: $0) },
            activity: DemoActivityFeeds(day: day, vitals: session.vitals).makeFeed(),
            context: day.reading.sentences
        )
        return NowFeed(
            provider: session.vitals, now: { clock.now }, claim: { _ in }, lastLook: NowLastLook(),
            isOfLooks: false, refresh: .everyMinute, source: { source }
        )
    }

    /// Where the parts of the page stand when it is drawn from these values. A page that scrolls is not drawn into an
    /// image, so it does not here.
    private static func drawn(_ page: NowPage, _ vitals: NowVitals) -> [String: CGRect] {
        DrawnGlance.parts(
            of: NowSectionView(page: page, tiles: vitals.tiles, window: vitals.window)
                .environment(\.nowScrolls, false),
            width: WindowLayout.detailSize(window: WindowLayout.firstSize).width
        )
    }

    /// The frame that is drawn of the feed in this turn.
    private static func drawn(_ feed: NowFeed) -> [String: CGRect] {
        drawn(feed.page, feed.vitals)
    }

    /// An hour later the page loads: no sentence, no row and no line, and tiles that were not read. It does so in a
    /// frame that is drawn before the feed is told that Now can be seen, and in one drawn in the turn it is told.
    @Test func `an hour later the first frame that is drawn has no sentence, row or line of then`() async throws {
        let clock = Clock(DemoScenario.sampleNow(in: .gmt))
        let feed = try Self.feed(on: clock)
        feed.setShown(true)
        while feed.vitalsBuilt == 0 {
            try Task.checkCancellation()
            await Task.yield()
        }
        await feed.reads.reading?.value
        let old = ["status.sentence", "row.0.sentence", "entry.0.sentence"]
        let before = Self.drawn(feed)
        #expect(old.allSatisfy { before[$0] != nil }, "the page was read and drawn")
        feed.setShown(false)

        clock.pass(3600)
        let empty = Self.drawn(NowPage(status: nil, content: .loading(.workingNow)), .notRead(at: clock.now))
        #expect(empty["skeleton.status"] != nil)
        let first = Self.drawn(feed)
        #expect(old.allSatisfy { first[$0] == nil } && first == empty, "drawn before the feed is told")
        feed.setShown(true)
        let told = Self.drawn(feed)
        #expect(old.allSatisfy { told[$0] == nil } && told == empty, "and in the turn it is told")
        feed.setShown(false)
    }
}
