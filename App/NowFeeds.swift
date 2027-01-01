// SPDX-License-Identifier: Apache-2.0

import SightDemo
import SightPresentation

/// Makes the Now section's feed for each main window (docs/engineering/views.md §16.6), and keeps when the person last
/// looked at the page for the run of the app, since a feed goes with its window.
///
/// In demo mode the feed reads the sample day: the agents that Glance and the Agents section have, and the lines of the
/// window's own Activity. A live run gives it the same pair and a separate source for the lines since the last look.
@MainActor
final class NowFeeds {
    private let wiring: VitalsWiring
    private let board: AttentionBoard
    private let agents: DemoAgentsFeeds?

    /// When the person last looked: one for every window of this run, in memory only. Demo mode's never changes.
    let lastLook: NowLastLook

    /// Makes the maker over the app's vitals, claiming on its attention board, with the sample day's agents in demo
    /// mode or `nil` in live mode. It reads nothing.
    init(wiring: VitalsWiring, board: AttentionBoard, agents: DemoAgentsFeeds?) {
        self.wiring = wiring
        self.board = board
        self.agents = agents
        lastLook = agents.map { NowLastLook(staysAt: $0.day.session.scenario.lastLook) } ?? NowLastLook()
    }

    /// A feed for a window being made, beside that window's Activity feed.
    func makeFeed(beside activity: ActivityFeed, live: (@MainActor () -> NowFeed.Source?)? = nil) -> NowFeed {
        guard let agents else {
            return wiring.makeNowFeed(
                board: board, lastLook: lastLook, isOfLooks: live != nil, refresh: .whenTold, source: live
            )
        }
        // Nothing in demo mode says when there is new data, so the feed has a minute of its own. That minute goes by
        // the demo clock, which stands still, so it never passes.
        return wiring.makeNowFeed(
            board: board,
            lastLook: lastLook,
            isOfLooks: agents.isOfLooks,
            refresh: .everyMinute,
            source: { agents.nowSource(beside: activity) }
        )
    }

    func stop() {
        lastLook.forget()
    }
}
