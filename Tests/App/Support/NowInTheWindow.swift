// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightPresentation
@testable import SightUI
import SwiftUI
import Testing

/// The Now section as the app joins it to the main window, with no window: its controller, what makes its feeds, and
/// the window's own Activity beside it.
///
/// The test says what System's controller would say of the window. What the window's own controller does with all of
/// this is read from its source (`MainWindowSourceTests`), since no test here may make one (views.md §5.5).
@MainActor
final class NowInTheWindow {
    /// What the window holds: the section shown, and where the page's controls lead.
    let state: MainWindowState
    let feeds: NowFeeds
    let controller: NowSectionController
    /// What is told of what Now shows.
    let board: AttentionBoard
    /// The sample day, or `nil` in live mode. Its words go by the settings of this Mac, as the app's do, so a test
    /// writes the numbers and times it expects with the day's own formatter.
    let day: DemoDay?
    private let activity: ActivitySectionController
    /// What made the wiring and the sample day, kept for as long as the section.
    private let app: AnyObject

    /// The section of demo mode, over the sample day that Glance reads too.
    init(on app: GlanceOnTheSampleDay = GlanceOnTheSampleDay()) {
        let activities = DemoActivityFeeds(day: app.day, vitals: app.wiring.provider)
        let state = MainWindowState(section: .now, day: WindowDay(sample: app.day))
        let feeds = NowFeeds(wiring: app.wiring, board: app.board, agents: app.agents)
        self.app = app
        self.state = state
        self.feeds = feeds
        board = app.board
        day = app.day
        activity = ActivitySectionController(state: state) { activities.makeFeed() }
        controller = NowSectionController { feeds.makeFeed(beside: $0) }
    }

    /// The section of live mode, over a Mac that gives no reading.
    init(on app: GlanceInLiveMode) {
        let state = MainWindowState(section: .now, day: WindowDay(sample: nil))
        let feeds = NowFeeds(wiring: app.wiring, board: app.board, agents: nil)
        self.app = app
        self.state = state
        self.feeds = feeds
        board = app.board
        day = nil
        activity = ActivitySectionController(state: state) { .unavailable() }
        controller = NowSectionController { feeds.makeFeed(beside: $0) }
    }

    /// A window is made, which nobody sees yet.
    func open() -> NowFeed {
        controller.feedForNewWindow(beside: activity.feedForNewWindow())
    }

    /// The window can be seen, or no longer, on a section.
    func shows(_ section: MainSection, onScreen isOnScreen: Bool = true) {
        let presence = SystemPresence(windowIsOpen: true, windowIsOnScreen: isOnScreen, section: section)
        controller.presenceChanged(presence)
        activity.presenceChanged(presence)
    }

    /// The window closes.
    func close() {
        controller.windowClosing()
        activity.windowClosing()
    }

    /// Returns what the page shows once the vitals and then the day were read. Out of sight nothing is read, which
    /// fails the test at once.
    func page(of feed: NowFeed) async throws -> NowPage {
        try #require(feed.turns != nil, "Now reads nothing")
        while feed.vitalsBuilt == 0 {
            await Task.yield()
        }
        await feed.reads.reading?.value
        return feed.page
    }

    /// The day that a page lists.
    static func day(of page: NowPage) throws -> NowDay {
        guard case let .listed(day) = page.content else { throw NothingListed() }
        return day
    }

    /// The page has no day to list, or did not get to read it.
    struct NothingListed: Error {}

    // MARK: - What is drawn

    /// The section's content as the window has it.
    func section(_ feed: NowFeed) -> NowSection {
        NowSection(feed: feed, state: state)
    }

    /// Where the parts of a view of the page stand, as wide as the window's content area when it first opens. A page
    /// that scrolls is not drawn into an image, so it does not here.
    static func drawn(_ view: some View) -> [String: CGRect] {
        DrawnGlance.parts(
            of: view.environment(\.nowScrolls, false),
            width: WindowLayout.detailSize(window: WindowLayout.firstSize).width
        )
    }
}
