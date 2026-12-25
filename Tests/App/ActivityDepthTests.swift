// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightPresentation
import SightUI
import Testing

/// The depth at which the app has Activity worded (docs/engineering/views.md §7.9; M6-05). No live day has a source
/// yet, so here both windows read the sample day as the sampling provider would have seen it, and only what they are
/// told of the day differs.
@MainActor
struct ActivityDepthTests {
    @Test(arguments: [(isDemo: false, depth: Depth.glance), (isDemo: true, depth: .detail)])
    func `asked for more detail, a live day stays at 1× and the sample day goes to 4×`(
        isDemo: Bool, depth: Depth
    ) async throws {
        let session = DemoSession(scenario: DemoScenario(now: DemoScenario.sampleNow(in: .gmt)))
        session.start()
        let day = DemoDay(session: session, observer: .sampler, files: GlanceOnTheSampleDay.files)
        let feeds = DemoActivityFeeds(day: day, vitals: session.vitals)
        let state = MainWindowState(section: .activity, isDemo: isDemo)
        let controller = ActivitySectionController(state: state) { feeds.makeFeed() }
        let feed = controller.feedForNewWindow()
        let presence = SystemPresence(windowIsOpen: true)
        controller.presenceChanged(presence)
        #expect(try await Self.timeline(of: feed).depth == .glance)
        DepthCommand.deeper.perform(in: state)
        state.setDepth(.inspect)
        // The controller follows the state in a task of its own. Told of the window again, it does the same at once.
        controller.presenceChanged(presence)
        let timeline = try await Self.timeline(of: feed)
        #expect(timeline.depth == depth)
        #expect(timeline.lines.isEmpty == isDemo)
        #expect(timeline.rows.isEmpty != isDemo)
        controller.windowClosing()
    }

    /// What Activity shows once every read asked for so far has ended.
    private static func timeline(of feed: ActivityFeed) async throws -> ActivityTimeline {
        await feed.settle()
        guard case let .timeline(timeline) = feed.page else {
            Issue.record("Activity shows no timeline")
            throw CancellationError()
        }
        return timeline
    }
}
