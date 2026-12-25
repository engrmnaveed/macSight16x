// SPDX-License-Identifier: Apache-2.0

import SightPresentation
import SightUI
import SwiftUI

/// Runs the Now section of the main window (docs/engineering/views.md §16.6): makes its feed with the window, tells it
/// whether Now can be seen and whether the hold prompt stands, and lets it go when the window closes.
///
/// Now can be seen under the rule System's page follows (`SystemPresence.canBeSeen(_:)`): the window open, on screen
/// and not minimized, the app not hidden, Now selected, the displays awake and the session active. System's controller,
/// which hears AppKit, the workspace watch and the section the window state shows, tells it each change. While Now
/// cannot be seen the feed reads and claims nothing. The page reads at 1× alone, so no depth is told. It lives as long
/// as the app.
@MainActor
final class NowSectionController {
    private let makeFeed: @MainActor (ActivityFeed) -> NowFeed
    private var holdPromptIsUp = false

    /// The feed while the window exists, or `nil` while it is closed.
    private(set) var feed: NowFeed?

    /// Makes the controller with the way to make a feed beside a window's Activity feed.
    init(makeFeed: @escaping @MainActor (ActivityFeed) -> NowFeed) {
        self.makeFeed = makeFeed
    }

    /// A feed for a window being made, whose lines are those of the window's own Activity. Made while the hold prompt
    /// stands, it says so from its first frame.
    func feedForNewWindow(beside activity: ActivityFeed) -> NowFeed {
        let feed = makeFeed(activity)
        if holdPromptIsUp {
            feed.holdPromptStands(true)
        }
        self.feed = feed
        return feed
    }

    /// What System's controller last said of the window, the app, the displays and the section shown.
    func presenceChanged(_ presence: SystemPresence) {
        feed?.setShown(presence.canBeSeen(.now))
    }

    /// Takes whether the hold prompt's window stands, in the turn it comes or goes, so that the page's status never
    /// says that all is quiet beside it. It counts with the main window closed too, for the feed of the next one.
    func holdPromptStands(_ stands: Bool) {
        holdPromptIsUp = stands
        feed?.holdPromptStands(stands)
    }

    /// The window is closing: the feed stops and is let go. When the person last looked is not the feed's, and stays.
    func windowClosing() {
        feed?.close()
        feed = nil
    }
}

/// The Now section's content (`NowSectionView`): the feed's page over its vitals. "See all activity" shows Activity,
/// and the button beside the line for the agents with no row shows the Agents list.
struct NowSection: View {
    let feed: NowFeed
    let state: MainWindowState

    var body: some View {
        NowSectionView(page: feed.page, tiles: feed.vitals.tiles, window: feed.vitals.window, actions: actions)
    }

    /// What the page's two controls do. The tests of the app press them.
    var actions: NowActions {
        NowActions(
            openActivity: { [state] in state.select(.activity) },
            openAgents: { [state] in state.open(.agents) }
        )
    }
}
