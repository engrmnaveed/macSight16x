// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
@testable import SightPresentation
@testable import SightUI
import SightVitals
import Testing

/// The first frame of the Now page as it comes back into sight (views.md §16.5): it is drawn before anything was read
/// again, so it says only what is known by then. The window can draw it before it tells the feed that Now can be seen,
/// or after, so each test asks for both.
///
/// Nothing here may draw a view. The page's view takes the page and the vitals and reads nothing else, so what a feed
/// has of the two in a turn is what a frame drawn in that turn shows.
@Suite(.hangCeiling)
@MainActor
struct NowFeedReturnTests {
    typealias Stage = NowStage

    static let hour = AgentsDay.now.addingTimeInterval(3600)
    static let loading = NowPage(status: nil, content: .loading(.workingNow))

    /// All that a frame is drawn from.
    struct Frame: Equatable {
        let page: NowPage
        let vitals: NowVitals

        @MainActor
        init(_ feed: NowFeed) {
            (page, vitals) = (feed.page, feed.vitals)
        }

        init(_ page: NowPage, _ vitals: NowVitals) {
            (self.page, self.vitals) = (page, vitals)
        }
    }

    /// The sample day with its vitals, seen once and then out of sight.
    static func away() async throws -> Stage {
        let stage = try Stage(source: Stage.source(seenBy: .everything))
        await stage.provider.record(MeterSample.cpu(0.23, at: AgentsDay.now))
        await stage.connect(.connected)
        await stage.show()
        #expect(stage.feed.page.status == NowFeedReadTests.quiet && stage.figures.first == "23%")
        stage.feed.setShown(false)
        return stage
    }

    /// "All quiet." of an hour ago stood there until the vitals were read, over tiles that said they were not.
    @Test func `the first frame after an hour away has nothing of an hour ago`() async throws {
        let stage = try await Self.away()
        stage.clock.set(Self.hour)
        let empty = Frame(Self.loading, .notRead(at: Self.hour))
        #expect(Frame(stage.feed) == empty, "drawn before the feed is told")
        await stage.provider.hold()
        stage.feed.setShown(true)
        #expect(Frame(stage.feed) == empty, "and in the turn it is told")
        #expect(stage.feed.vitalsBuilt == 1 && stage.feed.reads.started == 1, "nothing was read by then")
        await stage.provider.release()
    }

    /// Less than a minute away there is no moment without the page.
    @Test func `the first frame after less than a minute is the one that stood there`() async throws {
        let stage = try await Self.away()
        let before = Frame(stage.feed)
        stage.clock.set(AgentsDay.now.addingTimeInterval(59))
        #expect(Frame(stage.feed) == before)
        stage.feed.setShown(true)
        #expect(Frame(stage.feed) == before)
    }

    /// A view that drew the first frame before the feed was told has to hear of what comes after it, or it would stay.
    @Test func `a view that drew while Now was out of sight hears of the next page and the next vitals`() async throws {
        let stage = try await Self.away()
        stage.clock.set(Self.hour)
        let (page, vitals) = (CallCount(), CallCount())
        withObservationTracking { _ = stage.feed.page } onChange: { page.add() }
        withObservationTracking { _ = stage.feed.vitals } onChange: { vitals.add() }
        stage.feed.setShown(true)
        #expect(page.value == 1 && vitals.value == 1)
    }

    /// That the Mac is offline is read with the vitals, and an hour later nobody knows it yet. What waits for the
    /// person is known all the time, so it stands.
    @Test(arguments: [false, true])
    func `the network path of an hour ago is not said of now`(isLive: Bool) async throws {
        let source = try isLive ? nil : Stage.source(seenBy: .everything)
        let stage = Stage(source: source)
        await stage.connect(.notConnected)
        await stage.show()
        #expect(stage.feed.page.status?.detail?.contains("offline") == true)
        stage.feed.setShown(false)
        stage.feed.holdPromptStands(!isLive)
        stage.clock.set(Self.hour)
        let first = isLive
            ? NowPage(status: NowFeedTests.live, content: .unavailable("Connections aren't visible yet."))
            : NowPage(status: NowFeedReadTests.held, content: Self.loading.content)
        #expect(stage.feed.page == first, "drawn before the feed is told")
        stage.feed.setShown(true)
        #expect(stage.feed.page == first, "and in the turn it is told")
    }
}
